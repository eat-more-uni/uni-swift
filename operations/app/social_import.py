import json
import logging
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from collections.abc import Callable
from typing import Any
from urllib.parse import parse_qs, urlsplit, urlunsplit

from .creator_link import follow_creator_link
from .ingredient_parser import parse_ingredient
from .import_ai import ImportAIError, OpenAIImportGateway
from .social_post import CaptionImportError, CaptionSource, caption_platform, caption_source
from .text_evidence import (
    CaptionRecipeExtraction,
    verified_snippets,
)


logger = logging.getLogger(__name__)
MAX_CAPTION_CHARS = 12_000
MAX_METADATA_BYTES = 512 * 1024
METADATA_TIMEOUT_SECONDS = 15
SOCIAL_HOSTS = {
    "instagram.com": "instagram",
    "www.instagram.com": "instagram",
    "tiktok.com": "tiktok",
    "www.tiktok.com": "tiktok",
    "m.tiktok.com": "tiktok",
    "youtube.com": "youtube",
    "www.youtube.com": "youtube",
    "m.youtube.com": "youtube",
    "youtu.be": "youtube",
}


class SocialImportError(Exception):
    def __init__(self, code: str, message: str, status_code: int = 422) -> None:
        self.code = code
        self.message = message
        self.status_code = status_code
        super().__init__(message)


def social_platform(url: str) -> str | None:
    try:
        parsed = urlsplit(url)
        host = parsed.hostname
        port = parsed.port
    except ValueError:
        return None
    platform = SOCIAL_HOSTS.get(host or "")
    if platform is None:
        return None
    if (
        parsed.scheme != "https"
        or parsed.username is not None
        or parsed.password is not None
        or port is not None
        or parsed.fragment
        or len(url) > 2048
    ):
        raise SocialImportError("invalid_url", "Enter a valid public post URL.")

    path = parsed.path
    if platform == "instagram":
        valid = re.fullmatch(r"/(?:p|reel|tv|share/(?:p|reel))/[A-Za-z0-9_-]{5,}/?", path)
    elif platform == "tiktok":
        valid = re.fullmatch(r"/@[A-Za-z0-9._-]+/(?:video|photo)/[0-9]{10,}/?", path)
    elif host == "youtu.be":
        valid = re.fullmatch(r"/[A-Za-z0-9_-]{11}/?", path)
    elif path == "/watch":
        values = parse_qs(parsed.query).get("v", [])
        valid = len(values) == 1 and re.fullmatch(r"[A-Za-z0-9_-]{11}", values[0])
    else:
        valid = re.fullmatch(r"/(?:shorts|live)/[A-Za-z0-9_-]{11}/?", path)
    if not valid:
        raise SocialImportError("invalid_url", "Enter a direct public post URL.")
    return platform


def acquire_metadata(url: str) -> dict[str, Any]:
    started = time.monotonic()
    environment = {
        "PATH": os.environ.get("PATH", ""),
        "PYTHONPATH": str(Path(__file__).resolve().parents[1]),
        "PYTHONDONTWRITEBYTECODE": "1",
    }
    with tempfile.TemporaryFile() as output:
        try:
            completed = subprocess.run(
                [sys.executable, "-m", "app.social_metadata_worker", url],
                cwd=Path(__file__).resolve().parents[1],
                env=environment,
                stdout=output,
                stderr=subprocess.DEVNULL,
                timeout=METADATA_TIMEOUT_SECONDS,
                check=False,
            )
        except subprocess.TimeoutExpired as error:
            raise SocialImportError("timeout", "The post took too long to respond.", 504) from error
        except OSError as error:
            raise SocialImportError("post_unavailable", "The caption reader could not start. Use Import text to paste the recipe.") from error
        finally:
            logger.info("social_import stage=metadata duration_ms=%d", (time.monotonic() - started) * 1000)
        if completed.returncode != 0:
            raise SocialImportError(
                "post_unavailable", "We couldn't access this public post. Use Import text to paste the recipe."
            )
        if output.tell() > MAX_METADATA_BYTES:
            raise SocialImportError("too_large", "That post's metadata is too large.", 413)
        output.seek(0)
        try:
            metadata = json.load(output)
        except (UnicodeDecodeError, json.JSONDecodeError) as error:
            raise SocialImportError("post_unavailable", "We couldn't read this post. Use Import text to paste the recipe.") from error
    if not isinstance(metadata, dict):
        raise SocialImportError("post_unavailable", "We couldn't read this post. Use Import text to paste the recipe.")
    return metadata


def _usable_thumbnail(value: Any) -> str | None:
    if (
        not isinstance(value, str)
        or len(value) > 2048
        or any(ord(character) < 32 or ord(character) == 127 for character in value)
    ):
        return None
    try:
        parsed = urlsplit(value)
        port = parsed.port
    except ValueError:
        return None
    if (
        parsed.scheme != "https"
        or not parsed.hostname
        or parsed.username is not None
        or parsed.password is not None
        or port not in (None, 443)
        or parsed.fragment
    ):
        return None
    return value


def import_post_caption(source: CaptionSource, make_client: Callable[[], Any | None]) -> dict[str, Any]:
    metadata = acquire_metadata(source.url)
    caption = metadata.get("description")
    if not isinstance(caption, str) or not caption.strip() or len(caption) > MAX_CAPTION_CHARS:
        raise CaptionImportError(
            "no_recipe_found", "No recipe was found in this post. Use Import text to paste the recipe."
        )
    if source.is_share_link:
        resolved_url = metadata.get("source_url")
        resolved = caption_source(resolved_url) if isinstance(resolved_url, str) else None
        if (
            resolved is None or resolved.is_share_link
            or caption_platform(urlsplit(resolved.url).hostname or "")
            != caption_platform(urlsplit(source.url).hostname or "")
        ):
            raise CaptionImportError("unsupported_social_link", "Use a direct public post link.")
        source = resolved
    client = make_client()
    if client is None:
        raise SocialImportError("screening_unavailable", "Recipe safety check is unavailable. Try again later.", 503)
    try:
        recipe = _extract_caption(source.url, caption, source.name, None, client)
    except SocialImportError as error:
        if error.code != "no_recipe_found":
            raise
        followed = follow_creator_link(caption, None, source.url, source.name, client)
        if followed is None:
            raise
        return followed
    recipe = follow_creator_link(caption, recipe, source.url, source.name, client) or recipe
    recipe.setdefault("ingredients", [])
    recipe.setdefault("instructions", [])
    return recipe


def import_social_caption(url: str, openai_client: Any) -> dict[str, Any]:
    platform = social_platform(url)
    if platform is None:
        raise SocialImportError("invalid_url", "Enter a direct public post URL.")
    parsed = urlsplit(url)
    query = f"v={parse_qs(parsed.query)['v'][0]}" if parsed.path == "/watch" else ""
    acquisition_url = urlunsplit((parsed.scheme, parsed.netloc, parsed.path, query, ""))
    metadata = acquire_metadata(acquisition_url)
    caption = metadata.get("description")
    if not isinstance(caption, str) or not caption.strip():
        raise SocialImportError("no_recipe_found", "No usable recipe caption was found. Use Import text to paste the recipe.")
    if len(caption) > MAX_CAPTION_CHARS:
        raise SocialImportError("too_large", "That caption is too long to import.", 413)

    source_name = metadata.get("uploader") or metadata.get("channel")
    source_name = source_name[:200] if isinstance(source_name, str) else None
    return _extract_caption(url, caption, source_name, _usable_thumbnail(metadata.get("thumbnail")), openai_client)


def _extract_caption(
    url: str, caption: str, source_name: str | None, image_url: str | None, openai_client: Any,
) -> dict[str, Any]:
    try:
        outcome = OpenAIImportGateway(openai_client).extract_recipe(
            caption,
            (
                "Extract only one recipe explicitly present in the caption. Return verbatim "
                "contiguous ingredient and instruction snippets, preserving their wording. "
                "Return explicit recipe notes or tips as verbatim snippets. "
                "Do not infer ingredients, quantities, steps, or a title. If there are "
                "several distinct recipes, set recipe_count to multiple."
            ),
            model=os.environ.get("SOCIAL_EXTRACTION_MODEL", "gpt-6-luna"),
        )
    except ImportAIError as error:
        raise SocialImportError(error.code, error.message, error.status_code) from error
    response = outcome.response
    extraction = getattr(response, "output_parsed", None)
    if getattr(response, "status", None) != "completed" or extraction is None:
        raise SocialImportError("extraction_failed", "We couldn't read that caption. Use Import text to paste the recipe.")
    if extraction.recipe_count == "multiple":
        raise SocialImportError("multiple_recipes", "This post has several recipes. Use Import text to paste one of them.")
    if extraction.recipe_count == "none":
        raise SocialImportError("no_recipe_found", "No recipe was found in the caption. Use Import text to paste the recipe.")

    ingredients = verified_snippets(extraction.ingredients, caption)
    instructions = verified_snippets(extraction.instructions, caption)
    title_snippets = verified_snippets([extraction.title], caption) if extraction.title else []
    title = title_snippets[0] if title_snippets else None
    notes = verified_snippets(extraction.notes, caption)
    if not ingredients and not instructions:
        raise SocialImportError("no_recipe_found", "No recipe was found in the caption. Use Import text to paste the recipe.")

    result: dict[str, Any] = {"source_url": url}
    warnings: list[str] = []
    fields: list[tuple[str, Any]] = [
        ("source_name", source_name),
        ("title", title),
        ("ingredients", [parse_ingredient(value) for value in ingredients]),
        ("instructions", instructions),
        ("notes", "\n\n".join(notes)[:2_000] if notes else None),
    ]
    for name, value in fields:
        if value:
            result[name] = value
        else:
            if name != "notes":
                warnings.append(f"missing_{name}")
    if image_url:
        result["image_url"] = image_url
    else:
        warnings.append("missing_image")
    warnings.append("missing_yield")
    result["warnings"] = warnings
    logger.info("social_import result=partial_or_complete")
    return result
