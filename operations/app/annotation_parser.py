"""Finds ingredient and timer annotations in instruction text by exact,
deterministic rules: no stemming, synonyms or fuzzy matching. Pure, so the
editor's Auto annotate and tests can call it without FastAPI or Supabase.

Offsets are UTF-16 code units, end exclusive, matching the stored
annotations."""

import re
from dataclasses import dataclass
from decimal import Decimal

_UNIT_SECONDS = {
    **dict.fromkeys(("seconds", "second", "secs", "sec", "s"), 1),
    **dict.fromkeys(("minutes", "minute", "mins", "min", "m"), 60),
    **dict.fromkeys(("hours", "hour", "hrs", "hr", "h"), 3600),
}
_NUMBER = r"\d+(?:\.\d+)?"
_UNIT = "|".join(sorted(_UNIT_SECONDS, key=len, reverse=True))
# A number can't follow a letter, digit, point or minus sign, so "a10",
# "1.10" and "-5" never start a duration.
_DURATION = re.compile(
    rf"(?<![\w.\-–])(?P<minimum>{_NUMBER})(?:(?:\s*[-–]\s*|\s+to\s+)(?P<maximum>{_NUMBER}))?"
    rf"\s*(?P<unit>{_UNIT})(?!\w)",
    re.IGNORECASE,
)
# Two durations with only this between them are one mixed-unit phrase,
# like "1 hour 30 minutes", which this version doesn't read.
_MIXED_UNIT_GAP = re.compile(r"\s*(?:,|and)?\s*", re.IGNORECASE)


@dataclass(frozen=True)
class IngredientMatch:
    start_utf16: int
    length_utf16: int
    surface_text: str
    ingredient_id: str


@dataclass(frozen=True)
class TimerMatch:
    start_utf16: int
    length_utf16: int
    surface_text: str
    minimum_seconds: int
    maximum_seconds: int


Match = IngredientMatch | TimerMatch


def parse_instruction(
    text: str,
    ingredients: list[tuple[str, str]],
    existing: list[tuple[int, int]],
) -> list[Match]:
    """New annotations for `text`, sorted by range. `ingredients` are
    (id, name) pairs; `existing` are (start, length) ranges already
    annotated, which no new annotation may overlap. Ingredients are matched
    longest name first, then timers left to right."""
    offsets = _Utf16Offsets(text)
    taken = [(start, start + length) for start, length in existing]
    found: list[Match] = []

    def claim(start: int, end: int) -> tuple[int, int] | None:
        span = (offsets.at(start), offsets.at(end))
        if any(span[0] < other_end and other_start < span[1] for other_start, other_end in taken):
            return None
        taken.append(span)
        return span

    for ingredient_id, name in _unambiguous(ingredients):
        pattern = re.compile(rf"(?<!\w){re.escape(name)}(?!\w)", re.IGNORECASE)
        for hit in pattern.finditer(text):
            if span := claim(hit.start(), hit.end()):
                found.append(IngredientMatch(span[0], span[1] - span[0], hit.group(), ingredient_id))

    for hit, (minimum, maximum) in _durations(text):
        if span := claim(hit.start(), hit.end()):
            found.append(TimerMatch(span[0], span[1] - span[0], hit.group(), minimum, maximum))

    return sorted(found, key=lambda match: match.start_utf16)


def parse_duration(text: str) -> tuple[int, int] | None:
    """The (minimum, maximum) seconds when `text` is exactly one duration,
    as when the cook selects text and marks it as a timer."""
    hit = _DURATION.fullmatch(text.strip())
    return _seconds(hit) if hit else None


def _unambiguous(ingredients: list[tuple[str, str]]) -> list[tuple[str, str]]:
    """Trimmed names, longest first, dropping names two ingredients share."""
    by_name: dict[str, list[tuple[str, str]]] = {}
    for ingredient_id, name in ingredients:
        trimmed = name.strip()
        if trimmed:
            by_name.setdefault(trimmed.casefold(), []).append((ingredient_id, trimmed))
    unique = [named[0] for named in by_name.values() if len(named) == 1]
    return sorted(unique, key=lambda named: len(named[1]), reverse=True)


def _durations(text: str) -> list[tuple[re.Match[str], tuple[int, int]]]:
    hits = list(_DURATION.finditer(text))
    mixed = set()
    for index, (first, second) in enumerate(zip(hits, hits[1:])):
        if _MIXED_UNIT_GAP.fullmatch(text, first.end(), second.start()):
            mixed.update((index, index + 1))
    return [
        (hit, seconds)
        for index, hit in enumerate(hits)
        if index not in mixed and (seconds := _seconds(hit))
    ]


def _seconds(hit: re.Match[str]) -> tuple[int, int] | None:
    """Exact seconds for a duration, or None for zero, a reversed range, or a
    value that isn't a whole number of seconds."""
    factor = _UNIT_SECONDS[hit["unit"].lower()]
    minimum = Decimal(hit["minimum"]) * factor
    maximum = Decimal(hit["maximum"] or hit["minimum"]) * factor
    if minimum <= 0 or maximum < minimum:
        return None
    if minimum != minimum.to_integral_value() or maximum != maximum.to_integral_value():
        return None
    return int(minimum), int(maximum)


class _Utf16Offsets:
    """Converts Python's code point indexes to UTF-16 offsets."""

    def __init__(self, text: str) -> None:
        self._offsets = [0]
        for character in text:
            self._offsets.append(self._offsets[-1] + (2 if ord(character) > 0xFFFF else 1))

    def at(self, index: int) -> int:
        return self._offsets[index]
