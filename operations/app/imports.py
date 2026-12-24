import logging
import os
from typing import Annotated, Any

from fastapi import APIRouter, Depends, Request, Response
from pydantic import BaseModel, Field
from supabase import Client

from .deps import current_user
from .extract import NoRecipeFound, extract_recipe
from .fetch import FetchError, RateLimiter, fetch_html, fetch_image
from .page_metadata import PageMetadata, enrich_recipe, extract_page_metadata, safe_image_url
from .recipes import RecipeAPIError
from .reel_import import MAX_BODY_BYTES, ReelImportError, ReelRequest, import_reel
from .social_import import SocialImportError, import_post_caption, import_social_caption, social_platform
from .social_post import CaptionImportError, CaptionSource, caption_source, import_pasted_caption
from .web_text_import import MAX_PROMPT_CHARS, WebTextImportError, import_recipe_text, import_web_text


router = APIRouter(prefix="/v1")
logger = logging.getLogger(__name__)
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]
limiter = RateLimiter()
image_limiter = RateLimiter()
reel_limiter = RateLimiter(limit=4, window_seconds=600)
LEGACY_SOCIAL_PLATFORMS = frozenset({"youtube"})


class ImportRequest(BaseModel):
    url: str
    shared_text: str | None = Field(default=None, max_length=MAX_PROMPT_CHARS)
    shared_image_url: str | None = None


class TextImportRequest(BaseModel):
    text: str
    source_url: str | None = None
    image_url: str | None = None


def _caption_source(url: str) -> CaptionSource | None:
    try:
        return caption_source(url)
    except CaptionImportError as error:
        raise RecipeAPIError(error.code, error.message, 422) from error


def imported_html(request: ImportRequest, authenticated: Authenticated) -> str | FetchError | CaptionSource | None:
    _, user_id = authenticated
    if not limiter.allow(user_id):
        raise RecipeAPIError(
            "upstream_error",
            "import rate limit exceeded; try again in a minute",
            429,
        )
    if source := _caption_source(request.url):
        return source
    try:
        if social_platform(request.url):
            return None
    except SocialImportError as error:
        logger.info("social_import error=%s", error.code)
        raise RecipeAPIError(error.code, error.message, error.status_code) from error
    try:
        return fetch_html(request.url)
    except FetchError as error:
        if request.shared_text and error.code not in {"invalid_url", "blocked_address", "unsupported_social_link"}:
            return error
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


def _caption_model_client() -> Any | None:
    if not os.getenv("OPENAI_API_KEY"):
        return None
    try:
        from openai import OpenAI

        return OpenAI(timeout=12.0, max_retries=0)
    except Exception:
        return None


@router.post("/import")
def import_recipe(
    request: ImportRequest,
    html: Annotated[str | FetchError | CaptionSource | None, Depends(imported_html)],
) -> dict[str, Any]:
    if isinstance(html, CaptionSource):
        if os.getenv("SOCIAL_EGRESS_VERIFIED") == "1":
            try:
                return import_post_caption(html, _caption_model_client)
            except (CaptionImportError, SocialImportError) as error:
                logger.warning("social_import stage=caption error=%s detail=%s", error.code, error.message)
                if error.code in {"unsafe_source", "screening_unavailable", "quota_exhausted", "multiple_recipes"}:
                    raise RecipeAPIError(error.code, error.message, error.status_code) from error
        else:
            logger.warning("social_import stage=caption error=fetch_disabled detail=SOCIAL_EGRESS_VERIFIED is not 1")
        raise RecipeAPIError(
            "social_caption_required",
            "Uni couldn’t import a recipe from this post’s caption. Paste the written recipe in Uni instead.",
            422,
        )
    platform = social_platform(request.url)
    if platform:
        if os.getenv("SOCIAL_EGRESS_VERIFIED") != "1" or platform not in LEGACY_SOCIAL_PLATFORMS:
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
    metadata = extract_page_metadata(html, request.url) if isinstance(html, str) else PageMetadata(None, None)
    if not metadata.image_url:
        metadata = PageMetadata(
            image_url=safe_image_url(request.shared_image_url, request.url),
            source_name=metadata.source_name,
        )
    structured = None
    if isinstance(html, str):
        try:
            structured = extract_recipe(html, request.url)
        except NoRecipeFound:
            pass
    if structured and all(structured.get(field) for field in ("title", "ingredients", "instructions")):
        logger.info("import source=jsonld")
        return enrich_recipe(structured, metadata)

    client = None
    if os.getenv("OPENAI_API_KEY"):
        from openai import OpenAI

        client = OpenAI(timeout=20.0, max_retries=0)
    if request.shared_text:
        if os.getenv("IMPORT_DEBUG_LOG_TEXT") == "1":
            logger.warning("import shared_text=%r", request.shared_text)
        try:
            result = import_recipe_text(request.shared_text, request.url, client)
            logger.info("import source=shared_text")
            return enrich_recipe(result, metadata)
        except WebTextImportError as error:
            logger.info("shared_text_import error=%s", error.code)
            if isinstance(html, FetchError) or error.code in {"unsafe_source", "screening_unavailable", "quota_exhausted"}:
                raise RecipeAPIError(error.code, error.message, error.status_code) from error
    if isinstance(html, FetchError):
        raise RecipeAPIError(html.code, html.message, html.status_code) from html
    assert html is not None
    try:
        result = import_web_text(html, request.url, client)
        logger.info("import source=html_text")
        return enrich_recipe(result, metadata)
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
    if request.source_url and (source := _caption_source(request.source_url)):
        # Only the explicitly supplied text participates; ignore cover hints.
        try:
            return import_pasted_caption(request.text, source)
        except CaptionImportError as error:
            raise RecipeAPIError(error.code, error.message, 422) from error
    if os.getenv("IMPORT_DEBUG_LOG_TEXT") == "1":
        logger.warning("text_import source_url_present=%s shared_text=%r", bool(request.source_url), request.text)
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
        return result
    except WebTextImportError as error:
        logger.info("text_import error=%s", error.code)
        raise RecipeAPIError(error.code, error.message, error.status_code) from error


@router.post("/import/reel")
async def import_reel_media(request: Request, authenticated: Authenticated) -> dict[str, Any]:
    _, user_id = authenticated
    if not reel_limiter.allow(user_id):
        raise RecipeAPIError("upstream_error", "reel import rate limit exceeded; try again later", 429)
    declared = request.headers.get("content-length")
    if declared is None or not declared.isdigit() or int(declared) > MAX_BODY_BYTES:
        raise RecipeAPIError("too_large", "That reel's media is too large to import.", 413)
    body = bytearray()
    async for chunk in request.stream():
        body.extend(chunk)
        if len(body) > MAX_BODY_BYTES:
            raise RecipeAPIError("too_large", "That reel's media is too large to import.", 413)
    try:
        payload = ReelRequest.model_validate_json(bytes(body))
    except ValueError as error:
        raise RecipeAPIError("invalid", "invalid request", 422) from error
    try:
        return import_reel(payload, _reel_model_client)
    except ReelImportError as error:
        logger.info("reel_import error=%s", error.code)
        raise RecipeAPIError(error.code, error.message, error.status_code) from error


def _reel_model_client() -> Any | None:
    if not os.getenv("OPENAI_API_KEY"):
        return None
    try:
        from openai import OpenAI

        return OpenAI(timeout=60.0, max_retries=0)
    except Exception:
        return None
