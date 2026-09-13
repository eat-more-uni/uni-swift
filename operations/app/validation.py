from typing import Literal

from pydantic import BaseModel, Field


class IngredientInput(BaseModel):
    text: str
    quantity: str | None = None
    unit: str | None = None


class InstructionInput(BaseModel):
    text: str


class RecipeInput(BaseModel):
    title: str = ""
    source_url: str | None = None
    source_name: str | None = None
    notes: str | None = None
    status: Literal["draft", "published"] = "draft"
    ingredients: list[IngredientInput] = Field(default_factory=list)
    instructions: list[InstructionInput] = Field(default_factory=list)


class RecipeUpdate(RecipeInput):
    expected_version: int = Field(ge=1)


class RecipeDelete(BaseModel):
    expected_version: int = Field(ge=1)


PUBLISH_RULES = {
    "title": lambda recipe: bool(recipe.title.strip()),
    "ingredients": lambda recipe: len(recipe.ingredients) > 0,
    "instructions": lambda recipe: len(recipe.instructions) > 0,
}


def missing_for_publish(recipe: RecipeInput) -> list[str]:
    return [field for field, allowed in PUBLISH_RULES.items() if not allowed(recipe)]
