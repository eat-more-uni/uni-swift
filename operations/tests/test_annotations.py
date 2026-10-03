from typing import Any

import pytest
from pydantic import ValidationError

from app.annotations import find_invalid_annotation
from app.validation import IngredientInput, InstructionInput, RecipeInput

FLOUR = "00000000-0000-0000-0000-0000000000f1"
SALT = "00000000-0000-0000-0000-0000000000f2"
MIX = "00000000-0000-0000-0000-0000000000e1"
BAKE = "00000000-0000-0000-0000-0000000000e2"
FIRST = "00000000-0000-0000-0000-0000000000a1"
SECOND = "00000000-0000-0000-0000-0000000000a2"


def ingredient(start: int, length: int, surface: str, ingredient_id: str = FLOUR, id: str = FIRST) -> dict[str, Any]:
    return {
        "id": id,
        "kind": "ingredient",
        "origin": "manual",
        "start_utf16": start,
        "length_utf16": length,
        "surface_text": surface,
        "ingredient_id": ingredient_id,
    }


def timer(start: int, length: int, surface: str, minimum: int, maximum: int, id: str = SECOND) -> dict[str, Any]:
    return {
        "id": id,
        "kind": "timer",
        "origin": "automatic",
        "start_utf16": start,
        "length_utf16": length,
        "surface_text": surface,
        "minimum_seconds": minimum,
        "maximum_seconds": maximum,
    }


def recipe(text: str, *annotations: dict[str, Any], more: list[InstructionInput] | None = None) -> RecipeInput:
    return RecipeInput(
        ingredients=[IngredientInput(id=FLOUR, text="flour"), IngredientInput(id=SALT, text="salt")],
        instructions=[InstructionInput(id=MIX, text=text, annotations=list(annotations)), *(more or [])],
    )


def problem(recipe: RecipeInput) -> tuple[str, str] | None:
    found = find_invalid_annotation(recipe)
    return (str(found.id), found.reason) if found else None


def test_accepts_an_ingredient_and_a_timer() -> None:
    saved = recipe(
        "Mix the flour, rest 10 minutes.",
        ingredient(8, 5, "flour"),
        timer(20, 10, "10 minutes", 600, 600),
    )

    assert problem(saved) is None


def test_accepts_an_instruction_without_annotations() -> None:
    assert problem(recipe("Mix.")) is None


def test_measures_ranges_in_utf16_after_an_emoji() -> None:
    # The emoji is two UTF-16 code units, so "flour" starts at 7, not 6.
    assert problem(recipe("Mix 🥣 flour.", ingredient(7, 5, "flour"))) is None


def test_accepts_a_non_ascii_surface() -> None:
    assert problem(recipe("Add the jalapeño.", ingredient(8, 8, "jalapeño"))) is None


def test_accepts_a_range_ending_at_the_last_code_unit() -> None:
    assert problem(recipe("Add flour", ingredient(4, 5, "flour"))) is None


def test_rejects_a_range_past_the_end() -> None:
    assert problem(recipe("Add flour", ingredient(5, 5, "flour"))) == (FIRST, "out_of_bounds")


def test_rejects_a_range_that_splits_an_emoji() -> None:
    assert problem(recipe("Mix 🥣 flour.", ingredient(5, 2, "� "))) == (FIRST, "splits_character")


def test_rejects_a_surface_that_differs_from_the_text() -> None:
    assert problem(recipe("Mix the flour.", ingredient(8, 5, "Flour"))) == (FIRST, "surface_mismatch")


def test_rejects_overlapping_annotations() -> None:
    saved = recipe(
        "Rest 10 minutes.",
        ingredient(5, 2, "10"),
        timer(5, 10, "10 minutes", 600, 600),
    )

    assert problem(saved) == (SECOND, "overlap")


def test_allows_annotations_that_touch() -> None:
    saved = recipe("saltflour", ingredient(0, 4, "salt", SALT, id=SECOND), ingredient(4, 5, "flour"))

    assert problem(saved) is None


def test_rejects_an_ingredient_missing_from_the_recipe() -> None:
    other = "00000000-0000-0000-0000-0000000000f9"

    assert problem(recipe("Add flour", ingredient(4, 5, "flour", other))) == (FIRST, "unknown_ingredient")


def test_rejects_an_annotation_id_used_twice() -> None:
    saved = recipe(
        "Mix flour.",
        ingredient(4, 5, "flour"),
        more=[InstructionInput(id=BAKE, text="Bake flour.", annotations=[ingredient(5, 5, "flour")])],
    )

    assert problem(saved) == (FIRST, "duplicate_id")


def test_rejects_a_timer_range_that_ends_before_it_starts() -> None:
    assert problem(recipe("Rest 10 minutes.", timer(5, 10, "10 minutes", 600, 300))) == (SECOND, "reversed_range")


@pytest.mark.parametrize("seconds", [0, -60, 1.5])
def test_rejects_a_timer_without_a_positive_whole_number_of_seconds(seconds: float) -> None:
    with pytest.raises(ValidationError):
        recipe("Rest 10 minutes.", timer(5, 10, "10 minutes", seconds, 600))  # type: ignore[arg-type]


def test_rejects_an_empty_range() -> None:
    with pytest.raises(ValidationError):
        recipe("Mix.", ingredient(0, 0, ""))


def test_rejects_an_unknown_kind() -> None:
    with pytest.raises(ValidationError):
        recipe("Mix.", {**ingredient(0, 3, "Mix"), "kind": "cookware"})

