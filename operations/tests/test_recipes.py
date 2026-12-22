from concurrent.futures import ThreadPoolExecutor
from threading import Lock
from typing import Any
from uuid import UUID

import pytest

from app.recipes import RecipeAPIError, _claim_recipe, create_recipe, update_recipe
from app.validation import IngredientInput, InstructionInput, RecipeInput, RecipeUpdate

from tests.fake_supabase import FakeSupabase, Response

USER = "00000000-0000-0000-0000-0000000000aa"
RECIPE = "00000000-0000-0000-0000-000000000001"
OTHER_RECIPE = "00000000-0000-0000-0000-000000000002"
FLOUR = "00000000-0000-0000-0000-0000000000f1"
SALT = "00000000-0000-0000-0000-0000000000f2"
WATER = "00000000-0000-0000-0000-0000000000f3"
MIX = "00000000-0000-0000-0000-0000000000e1"
BAKE = "00000000-0000-0000-0000-0000000000e2"
FLOUR_NOTE = "00000000-0000-0000-0000-0000000000a1"
REST_TIMER = "00000000-0000-0000-0000-0000000000a2"


class AtomicClient:
    def __init__(self) -> None:
        self.version = 1
        self.lock = Lock()

    def table(self, _: str) -> "AtomicQuery":
        return AtomicQuery(self)


class AtomicQuery:
    def __init__(self, client: AtomicClient) -> None:
        self.client = client
        self.values: dict[str, Any] = {}
        self.filters: dict[str, Any] = {}

    def update(self, values: dict[str, Any]) -> "AtomicQuery":
        self.values = values
        return self

    def eq(self, column: str, value: Any) -> "AtomicQuery":
        self.filters[column] = value
        return self

    def execute(self) -> Response:
        with self.client.lock:
            if self.client.version != self.filters["version"]:
                return Response([])
            self.client.version = self.values["version"]
            return Response([{"version": self.client.version}])


def child(table_id: str, recipe_id: str, position: int, text: str) -> dict[str, Any]:
    return {"id": table_id, "recipe_id": recipe_id, "user_id": USER, "position": position, "text": text}


def saved_recipe(version: int = 1) -> FakeSupabase:
    """Flour and salt, then mix and bake, saved at `version`."""
    return FakeSupabase(
        {
            "recipes": [{"id": RECIPE, "user_id": USER, "title": "Bread", "version": version}],
            "recipe_ingredients": [
                child(FLOUR, RECIPE, 0, "flour"),
                child(SALT, RECIPE, 1, "salt"),
            ],
            "recipe_instructions": [
                child(MIX, RECIPE, 0, "Mix."),
                child(BAKE, RECIPE, 1, "Bake."),
            ],
        }
    )


def update(
    client: FakeSupabase,
    ingredients: list[IngredientInput],
    instructions: list[InstructionInput] | None = None,
    expected_version: int = 1,
    tags: list[str] | None = None,
) -> dict[str, Any]:
    payload = RecipeUpdate(
        title="Bread",
        expected_version=expected_version,
        ingredients=ingredients,
        instructions=instructions if instructions is not None else [
            InstructionInput(id=MIX, text="Mix."),
            InstructionInput(id=BAKE, text="Bake."),
        ],
        tags=tags or [],
    )
    return update_recipe(UUID(RECIPE), payload, (client, USER))


def ids_and_texts(rows: list[dict[str, Any]]) -> list[tuple[str, str]]:
    return [(row["id"], row["text"]) for row in sorted(rows, key=lambda row: row["position"])]


@pytest.mark.parametrize(("ingredients", "instructions"), [
    ([IngredientInput(id=FLOUR, text="flour")], []),
    ([], [InstructionInput(id=MIX, text="Mix.")]),
])
def test_share_can_save_a_titleless_partial_draft(ingredients, instructions):
    source_url = "https://www.instagram.com/reel/UniFixture_01/"
    client = FakeSupabase()
    recipe = RecipeInput(
        title="", status="draft", source_url=source_url, source_name="Instagram",
        ingredients=ingredients, instructions=instructions,
    )
    saved = create_recipe(recipe, (client, USER))
    assert saved["status"] == "draft"
    assert saved["source_url"] == source_url
    assert [row["text"] for row in saved["ingredients"]] == [row.text for row in ingredients]
    assert [row["text"] for row in saved["instructions"]] == [row.text for row in instructions]


def test_allows_exactly_one_concurrent_claim() -> None:
    client = AtomicClient()

    def claim() -> bool:
        return _claim_recipe(client, "recipe-id", 1, {"title": "Changed"})

    with ThreadPoolExecutor(max_workers=2) as executor:
        results = list(executor.map(lambda _: claim(), range(2)))

    assert sorted(results) == [False, True]


def test_renamed_ingredient_keeps_its_id() -> None:
    client = saved_recipe()

    update(client, [IngredientInput(id=FLOUR, text="bread flour"), IngredientInput(id=SALT, text="salt")])

    assert ids_and_texts(client.tables["recipe_ingredients"])[0] == (FLOUR, "bread flour")


def test_reordered_ingredients_keep_their_ids() -> None:
    client = saved_recipe()

    update(client, [IngredientInput(id=SALT, text="salt"), IngredientInput(id=FLOUR, text="flour")])

    assert ids_and_texts(client.tables["recipe_ingredients"]) == [(SALT, "salt"), (FLOUR, "flour")]


def test_reordered_instructions_keep_their_ids() -> None:
    client = saved_recipe()

    update(
        client,
        [IngredientInput(id=FLOUR, text="flour"), IngredientInput(id=SALT, text="salt")],
        [InstructionInput(id=BAKE, text="Bake."), InstructionInput(id=MIX, text="Mix.")],
    )

    assert ids_and_texts(client.tables["recipe_instructions"]) == [(BAKE, "Bake."), (MIX, "Mix.")]


def test_renamed_instruction_keeps_its_id() -> None:
    client = saved_recipe()

    update(
        client,
        [IngredientInput(id=FLOUR, text="flour"), IngredientInput(id=SALT, text="salt")],
        [InstructionInput(id=MIX, text="Mix well."), InstructionInput(id=BAKE, text="Bake.")],
    )

    assert ids_and_texts(client.tables["recipe_instructions"])[0] == (MIX, "Mix well.")


def test_inserted_ingredient_gets_contiguous_positions() -> None:
    client = saved_recipe()

    update(
        client,
        [
            IngredientInput(id=FLOUR, text="flour"),
            IngredientInput(id=WATER, text="water"),
            IngredientInput(id=SALT, text="salt"),
        ],
    )

    rows = sorted(client.tables["recipe_ingredients"], key=lambda row: row["position"])
    assert [(row["id"], row["position"]) for row in rows] == [(FLOUR, 0), (WATER, 1), (SALT, 2)]


def test_new_ingredient_keeps_the_id_the_app_gave_it() -> None:
    client = saved_recipe()

    update(client, [IngredientInput(id=FLOUR, text="flour"), IngredientInput(id=WATER, text="water")])

    assert WATER in [row["id"] for row in client.tables["recipe_ingredients"]]


def test_omitted_ingredient_is_deleted() -> None:
    client = saved_recipe()

    update(client, [IngredientInput(id=SALT, text="salt")])

    assert ids_and_texts(client.tables["recipe_ingredients"]) == [(SALT, "salt")]


def test_remaining_ingredients_close_the_gap() -> None:
    client = saved_recipe()

    update(client, [IngredientInput(id=SALT, text="salt")])

    assert client.tables["recipe_ingredients"][0]["position"] == 0


def test_delete_all_removes_every_child() -> None:
    client = saved_recipe()

    update(client, [], [])

    assert client.tables["recipe_ingredients"] == []
    assert client.tables["recipe_instructions"] == []


def test_response_lists_children_in_position_order() -> None:
    client = saved_recipe()

    saved = update(client, [IngredientInput(id=SALT, text="salt"), IngredientInput(id=FLOUR, text="flour")])

    assert [row["id"] for row in saved["ingredients"]] == [SALT, FLOUR]


def test_replaces_tags_and_returns_the_new_set() -> None:
    client = saved_recipe()
    client.tables["recipe_tags"] = [
        {"recipe_id": RECIPE, "user_id": USER, "name": "Old"},
        {"recipe_id": RECIPE, "user_id": USER, "name": "Keep"},
    ]

    saved = update(client, BREAD, tags=["Keep", "New"])

    assert [row["name"] for row in client.tables["recipe_tags"]] == ["Keep", "New"]
    assert [row["name"] for row in saved["tags"]] == ["Keep", "New"]


def test_stale_version_leaves_children_untouched() -> None:
    client = saved_recipe(version=2)
    before = {table: list(rows) for table, rows in client.tables.items()}

    with pytest.raises(RecipeAPIError) as raised:
        update(client, [IngredientInput(id=SALT, text="replacement")], expected_version=1)

    assert raised.value.status_code == 409
    assert client.tables["recipe_ingredients"] == before["recipe_ingredients"]
    assert client.tables["recipe_instructions"] == before["recipe_instructions"]


def test_rejects_an_ingredient_id_from_another_recipe() -> None:
    client = saved_recipe()
    client.tables["recipe_ingredients"].append(child(WATER, OTHER_RECIPE, 0, "water"))

    with pytest.raises(RecipeAPIError) as raised:
        update(client, [IngredientInput(id=WATER, text="water")])

    assert raised.value.status_code == 422
    assert raised.value.code == "invalid_child"


def test_rejected_save_writes_nothing() -> None:
    client = saved_recipe()
    client.tables["recipe_instructions"].append(child(WATER, OTHER_RECIPE, 0, "Elsewhere."))

    with pytest.raises(RecipeAPIError):
        update(
            client,
            [IngredientInput(id=FLOUR, text="flour")],
            [InstructionInput(id=WATER, text="Stolen.")],
        )

    assert client.writes == []


def test_new_recipe_keeps_the_ids_the_app_gave_its_children() -> None:
    client = FakeSupabase()
    payload = RecipeInput(
        title="Bread",
        ingredients=[IngredientInput(id=FLOUR, text="flour")],
        instructions=[InstructionInput(id=MIX, text="Mix.")],
    )

    saved = create_recipe(payload, (client, USER))

    assert [row["id"] for row in saved["ingredients"]] == [FLOUR]
    assert [row["id"] for row in saved["instructions"]] == [MIX]


def test_new_recipe_rejects_a_child_id_already_in_use() -> None:
    client = saved_recipe()
    payload = RecipeInput(title="Copy", ingredients=[IngredientInput(id=FLOUR, text="flour")])

    with pytest.raises(RecipeAPIError) as raised:
        create_recipe(payload, (client, USER))

    assert raised.value.code == "invalid_child"
    assert client.writes == []


def flour_note(start: int = 4) -> dict[str, Any]:
    return {
        "id": FLOUR_NOTE,
        "kind": "ingredient",
        "origin": "manual",
        "start_utf16": start,
        "length_utf16": 5,
        "surface_text": "flour",
        "ingredient_id": FLOUR,
    }


def rest_timer() -> dict[str, Any]:
    return {
        "id": REST_TIMER,
        "kind": "timer",
        "origin": "automatic",
        "start_utf16": 16,
        "length_utf16": 13,
        "surface_text": "10-15 minutes",
        "minimum_seconds": 600,
        "maximum_seconds": 900,
    }


MIX_TEXT = "Mix flour, rest 10-15 minutes."
BREAD = [IngredientInput(id=FLOUR, text="flour"), IngredientInput(id=SALT, text="salt")]


def annotated(*annotations: dict[str, Any], text: str = MIX_TEXT) -> list[InstructionInput]:
    return [InstructionInput(id=MIX, text=text, annotations=list(annotations)), InstructionInput(id=BAKE, text="Bake.")]


def saved_annotations(client: FakeSupabase) -> list[dict[str, Any]]:
    return sorted(client.tables["instruction_annotations"], key=lambda row: row["start_utf16"])


def test_saves_an_ingredient_and_a_timer_annotation() -> None:
    client = saved_recipe()

    update(client, BREAD, annotated(rest_timer(), flour_note()))

    rows = saved_annotations(client)
    assert [(row["id"], row["instruction_id"], row["recipe_id"], row["user_id"]) for row in rows] == [
        (FLOUR_NOTE, MIX, RECIPE, USER),
        (REST_TIMER, MIX, RECIPE, USER),
    ]
    assert rows[0]["ingredient_id"] == FLOUR
    assert (rows[1]["minimum_seconds"], rows[1]["maximum_seconds"]) == (600, 900)


def test_returns_annotations_under_their_instruction_sorted_by_range() -> None:
    client = saved_recipe()

    saved = update(client, BREAD, annotated(rest_timer(), flour_note()))

    assert [row["id"] for row in saved["instructions"][0]["annotations"]] == [FLOUR_NOTE, REST_TIMER]
    assert saved["instructions"][1]["annotations"] == []


def test_omitted_annotation_is_deleted() -> None:
    client = saved_recipe()
    update(client, BREAD, annotated(flour_note(), rest_timer()))
    client.tables["recipes"][0]["version"] = 1

    update(client, BREAD, annotated(rest_timer()))

    assert [row["id"] for row in saved_annotations(client)] == [REST_TIMER]


def test_moved_annotation_keeps_its_id() -> None:
    client = saved_recipe()
    update(client, BREAD, annotated(flour_note()))
    client.tables["recipes"][0]["version"] = 1

    update(client, BREAD, annotated(flour_note(start=5), text="Mix  flour."))

    assert [(row["id"], row["start_utf16"]) for row in saved_annotations(client)] == [(FLOUR_NOTE, 5)]


def test_deleting_an_ingredient_and_its_annotation_keeps_the_instruction_text() -> None:
    client = saved_recipe()
    update(client, BREAD, annotated(flour_note(), rest_timer()))
    client.tables["recipes"][0]["version"] = 1

    saved = update(client, [IngredientInput(id=SALT, text="salt")], annotated(rest_timer()))

    assert [row["id"] for row in saved_annotations(client)] == [REST_TIMER]
    assert saved["instructions"][0]["text"] == MIX_TEXT


def test_rejects_an_annotation_on_an_ingredient_the_save_removes() -> None:
    client = saved_recipe()

    with pytest.raises(RecipeAPIError) as raised:
        update(client, [IngredientInput(id=SALT, text="salt")], annotated(flour_note()))

    assert (raised.value.code, raised.value.details) == (
        "invalid_annotation",
        {"id": FLOUR_NOTE, "reason": "unknown_ingredient"},
    )
    assert client.writes == []


def test_rejects_an_annotation_id_from_another_recipe() -> None:
    client = saved_recipe()
    client.tables["instruction_annotations"].append({**flour_note(), "recipe_id": OTHER_RECIPE})

    with pytest.raises(RecipeAPIError) as raised:
        update(client, BREAD, annotated(flour_note()))

    assert (raised.value.code, raised.value.details) == (
        "invalid_annotation",
        {"id": FLOUR_NOTE, "reason": "belongs_to_another_recipe"},
    )
    assert client.writes == []


def test_stale_version_leaves_annotations_untouched() -> None:
    client = saved_recipe(version=2)
    client.tables["instruction_annotations"].append(
        {**flour_note(), "recipe_id": RECIPE, "instruction_id": MIX, "user_id": USER}
    )
    before = list(client.tables["instruction_annotations"])

    with pytest.raises(RecipeAPIError):
        update(client, BREAD, annotated(rest_timer()), expected_version=1)

    assert client.tables["instruction_annotations"] == before


def test_new_recipe_saves_its_annotations() -> None:
    client = FakeSupabase()
    payload = RecipeInput(title="Bread", ingredients=BREAD, instructions=annotated(flour_note()))

    saved = create_recipe(payload, (client, USER))

    assert [row["id"] for row in saved["instructions"][0]["annotations"]] == [FLOUR_NOTE]
