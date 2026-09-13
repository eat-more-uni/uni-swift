from concurrent.futures import ThreadPoolExecutor
from copy import deepcopy
from threading import Lock
from typing import Any

import pytest

from app.recipes import RecipeAPIError, _claim_recipe, _replace_children, update_recipe
from app.validation import IngredientInput, RecipeUpdate


class Response:
    def __init__(self, data: list[dict[str, Any]]) -> None:
        self.data = data


class Query:
    def __init__(self, response: Response) -> None:
        self.response = response

    def __getattr__(self, _: str) -> Any:
        return lambda *args, **kwargs: self

    def execute(self) -> Response:
        return self.response


class SequenceClient:
    def __init__(self, responses: list[Response]) -> None:
        self.responses = responses
        self.tables: list[str] = []

    def table(self, name: str) -> Query:
        self.tables.append(name)
        return Query(self.responses.pop(0))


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


class RecordingClient:
    def __init__(self, ingredients: list[dict[str, Any]]) -> None:
        self.rows = {
            "recipe_ingredients": deepcopy(ingredients),
            "recipe_instructions": [],
        }

    def table(self, name: str) -> "RecordingQuery":
        return RecordingQuery(self.rows, name)


class RecordingQuery:
    def __init__(self, rows: dict[str, list[dict[str, Any]]], table: str) -> None:
        self.rows = rows
        self.table = table
        self.action = ""
        self.values: list[dict[str, Any]] = []

    def delete(self) -> "RecordingQuery":
        self.action = "delete"
        return self

    def insert(self, values: list[dict[str, Any]]) -> "RecordingQuery":
        self.action = "insert"
        self.values = values
        return self

    def eq(self, _column: str, _value: Any) -> "RecordingQuery":
        return self

    def execute(self) -> Response:
        if self.action == "delete":
            self.rows[self.table] = []
        elif self.action == "insert":
            self.rows[self.table] = deepcopy(self.values)
        return Response(deepcopy(self.rows[self.table]))


def ingredient(text: str) -> IngredientInput:
    return IngredientInput(text=text)


def replace_ingredients(
    client: RecordingClient,
    ingredients: list[IngredientInput],
) -> list[dict[str, Any]]:
    _replace_children(client, "recipe-id", "user-id", ingredients, [])
    return client.rows["recipe_ingredients"]


def test_stale_version_leaves_children_untouched() -> None:
    client = SequenceClient([Response([]), Response([{"version": 2}])])
    children = [{"text": "Original", "position": 0}]
    before = deepcopy(children)
    payload = RecipeUpdate(
        title="Changed",
        status="draft",
        expected_version=1,
        ingredients=[ingredient("Replacement")],
    )

    with pytest.raises(RecipeAPIError) as raised:
        update_recipe("recipe-id", payload, (client, "user-id"))

    assert raised.value.status_code == 409
    assert children == before
    assert client.tables == ["recipes", "recipes"]


def test_allows_exactly_one_concurrent_claim() -> None:
    client = AtomicClient()

    def claim() -> bool:
        return _claim_recipe(client, "recipe-id", 1, {"title": "Changed"})

    with ThreadPoolExecutor(max_workers=2) as executor:
        results = list(executor.map(lambda _: claim(), range(2)))

    assert sorted(results) == [False, True]


def test_reorder_assigns_contiguous_positions() -> None:
    client = RecordingClient(
        [{"text": "Flour", "position": 0}, {"text": "Salt", "position": 1}]
    )

    rows = replace_ingredients(client, [ingredient("Salt"), ingredient("Flour")])

    assert [(row["text"], row["position"]) for row in rows] == [
        ("Salt", 0),
        ("Flour", 1),
    ]


def test_insert_in_middle_assigns_contiguous_positions() -> None:
    client = RecordingClient(
        [{"text": "Flour", "position": 0}, {"text": "Salt", "position": 1}]
    )

    rows = replace_ingredients(
        client,
        [ingredient("Flour"), ingredient("Water"), ingredient("Salt")],
    )

    assert [row["position"] for row in rows] == [0, 1, 2]


def test_delete_all_removes_every_child() -> None:
    client = RecordingClient([{"text": "Flour", "position": 0}])

    rows = replace_ingredients(client, [])

    assert rows == []
