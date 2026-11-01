import json
import re
from html.parser import HTMLParser
from typing import Any

from .ingredient_parser import parse_ingredient
from .page_metadata import safe_image_url


class NoRecipeFound(Exception):
    pass


class _StructuredDataParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.documents: list[str] = []
        self._parts: list[str] | None = None

    def handle_starttag(
        self,
        tag: str,
        attrs: list[tuple[str, str | None]],
    ) -> None:
        attributes = {name.lower(): value for name, value in attrs}
        media_type = (attributes.get("type") or "").split(";", 1)[0].lower()
        if tag.lower() == "script" and media_type == "application/ld+json":
            self._parts = []

    def handle_data(self, data: str) -> None:
        if self._parts is not None:
            self._parts.append(data)

    def handle_endtag(self, tag: str) -> None:
        if tag.lower() == "script" and self._parts is not None:
            self.documents.append("".join(self._parts))
            self._parts = None


class _TextParser(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.parts: list[str] = []

    def handle_data(self, data: str) -> None:
        self.parts.append(data)


def _text(value: Any) -> str | None:
    if not isinstance(value, str):
        return None
    parser = _TextParser()
    parser.feed(value)
    normalized = " ".join("".join(parser.parts).split())
    return normalized or None


def _has_type(node: dict[str, Any], expected: str) -> bool:
    node_type = node.get("@type")
    types = node_type if isinstance(node_type, list) else [node_type]
    return expected in types


def _recipe_nodes(document: Any):
    candidates = document if isinstance(document, list) else [document]
    for candidate in candidates:
        if not isinstance(candidate, dict):
            continue
        yield candidate
        graph = candidate.get("@graph")
        if isinstance(graph, list):
            yield from (node for node in graph if isinstance(node, dict))


def _string_list(value: Any) -> list[str]:
    values = value if isinstance(value, list) else [value]
    return [text for item in values if (text := _text(item)) is not None]


def _instructions(value: Any) -> list[str]:
    values = value if isinstance(value, list) else [value]
    result: list[str] = []
    for item in values:
        if isinstance(item, str):
            if text := _text(item):
                result.append(text)
        elif isinstance(item, dict):
            if _has_type(item, "HowToSection"):
                result.extend(_instructions(item.get("itemListElement", [])))
            elif text := _text(item.get("text")):
                result.append(text)
    return result


def _named_entity(value: Any) -> str | None:
    if isinstance(value, dict):
        return _text(value.get("name"))
    if isinstance(value, list):
        for item in value:
            if name := _named_entity(item):
                return name
    return _text(value)


def _image_url(value: Any) -> str | None:
    if isinstance(value, str):
        return _text(value)
    if isinstance(value, dict):
        return _text(value.get("url") or value.get("contentUrl"))
    if isinstance(value, list):
        for item in value:
            if url := _image_url(item):
                return url
    return None


def _duration(value: Any) -> str | None:
    if not isinstance(value, str):
        return None
    match = re.fullmatch(r"P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?", value)
    if not match:
        return None
    days, hours, minutes, seconds = (int(part or 0) for part in match.groups())
    if not any((days, hours, minutes, seconds)) or days > 30 or hours > 23 or minutes > 59 or seconds > 59:
        return None
    return " ".join(
        f"{amount} {unit}" for amount, unit in (
            (days, "day" if days == 1 else "days"),
            (hours, "hr"),
            (minutes, "min"),
            (seconds, "sec"),
        ) if amount
    )


def _yield_text(value: Any) -> str | None:
    values = value if isinstance(value, list) else [value]
    parts = [str(item) for item in values if isinstance(item, (str, int)) and not isinstance(item, bool)]
    return ", ".join(part[:80] for part in parts[:3]) or None


def _tags(recipe: dict[str, Any]) -> list[str]:
    tags: list[str] = []
    seen: set[str] = set()
    for name in ("recipeCategory", "recipeCuisine", "keywords"):
        values = recipe.get(name)
        for value in values if isinstance(values, list) else [values]:
            if not isinstance(value, str):
                continue
            for part in value.split(","):
                tag = _text(part)
                if tag and 1 <= len(tag) <= 40 and tag.casefold() not in seen:
                    tags.append(tag)
                    seen.add(tag.casefold())
                    if len(tags) == 10:
                        return tags
    return tags


def _notes(recipe: dict[str, Any]) -> str | None:
    parts: list[str] = []
    for name in ("description", "notes"):
        if value := _text(recipe.get(name)):
            parts.append(value[:1_200])
    if value := _yield_text(recipe.get("recipeYield")):
        parts.append(f"Yield: {value}")
    for name, label in (("prepTime", "Prep time"), ("cookTime", "Cook time"), ("totalTime", "Total time")):
        if value := _duration(recipe.get(name)):
            parts.append(f"{label}: {value}")
    return "\n".join(parts)[:2_000] or None


def extract_recipe(html: str, source_url: str) -> dict[str, Any]:
    parser = _StructuredDataParser()
    parser.feed(html)

    recipe: dict[str, Any] | None = None
    for raw_document in parser.documents:
        try:
            document = json.loads(raw_document)
        except (json.JSONDecodeError, TypeError):
            continue
        recipe = next(
            (node for node in _recipe_nodes(document) if _has_type(node, "Recipe")),
            None,
        )
        if recipe is not None:
            break
    if recipe is None:
        raise NoRecipeFound

    title = _text(recipe.get("name"))
    source_name = _named_entity(recipe.get("publisher")) or _named_entity(
        recipe.get("author")
    )
    ingredients = [
        parse_ingredient(value)
        for value in _string_list(recipe.get("recipeIngredient", []))
    ]
    instructions = _instructions(recipe.get("recipeInstructions", []))
    image_url = safe_image_url(_image_url(recipe.get("image")), source_url)

    result: dict[str, Any] = {"source_url": source_url}
    warnings: list[str] = []
    fields = [
        ("source_name", source_name),
        ("title", title),
        ("ingredients", ingredients),
        ("instructions", instructions),
        ("image_url", image_url),
        ("notes", _notes(recipe)),
        ("tags", _tags(recipe)),
    ]
    warning_names = {
        "source_name": "missing_source_name",
        "title": "missing_title",
        "ingredients": "missing_ingredients",
        "instructions": "missing_instructions",
        "image_url": "missing_image",
    }
    for field, value in fields:
        if value:
            result[field] = value
        elif field in warning_names:
            warnings.append(warning_names[field])
    if not recipe.get("recipeYield"):
        warnings.append("missing_yield")
    result["warnings"] = warnings
    return result
