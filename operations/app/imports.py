from typing import Annotated, Any

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel
from supabase import Client

from .deps import current_user
from .extract import NoRecipeFound, extract_recipe
from .fetch import FetchError, RateLimiter, fetch_html, fetch_image
from .recipes import RecipeAPIError


router = APIRouter(prefix="/v1")
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]
limiter = RateLimiter()
image_limiter = RateLimiter()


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


def imported_image(
    request: ImportRequest,
    authenticated: Authenticated,
) -> tuple[bytes, str]:
    _, user_id = authenticated
    if not image_limiter.allow(user_id):
        raise RecipeAPIError(
            "upstream_error",
            "cover import rate limit exceeded; try again in a minute",
            429,
        )
    try:
        return fetch_image(request.url)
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


@router.post("/import/image")
def import_image(
    image: Annotated[tuple[bytes, str], Depends(imported_image)],
) -> Response:
    body, content_type = image
    return Response(content=body, media_type=content_type)
