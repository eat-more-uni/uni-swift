from typing import Annotated, Literal, Self
from uuid import UUID

from pydantic import BaseModel, Field, model_validator


class IngredientInput(BaseModel):
    # The app gives every ingredient its ID, new ones included, so the ID
    # survives renames and reorders and annotations can rely on it.
    id: UUID
    text: str
    quantity: str | None = None
    unit: str | None = None


class AnnotationBase(BaseModel):
    """A span of instruction text, in zero-based UTF-16 offsets with an
    exclusive end, the way NSRange counts. `surface_text` repeats the span
    so the API can check the range still points at it."""

    id: UUID
    origin: Literal["manual", "automatic"]
    start_utf16: int = Field(ge=0)
    length_utf16: int = Field(gt=0)
    surface_text: str = Field(min_length=1)


class IngredientAnnotationInput(AnnotationBase):
    kind: Literal["ingredient"]
    ingredient_id: UUID


class TimerAnnotationInput(AnnotationBase):
    """A fixed duration has equal minimum and maximum."""

    kind: Literal["timer"]
    minimum_seconds: int = Field(gt=0, strict=True)
    maximum_seconds: int = Field(gt=0, strict=True)


AnnotationInput = Annotated[
    IngredientAnnotationInput | TimerAnnotationInput,
    Field(discriminator="kind"),
]


class InstructionInput(BaseModel):
    id: UUID
    text: str
    annotations: list[AnnotationInput] = Field(default_factory=list)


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
