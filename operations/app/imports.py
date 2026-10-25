import logging
import os
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, Field
from supabase import Client

from .deps import current_user
from .extract import NoRecipeFound, extract_recipe
from .fetch import FetchError, RateLimiter, fetch_html, fetch_image
from .page_metadata import enrich_recipe, extract_page_metadata, safe_image_url
from .recipes import RecipeAPIError
from .social_import import SocialImportError, import_social_caption, social_platform
from .web_text_import import MAX_PROMPT_CHARS, WebTextImportError, import_recipe_text, import_web_text


router = APIRouter(prefix="/v1")
logger = logging.getLogger(__name__)
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]
limiter = RateLimiter()
image_limiter = RateLimiter()


class ImportRequest(BaseModel):
    url: str


class TextImportRequest(BaseModel):
    text: str
    source_url: str | None = None
    image_url: str | None = None
    tags: list[str] = Field(default_factory=list, max_length=20)


def imported_html(request: ImportRequest, authenticated: Authenticated) -> str | None:
    _, user_id = authenticated
    if not limiter.allow(user_id):
        raise RecipeAPIError(
            "upstream_error",
            "import rate limit exceeded; try again in a minute",
            429,
        )
    try:
        if social_platform(request.url):
            return None
    except SocialImportError as error:
        logger.info("social_import error=%s", error.code)
        raise RecipeAPIError(error.code, error.message, error.status_code) from error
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
    html: Annotated[str | None, Depends(imported_html)],
) -> dict[str, Any]:
    platform = social_platform(request.url)
    if platform:
        enabled = {value.strip() for value in os.getenv("SOCIAL_ENABLED_PLATFORMS", "").split(",")}
        if os.getenv("SOCIAL_EGRESS_VERIFIED") != "1" or platform not in enabled:
            raise RecipeAPIError(
                "social_unavailable",
                "Import from this social site is not available yet. Create manually.",
                422,
            )
        if not os.getenv("OPENAI_API_KEY"):
            raise RecipeAPIError(
                "social_unavailable",
                "Social import is not configured yet. Create manually.",
                503,
            )
        try:
            from openai import OpenAI

            client = OpenAI(timeout=20.0, max_retries=0)
            return import_social_caption(request.url, client)
        except SocialImportError as error:
            logger.info("social_import platform=%s error=%s", platform, error.code)
            raise RecipeAPIError(error.code, error.message, error.status_code) from error
    assert html is not None
    metadata = extract_page_metadata(html, request.url)
    try:
        structured = extract_recipe(html, request.url)
    except NoRecipeFound:
        structured = None
    if structured and (structured.get("ingredients") or structured.get("instructions")):
        return enrich_recipe(structured, metadata)

    client = None
    if os.getenv("OPENAI_API_KEY"):
        from openai import OpenAI

        client = OpenAI(timeout=20.0, max_retries=0)
    try:
        return enrich_recipe(import_web_text(html, request.url, client), metadata)
    except WebTextImportError as error:
        logger.info("web_text_import error=%s", error.code)
        if structured is not None and error.code not in {"unsafe_source", "screening_unavailable", "quota_exhausted"}:
            return enrich_recipe(structured, metadata)
        raise RecipeAPIError(error.code, error.message, error.status_code) from error


@router.post("/import/image")
def import_image(
    image: Annotated[tuple[bytes, str], Depends(imported_image)],
) -> Response:
    body, content_type = image
    return Response(content=body, media_type=content_type)


@router.post("/import/text")
def import_text_recipe(request: TextImportRequest, authenticated: Authenticated) -> dict[str, Any]:
    _, user_id = authenticated
    if not limiter.allow(user_id):
        raise RecipeAPIError("upstream_error", "import rate limit exceeded; try again in a minute", 429)
    if len(request.text) > MAX_PROMPT_CHARS:
        raise RecipeAPIError("too_large", "Recipe text is too long. Select a shorter excerpt.", 413)
    if request.source_url and (len(request.source_url) > 2048 or not request.source_url.startswith(("https://", "http://"))):
        raise RecipeAPIError("invalid_url", "Enter a valid source URL.", 422)
    client = None
    if os.getenv("OPENAI_API_KEY"):
        from openai import OpenAI

        client = OpenAI(timeout=20.0, max_retries=0)
    try:
        result = import_recipe_text(request.text, request.source_url, client)
        image_url = safe_image_url(request.image_url, request.source_url or request.image_url or "")
        if image_url:
            result["image_url"] = image_url
            result["warnings"] = [warning for warning in result.get("warnings", []) if warning != "missing_image"]
        tags: list[str] = []
        for raw in request.tags[:20]:
            tag = " ".join(raw.split())
            if 1 <= len(tag) <= 40 and tag.casefold() not in {value.casefold() for value in tags}:
                tags.append(tag)
                if len(tags) == 10:
                    break
        if tags:
            result["tags"] = tags
        return result
    except WebTextImportError as error:
        logger.info("text_import error=%s", error.code)
        raise RecipeAPIError(error.code, error.message, error.status_code) from error
