from typing import Annotated, Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends
from fastapi.responses import JSONResponse
from postgrest.exceptions import APIError
from supabase import Client

from .annotations import find_invalid_annotation
from .deps import current_user
from .validation import (
    IngredientInput,
    InstructionInput,
    RecipeDelete,
    RecipeInput,
    RecipeUpdate,
    missing_for_publish,
)

router = APIRouter(prefix="/v1")
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]


class RecipeAPIError(Exception):
    def __init__(
        self,
        code: str,
        message: str,
        status_code: int,
        **details: Any,
    ) -> None:
        self.code = code
        self.message = message
        self.status_code = status_code
        self.details = details


def error_response(error: RecipeAPIError) -> JSONResponse:
    return JSONResponse(
        status_code=error.status_code,
        content={
            "code": error.code,
            "message": error.message,
            "correlation_id": str(uuid4()),
            **error.details,
        },
    )


_RECIPE_WITH_CHILDREN = (
    "*, ingredients:recipe_ingredients(*), "
    "instructions:recipe_instructions(*, annotations:instruction_annotations(*)), "
    "tags:recipe_tags(*)"
)
_CHILD_TABLES = ("recipe_ingredients", "recipe_instructions")


def _validate_publish(recipe: RecipeInput) -> None:
    if recipe.status != "published":
        return
    missing = missing_for_publish(recipe)
    if missing:
        raise RecipeAPIError("incomplete", "recipe is incomplete", 422, missing=missing)


def _current_version(supabase: Client, recipe_id: str) -> int | None:
    current = (
        supabase.table("recipes")
        .select("version")
        .eq("id", recipe_id)
        .execute()
    )
    return current.data[0]["version"] if current.data else None


def _reject_foreign_children(
    supabase: Client,
    recipe_id: str | None,
    ingredients: list[IngredientInput],
    instructions: list[InstructionInput],
) -> None:
    """Refuses child IDs already used by another recipe, before anything is
    written. A new recipe (recipe_id None) can't reuse any existing ID."""
    for table, children in zip(_CHILD_TABLES, (ingredients, instructions)):
        ids = [str(child.id) for child in children]
        if not ids:
            continue
        existing = supabase.table(table).select("id, recipe_id").in_("id", ids).execute()
        for row in existing.data:
            if row["recipe_id"] != recipe_id:
                raise RecipeAPIError(
                    "invalid_child",
                    "that id belongs to another recipe",
                    422,
                    id=row["id"],
                )


def _reject_invalid_annotations(supabase: Client, recipe_id: str | None, recipe: RecipeInput) -> None:
    """Refuses a save with an annotation that breaks the range rules or
    whose ID another recipe already uses, before anything is written."""
    invalid = find_invalid_annotation(recipe)
    if invalid:
        raise RecipeAPIError(
            "invalid_annotation",
            "an annotation doesn't fit its instruction",
            422,
            id=str(invalid.id),
            reason=invalid.reason,
        )

    ids = [str(annotation.id) for instruction in recipe.instructions for annotation in instruction.annotations]
    if not ids:
        return
    existing = supabase.table("instruction_annotations").select("id, recipe_id").in_("id", ids).execute()
    for row in existing.data:
        if row["recipe_id"] != recipe_id:
            raise RecipeAPIError(
                "invalid_annotation",
                "that id belongs to another recipe",
                422,
                id=row["id"],
                reason="belongs_to_another_recipe",
            )


def _read_recipe(supabase: Client, recipe_id: str) -> dict[str, Any]:
    response = (
        supabase.table("recipes")
        .select(_RECIPE_WITH_CHILDREN)
        .eq("id", recipe_id)
        .execute()
    )
    if not response.data:
        raise RecipeAPIError("not_found", "recipe not found", 404)
    recipe = response.data[0]
    recipe["ingredients"].sort(key=lambda child: child["position"])
    recipe["instructions"].sort(key=lambda child: child["position"])
    for instruction in recipe["instructions"]:
        instruction["annotations"].sort(key=lambda annotation: annotation["start_utf16"])
    return recipe


def _save_recipe(
    supabase: Client, recipe: RecipeInput, recipe_id: str | None = None, expected_version: int | None = None,
) -> dict[str, Any]:
    _validate_publish(recipe)
    _reject_foreign_children(supabase, recipe_id, recipe.ingredients, recipe.instructions)
    _reject_invalid_annotations(supabase, recipe_id, recipe)
    try:
        saved = supabase.rpc("save_kitchen_recipe", {
            "target_id": recipe_id,
            "expected_version": expected_version,
            "recipe": recipe.model_dump(mode="json", exclude={"expected_version"}),
        }).execute().data
    except APIError as error:
        if error.code == "42501":
            raise RecipeAPIError("social_access", "Social access is unavailable.", 403) from None
        if error.code == "P0002":
            raise RecipeAPIError("source_unavailable", "That shared recipe is no longer available.", 404) from None
        if error.code == "PT422":
            raise RecipeAPIError("invalid_child", "That line belongs to another recipe.", 422) from None
        if error.code in {"23514", "22023"}:
            raise RecipeAPIError("invalid_recipe", "Check the recipe fields and audience before saving.", 422) from None
        raise
    if "current_version" in saved:
        raise RecipeAPIError(
            "conflict", "recipe changed; reload and try again", 409, current_version=saved["current_version"],
        )
    return _read_recipe(supabase, saved["id"])


@router.post("/recipes")
def create_recipe(recipe: RecipeInput, authenticated: Authenticated) -> dict[str, Any]:
    supabase, _ = authenticated
    return _save_recipe(supabase, recipe)


@router.put("/recipes/{recipe_id}")
def update_recipe(
    recipe_id: UUID,
    recipe: RecipeUpdate,
    authenticated: Authenticated,
) -> dict[str, Any]:
    supabase, _ = authenticated
    return _save_recipe(supabase, recipe, str(recipe_id), recipe.expected_version)


@router.delete("/recipes/{recipe_id}")
def delete_recipe(
    recipe_id: UUID,
    request: RecipeDelete,
    authenticated: Authenticated,
) -> dict[str, Any]:
    supabase, _ = authenticated
    recipe_id_string = str(recipe_id)
    deleted = (
        supabase.table("recipes")
        .delete()
        .eq("id", recipe_id_string)
        .eq("version", request.expected_version)
        .execute()
    )
    if not deleted.data:
        raise RecipeAPIError(
            "conflict",
            "recipe changed; reload and try again",
            409,
            current_version=_current_version(supabase, recipe_id_string),
        )

    return {"id": recipe_id_string, "deleted": True}
