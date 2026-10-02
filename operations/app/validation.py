from typing import Literal, Self
from uuid import UUID

from pydantic import BaseModel, Field, model_validator


class IngredientInput(BaseModel):
    # The app gives every ingredient its ID, new ones included, so the ID
    # survives renames and reorders and annotations can rely on it.
    id: UUID
    text: str
    quantity: str | None = None
    unit: str | None = None


class InstructionInput(BaseModel):
    id: UUID
    text: str


class RecipeInput(BaseModel):
    title: str = ""
    source_url: str | None = None
    source_name: str | None = None
    notes: str | None = None
    status: Literal["draft", "published"] = "draft"
    ingredients: list[IngredientInput] = Field(default_factory=list)
    instructions: list[InstructionInput] = Field(default_factory=list)

    @model_validator(mode="after")
    def child_ids_are_unique(self) -> Self:
        for kind, children in (("ingredient", self.ingredients), ("instruction", self.instructions)):
            ids = [child.id for child in children]
            if len(ids) != len(set(ids)):
                raise ValueError(f"two {kind}s share an id")
        return self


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
