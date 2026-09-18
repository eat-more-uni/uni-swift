from typing import Annotated, Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from supabase import Client

from .deps import current_user
from .extract import NoRecipeFound, extract_recipe
from .fetch import FetchError, RateLimiter, fetch_html
from .recipes import RecipeAPIError


router = APIRouter(prefix="/v1")
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]
limiter = RateLimiter()


class ImportRequest(BaseModel):
    url: str


def imported_html(request: ImportRequest, authenticated: Authenticated) -> str:
    _, user_id = authenticated
    if not limiter.allow(user_id):
        raise RecipeAPIError(
            "upstream_error",
            "import rate limit exceeded; try again in a minute",
            429,
        )
    try:
        return fetch_html(request.url)
    except FetchError as error:
        raise RecipeAPIError(
            error.code,
            error.message,
            error.status_code,
        ) from error


@router.post("/import")
def import_recipe(
    request: ImportRequest,
    html: Annotated[str, Depends(imported_html)],
) -> dict[str, Any]:
    try:
        return extract_recipe(html, request.url)
    except NoRecipeFound as error:
        raise RecipeAPIError(
            "no_recipe_found",
            "no recipe was found on that page",
            422,
        ) from error
