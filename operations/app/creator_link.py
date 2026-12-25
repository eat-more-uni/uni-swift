import logging
import re
from collections.abc import Callable
from typing import Any
from urllib.parse import unquote, urlsplit

from .extract import NoRecipeFound, extract_recipe
from .fetch import FetchError, fetch_html
from .page_metadata import enrich_recipe, extract_page_metadata
from .social_post import CaptionImportError, caption_platform
from .web_text_import import WebTextImportError, import_web_text

logger = logging.getLogger(__name__)

MAX_LINKS = 2
LINK_PATTERN = re.compile(r"https?://[^\s<>\"'\[\]()]+", re.IGNORECASE)
TRAILING_PUNCTUATION = ".,;:!?*_"
VIDEO_HOSTS = frozenset({"youtube.com", "youtu.be", "m.youtube.com", "www.youtube.com"})
STOP_WORDS = frozenset({
    "the", "and", "with", "for", "recipe", "easy", "best", "how", "make", "from", "your", "full", "quick",
})
SAME_DISH_SHARE = 0.5
Fetcher = Callable[[str], str]


def caption_links(caption: str) -> list[str]:
    links: list[str] = []
    for match in LINK_PATTERN.finditer(caption):
        link = match.group(0).rstrip(TRAILING_PUNCTUATION)
        try:
            parsed = urlsplit(link)
            host = (parsed.hostname or "").lower()
        except ValueError:
            continue
        if not host or "." not in host or len(link) > 2048:
            continue
        if host in VIDEO_HOSTS or caption_platform(host):
            continue
        if link not in links:
            links.append(link)
        if len(links) == MAX_LINKS:
            break
    return links


def _words(text: str) -> set[str]:
    words = {word.rstrip("s") for word in re.findall(r"[a-z0-9]{3,}", text.lower())}
    return {word for word in words if word and word not in STOP_WORDS}


def _same_dish(page_title: str, caption: str, social_title: str | None, link: str) -> bool:
    wanted = _words(page_title)
    if not wanted:
        return False
    known = _words(caption) | _words(social_title or "") | _words(unquote(urlsplit(link).path))
    return len(wanted & known) / len(wanted) >= SAME_DISH_SHARE


def _is_complete(recipe: dict[str, Any]) -> bool:
    return bool(recipe.get("title") and recipe.get("ingredients") and recipe.get("instructions"))


def _page_recipe(html: str, link: str, client: Any) -> dict[str, Any]:
    metadata = extract_page_metadata(html, link)
    structured = None
    try:
        structured = extract_recipe(html, link)
    except NoRecipeFound:
        pass
    if structured and _is_complete(structured):
        return enrich_recipe(structured, metadata)
    try:
        return enrich_recipe(import_web_text(html, link, client), metadata)
    except WebTextImportError:
        if structured is not None:
            return enrich_recipe(structured, metadata)
        raise


def needs_recipe(recipe: dict[str, Any] | None) -> bool:
    return recipe is None or not (recipe.get("ingredients") and recipe.get("instructions"))


def _merged(social: dict[str, Any] | None, page: dict[str, Any], source_url: str, source_name: str | None) -> dict[str, Any]:
    result = dict(social or {})
    result["source_url"] = source_url
    if source_name and not result.get("source_name"):
        result["source_name"] = source_name
    result["ingredients"] = page["ingredients"]
    result["instructions"] = page["instructions"]
    for field in ("title", "notes", "image_url"):
        if not result.get(field) and page.get(field):
            result[field] = page[field]
    filled = {f"missing_{name}" for name in ("title", "ingredients", "instructions", "image") if result.get(name if name != "image" else "image_url")}
    result["warnings"] = [warning for warning in (social or {}).get("warnings", ["missing_image", "missing_yield"]) if warning not in filled]
    return result


def follow_creator_link(
    caption: str,
    social: dict[str, Any] | None,
    source_url: str,
    source_name: str | None,
    client: Any,
    fetch: Fetcher | None = None,
) -> dict[str, Any] | None:
    if not needs_recipe(social):
        return None
    fetch = fetch or fetch_html
    for link in caption_links(caption):
        try:
            html = fetch(link)
            page = _page_recipe(html, link, client)
        except (FetchError, WebTextImportError, CaptionImportError) as error:
            logger.warning("creator_link result=skipped error=%s", getattr(error, "code", type(error).__name__))
            continue
        if not (page.get("ingredients") and page.get("instructions") and page.get("title")):
            logger.warning("creator_link result=skipped error=incomplete")
            continue
        if not _same_dish(page["title"], caption, (social or {}).get("title"), link):
            logger.warning("creator_link result=skipped error=different_dish")
            continue
        logger.info("creator_link result=used")
        return _merged(social, page, source_url, source_name)
    return None
