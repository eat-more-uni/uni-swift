from typing import Annotated, Literal, Self
from uuid import UUID

from pydantic import BaseModel, Field, field_validator, model_validator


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
    social_audience: Literal["private", "public"] | None = None
    origin: Literal["original", "import"] | None = None
    copied_from_recipe_id: UUID | None = None
    tags: list[str] = Field(default_factory=list)
    ingredients: list[IngredientInput] = Field(default_factory=list)
    instructions: list[InstructionInput] = Field(default_factory=list)

    @field_validator("tags")
    @classmethod
    def normalize_tags(cls, tags: list[str]) -> list[str]:
        normalized: list[str] = []
        seen: set[str] = set()
        for tag in tags:
            name = tag.strip()
            if not 1 <= len(name) <= 40:
                raise ValueError("tag names must be between 1 and 40 characters")
            comparison_name = name.casefold()
            if comparison_name not in seen:
                normalized.append(name)
                seen.add(comparison_name)
        return normalized

    @model_validator(mode="after")
    def child_ids_are_unique(self) -> Self:
        for kind, children in (("ingredient", self.ingredients), ("instruction", self.instructions)):
            ids = [child.id for child in children]
            if len(ids) != len(set(ids)):
                raise ValueError(f"two {kind}s share an id")
        return self

    @model_validator(mode="after")
    def validate_social_intent(self) -> Self:
        if self.social_audience == "public" and self.status == "draft":
            raise ValueError("drafts cannot be public")
        if self.origin is not None and self.copied_from_recipe_id is not None:
            raise ValueError("a copy gets its origin from the shared recipe")
        return self


class RecipeUpdate(RecipeInput):
    expected_version: int = Field(ge=1)

    @model_validator(mode="after")
    def preserve_origin(self) -> Self:
        if self.origin is not None or self.copied_from_recipe_id is not None:
            raise ValueError("recipe origin cannot be changed")
        return self


class RecipeDelete(BaseModel):
    expected_version: int = Field(ge=1)


PUBLISH_RULES = {
    "title": lambda recipe: bool(recipe.title.strip()),
    "ingredients": lambda recipe: len(recipe.ingredients) > 0,
    "instructions": lambda recipe: len(recipe.instructions) > 0,
}


def missing_for_publish(recipe: RecipeInput) -> list[str]:
    return [field for field, allowed in PUBLISH_RULES.items() if not allowed(recipe)]
