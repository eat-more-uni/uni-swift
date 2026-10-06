from datetime import datetime, timezone
from typing import Annotated, Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends
from fastapi.responses import JSONResponse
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


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


_RECIPE_WITH_CHILDREN = (
    "*, ingredients:recipe_ingredients(*), "
    "instructions:recipe_instructions(*, annotations:instruction_annotations(*)), "
    "tags:recipe_tags(*)"
)

# Every annotation row carries every column, because a PostgREST batch
# upsert needs the same keys in each row.
_ANNOTATION_PAYLOAD = {"ingredient_id": None, "minimum_seconds": None, "maximum_seconds": None}


def _scalar_fields(recipe: RecipeInput) -> dict[str, Any]:
    return recipe.model_dump(exclude={"ingredients", "instructions", "tags", "expected_version"})


def _validate_publish(recipe: RecipeInput) -> None:
    if recipe.status != "published":
        return

    missing = missing_for_publish(recipe)
    if missing:
        raise RecipeAPIError(
            "incomplete",
            "recipe is incomplete",
            422,
            missing=missing,
        )


def _claim_recipe(
    supabase: Client,
    recipe_id: str,
    expected_version: int,
    scalar_fields: dict[str, Any],
) -> bool:
    claimed = (
        supabase.table("recipes")
        .update(
            {
                **scalar_fields,
                "version": expected_version + 1,
                "updated_at": now_iso(),
            }
        )
        .eq("id", recipe_id)
        .eq("version", expected_version)
        .execute()
    )
    return bool(claimed.data)


def _current_version(supabase: Client, recipe_id: str) -> int | None:
    current = (
        supabase.table("recipes")
        .select("version")
        .eq("id", recipe_id)
        .execute()
    )
    return current.data[0]["version"] if current.data else None


_CHILD_TABLES = ("recipe_ingredients", "recipe_instructions")


def _child_rows(
    recipe_id: str,
    user_id: str,
    ingredients: list[IngredientInput],
    instructions: list[InstructionInput],
) -> dict[str, list[dict[str, Any]]]:
    """Each child table's rows, positioned by array order."""
    return {
        table: [
            {
                **child.model_dump(mode="json", exclude={"annotations"}),
                "recipe_id": recipe_id,
                "user_id": user_id,
                "position": position,
            }
            for position, child in enumerate(children)
        ]
        for table, children in zip(_CHILD_TABLES, (ingredients, instructions))
    }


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


def _annotation_rows(recipe_id: str, user_id: str, instructions: list[InstructionInput]) -> list[dict[str, Any]]:
    return [
        {
            **_ANNOTATION_PAYLOAD,
            **annotation.model_dump(mode="json"),
            "instruction_id": str(instruction.id),
            "recipe_id": recipe_id,
            "user_id": user_id,
        }
        for instruction in instructions
        for annotation in instruction.annotations
    ]


def _reconcile(
    supabase: Client,
    recipe_id: str,
    user_id: str,
    ingredients: list[IngredientInput],
    instructions: list[InstructionInput],
    tags: list[str],
) -> None:
    """Brings the recipe's tags, children, and annotations in line with the
    request. Annotations go last, once the rows they point at exist."""
    annotations = _annotation_rows(recipe_id, user_id, instructions)
    existing = supabase.table("instruction_annotations").select("id").eq("recipe_id", recipe_id).execute()
    kept = {row["id"] for row in annotations}
    omitted = sorted(row["id"] for row in existing.data if row["id"] not in kept)
    if omitted:
        supabase.table("instruction_annotations").delete().in_("id", omitted).execute()

    _reconcile_children(supabase, recipe_id, user_id, ingredients, instructions)

    supabase.table("recipe_tags").delete().eq("recipe_id", recipe_id).execute()
    if tags:
        supabase.table("recipe_tags").insert(
            [
                {"recipe_id": recipe_id, "user_id": user_id, "name": tag}
                for tag in tags
            ]
        ).execute()

    if annotations:
        supabase.table("instruction_annotations").upsert(annotations, on_conflict="id").execute()


def _reconcile_children(
    supabase: Client,
    recipe_id: str,
    user_id: str,
    ingredients: list[IngredientInput],
    instructions: list[InstructionInput],
) -> None:
    """Brings the recipe's children in line with the request by ID: omitted
    children are deleted, the rest upserted in one batch per table. Positions
    are deferrable-unique, so one upsert can swap them without changing IDs."""
    incoming = _child_rows(recipe_id, user_id, ingredients, instructions)
    for table, rows in incoming.items():
        existing = supabase.table(table).select("id").eq("recipe_id", recipe_id).execute()
        kept = {row["id"] for row in rows}
        omitted = sorted(row["id"] for row in existing.data if row["id"] not in kept)
        if omitted:
            supabase.table(table).delete().in_("id", omitted).execute()
    for table, rows in incoming.items():
        if rows:
            supabase.table(table).upsert(rows, on_conflict="id").execute()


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


@router.post("/recipes")
def create_recipe(recipe: RecipeInput, authenticated: Authenticated) -> dict[str, Any]:
    supabase, user_id = authenticated
    _validate_publish(recipe)
    _reject_foreign_children(supabase, None, recipe.ingredients, recipe.instructions)
    _reject_invalid_annotations(supabase, None, recipe)

    created = (
        supabase.table("recipes")
        .insert({**_scalar_fields(recipe), "user_id": user_id})
        .execute()
    )
    if not created.data:
        raise RecipeAPIError("not_found", "recipe was not created", 404)

    recipe_id = created.data[0]["id"]
    _reconcile(
        supabase,
        recipe_id,
        user_id,
        recipe.ingredients,
        recipe.instructions,
        recipe.tags,
    )
    return _read_recipe(supabase, recipe_id)


@router.put("/recipes/{recipe_id}")
def update_recipe(
    recipe_id: UUID,
    recipe: RecipeUpdate,
    authenticated: Authenticated,
) -> dict[str, Any]:
    supabase, user_id = authenticated
    recipe_id_string = str(recipe_id)
    _validate_publish(recipe)
    _reject_foreign_children(supabase, recipe_id_string, recipe.ingredients, recipe.instructions)
    _reject_invalid_annotations(supabase, recipe_id_string, recipe)

    if not _claim_recipe(
        supabase,
        recipe_id_string,
        recipe.expected_version,
        _scalar_fields(recipe),
    ):
        raise RecipeAPIError(
            "conflict",
            "recipe changed; reload and try again",
            409,
            current_version=_current_version(supabase, recipe_id_string),
        )

    _reconcile(
        supabase,
        recipe_id_string,
        user_id,
        recipe.ingredients,
        recipe.instructions,
        recipe.tags,
    )
    return _read_recipe(supabase, recipe_id_string)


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
