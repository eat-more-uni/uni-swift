from app.validation import IngredientInput, InstructionInput, RecipeInput, missing_for_publish


def complete_recipe(**changes: object) -> RecipeInput:
    values = {
        "title": "Toast",
        "status": "published",
        "ingredients": [IngredientInput(text="Bread")],
        "instructions": [InstructionInput(text="Toast it")],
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


def test_rejects_whitespace_title() -> None:
    assert missing_for_publish(complete_recipe(title=" \n ")) == ["title"]
