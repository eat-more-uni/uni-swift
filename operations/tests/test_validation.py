import pytest
from pydantic import ValidationError

from app.validation import IngredientInput, InstructionInput, RecipeInput, missing_for_publish

BREAD = "00000000-0000-0000-0000-0000000000b1"
TOAST = "00000000-0000-0000-0000-0000000000b2"


def complete_recipe(**changes: object) -> RecipeInput:
    values = {
        "title": "Toast",
        "status": "published",
        "ingredients": [IngredientInput(id=BREAD, text="Bread")],
        "instructions": [InstructionInput(id=TOAST, text="Toast it")],
    }
    values.update(changes)
    return RecipeInput(**values)


def test_accepts_complete_recipe() -> None:
    assert missing_for_publish(complete_recipe()) == []


def test_rejects_empty_title() -> None:
    assert missing_for_publish(complete_recipe(title="")) == ["title"]


def test_rejects_missing_ingredient() -> None:
    assert missing_for_publish(complete_recipe(ingredients=[])) == ["ingredients"]


def test_rejects_missing_instruction() -> None:
    assert missing_for_publish(complete_recipe(instructions=[])) == ["instructions"]


def test_tags_are_not_required_to_publish() -> None:
    assert missing_for_publish(complete_recipe(tags=[])) == []


def test_trims_and_deduplicates_tags_case_insensitively() -> None:
    recipe = complete_recipe(tags=[" Spicy ", "spicy", "Weeknight"])

    assert recipe.tags == ["Spicy", "Weeknight"]


@pytest.mark.parametrize("tag", ["", " ", "x" * 41])
def test_rejects_invalid_tag_length(tag: str) -> None:
    with pytest.raises(ValidationError):
        complete_recipe(tags=[tag])


def test_accepts_a_forty_character_tag() -> None:
    assert complete_recipe(tags=["x" * 40]).tags == ["x" * 40]


def test_rejects_whitespace_title() -> None:
    assert missing_for_publish(complete_recipe(title=" \n ")) == ["title"]


def test_rejects_ingredient_without_id() -> None:
    with pytest.raises(ValidationError):
        IngredientInput(text="Bread")


def test_rejects_instruction_without_id() -> None:
    with pytest.raises(ValidationError):
        InstructionInput(text="Toast it")


def test_rejects_two_ingredients_with_one_id() -> None:
    with pytest.raises(ValidationError):
        complete_recipe(
            ingredients=[IngredientInput(id=BREAD, text="Bread"), IngredientInput(id=BREAD, text="Butter")]
        )


def test_rejects_two_instructions_with_one_id() -> None:
    with pytest.raises(ValidationError):
        complete_recipe(
            instructions=[InstructionInput(id=TOAST, text="Toast"), InstructionInput(id=TOAST, text="Butter")]
        )
