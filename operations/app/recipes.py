from datetime import datetime, timezone
from typing import Annotated, Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends
from fastapi.responses import JSONResponse
from supabase import Client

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


def _scalar_fields(recipe: RecipeInput) -> dict[str, Any]:
    return recipe.model_dump(exclude={"ingredients", "instructions", "expected_version"})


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


def _replace_children(
    supabase: Client,
    recipe_id: str,
    user_id: str,
    ingredients: list[IngredientInput],
    instructions: list[InstructionInput],
) -> None:
    supabase.table("recipe_ingredients").delete().eq(
        "recipe_id", recipe_id
    ).execute()
    if ingredients:
        supabase.table("recipe_ingredients").insert(
            [
                {
                    "recipe_id": recipe_id,
                    "user_id": user_id,
                    "position": position,
                    **ingredient.model_dump(),
                }
                for position, ingredient in enumerate(ingredients)
            ]
        ).execute()

    supabase.table("recipe_instructions").delete().eq(
        "recipe_id", recipe_id
    ).execute()
    if instructions:
        supabase.table("recipe_instructions").insert(
            [
                {
                    "recipe_id": recipe_id,
                    "user_id": user_id,
                    "position": position,
                    **instruction.model_dump(),
                }
                for position, instruction in enumerate(instructions)
            ]
        ).execute()


def _read_recipe(supabase: Client, recipe_id: str) -> dict[str, Any]:
    response = (
        supabase.table("recipes")
        .select(
            "*, ingredients:recipe_ingredients(*), "
            "instructions:recipe_instructions(*)"
        )
        .eq("id", recipe_id)
        .execute()
    )
    if not response.data:
        raise RecipeAPIError("not_found", "recipe not found", 404)

    recipe = response.data[0]
    recipe["ingredients"].sort(key=lambda child: child["position"])
    recipe["instructions"].sort(key=lambda child: child["position"])
    return recipe


@router.post("/recipes")
def create_recipe(recipe: RecipeInput, authenticated: Authenticated) -> dict[str, Any]:
    supabase, user_id = authenticated
    _validate_publish(recipe)

    created = (
        supabase.table("recipes")
        .insert({**_scalar_fields(recipe), "user_id": user_id})
        .execute()
    )
    if not created.data:
        raise RecipeAPIError("not_found", "recipe was not created", 404)

    recipe_id = created.data[0]["id"]
    _replace_children(
        supabase,
        recipe_id,
        user_id,
        recipe.ingredients,
        recipe.instructions,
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

    _replace_children(
        supabase,
        recipe_id_string,
        user_id,
        recipe.ingredients,
        recipe.instructions,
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
