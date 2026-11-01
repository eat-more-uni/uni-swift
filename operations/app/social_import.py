import json
import logging
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, Literal
from urllib.parse import parse_qs, urlsplit, urlunsplit

from pydantic import BaseModel

from .ingredient_parser import parse_ingredient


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
NONRETRYABLE_API_LIMITS = {
    "credit_balance_exhausted",
    "organization_spend_limit_exceeded",
    "project_spend_limit_exceeded",
    "organization_usage_limit_exceeded",
}


class SocialImportError(Exception):
    def __init__(self, code: str, message: str, status_code: int = 422) -> None:
        self.code = code
        self.message = message
        self.status_code = status_code
        super().__init__(message)


class CaptionRecipeExtraction(BaseModel):
    recipe_count: Literal["none", "one", "multiple", "unclear"]
    title: str | None
    ingredients: list[str]
    instructions: list[str]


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
        finally:
            logger.info("social_import stage=metadata duration_ms=%d", (time.monotonic() - started) * 1000)
        if completed.returncode != 0:
            raise SocialImportError(
                "post_unavailable", "We couldn't access this public post. Try a different post or create manually."
            )
        if output.tell() > MAX_METADATA_BYTES:
            raise SocialImportError("too_large", "That post's metadata is too large.", 413)
        output.seek(0)
        try:
            metadata = json.load(output)
        except (UnicodeDecodeError, json.JSONDecodeError) as error:
            raise SocialImportError("post_unavailable", "We couldn't read this post.") from error
    if not isinstance(metadata, dict):
        raise SocialImportError("post_unavailable", "We couldn't read this post.")
    return metadata


def _verified_snippets(snippets: list[str], caption: str) -> list[str]:
    normalized_caption = " ".join(caption.split()).casefold()
    found: list[tuple[int, str]] = []
    for snippet in snippets[:100]:
        if not isinstance(snippet, str):
            continue
        value = " ".join(snippet.split())
        if not value or len(value) > 2_000:
            continue
        position = normalized_caption.find(value.casefold())
        if position >= 0:
            found.append((position, value))
    return [value for _, value in sorted(found, key=lambda item: item[0])]


def _api_error_code(error: Exception) -> str | None:
    code = getattr(error, "code", None)
    if isinstance(code, str):
        return code
    body = getattr(error, "body", None)
    if isinstance(body, dict):
        details = body.get("error", body)
        if isinstance(details, dict) and isinstance(details.get("code"), str):
            return details["code"]
    return None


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
        raise SocialImportError("no_recipe_found", "No usable recipe caption was found. Create it manually.")
    if len(caption) > MAX_CAPTION_CHARS:
        raise SocialImportError("too_large", "That caption is too long to import.", 413)

    started = time.monotonic()
    try:
        response = openai_client.responses.parse(
            model=os.environ.get("SOCIAL_EXTRACTION_MODEL", "gpt-6-luna"),
            input=[
                {"role": "system", "content": (
                    "Extract only one recipe explicitly present in the caption. Return verbatim "
                    "contiguous ingredient and instruction snippets, preserving their wording. "
                    "Do not infer ingredients, quantities, steps, or a title. If there are "
                    "several distinct recipes, set recipe_count to multiple."
                )},
                {"role": "user", "content": caption},
            ],
            text_format=CaptionRecipeExtraction,
            max_output_tokens=1200,
            store=False,
        )
    except Exception as error:
        code = _api_error_code(error)
        if code in NONRETRYABLE_API_LIMITS:
            logger.warning("social_import stage=extraction error=%s", code)
            raise SocialImportError(
                "quota_exhausted", "Recipe import is unavailable right now. Create manually.", 503
            ) from error
        logger.warning("social_import stage=extraction error=upstream_error")
        raise SocialImportError("upstream_error", "Recipe extraction failed. Try again later.", 502) from error
    finally:
        logger.info("social_import stage=extraction duration_ms=%d", (time.monotonic() - started) * 1000)

    usage = getattr(response, "usage", None)
    if usage is not None:
        logger.info(
            "social_import stage=extraction input_tokens=%s output_tokens=%s",
            getattr(usage, "input_tokens", None),
            getattr(usage, "output_tokens", None),
        )
    extraction = getattr(response, "output_parsed", None)
    if getattr(response, "status", None) != "completed" or extraction is None:
        raise SocialImportError("extraction_failed", "We couldn't read that caption. Create it manually.")
    if extraction.recipe_count == "multiple":
        raise SocialImportError("multiple_recipes", "This post has several recipes. Create one manually.")
    if extraction.recipe_count == "none":
        raise SocialImportError("no_recipe_found", "No recipe was found in the caption. Create it manually.")

    ingredients = _verified_snippets(extraction.ingredients, caption)
    instructions = _verified_snippets(extraction.instructions, caption)
    title_snippets = _verified_snippets([extraction.title], caption) if extraction.title else []
    title = title_snippets[0] if title_snippets else None
    if not ingredients and not instructions:
        raise SocialImportError("no_recipe_found", "No recipe was found in the caption. Create it manually.")

    source_name = metadata.get("uploader") or metadata.get("channel")
    source_name = source_name[:200] if isinstance(source_name, str) else None
    image_url = _usable_thumbnail(metadata.get("thumbnail"))
    result: dict[str, Any] = {"source_url": url}
    warnings: list[str] = []
    fields: list[tuple[str, Any]] = [
        ("source_name", source_name),
        ("title", title),
        ("ingredients", [parse_ingredient(value) for value in ingredients]),
        ("instructions", instructions),
    ]
    for name, value in fields:
        if value:
            result[name] = value
        else:
            warnings.append(f"missing_{name}")
    if image_url:
        result["image_url"] = image_url
    else:
        warnings.append("missing_image")
    warnings.append("missing_yield")
    result["warnings"] = warnings
    logger.info("social_import result=partial_or_complete platform=%s", platform)
    return result
