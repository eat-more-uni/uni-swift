"""Rules an instruction's annotations must follow before a save writes them.
The database checks each row on its own; these checks need the instruction
text and the rest of the request."""

from dataclasses import dataclass
from uuid import UUID

from .validation import AnnotationInput, InstructionInput, RecipeInput, TimerAnnotationInput


@dataclass(frozen=True)
class InvalidAnnotation:
    id: UUID
    reason: str


def find_invalid_annotation(recipe: RecipeInput) -> InvalidAnnotation | None:
    """The first annotation in the request that can't be saved, and why."""
    ingredient_ids = {ingredient.id for ingredient in recipe.ingredients}
    seen: set[UUID] = set()
    for instruction in recipe.instructions:
        for annotation in instruction.annotations:
            if annotation.id in seen:
                return InvalidAnnotation(annotation.id, "duplicate_id")
            seen.add(annotation.id)
        problem = _invalid_in(instruction, ingredient_ids)
        if problem:
            return problem
    return None


def _invalid_in(instruction: InstructionInput, ingredient_ids: set[UUID]) -> InvalidAnnotation | None:
    text = instruction.text.encode("utf-16-le")
    end_of_previous = 0
    for annotation in sorted(instruction.annotations, key=lambda each: each.start_utf16):
        reason = _range_problem(text, annotation) or _payload_problem(annotation, ingredient_ids)
        if reason is None and annotation.start_utf16 < end_of_previous:
            reason = "overlap"
        if reason:
            return InvalidAnnotation(annotation.id, reason)
        end_of_previous = annotation.start_utf16 + annotation.length_utf16
    return None


def _range_problem(text: bytes, annotation: AnnotationInput) -> str | None:
    start = annotation.start_utf16 * 2
    end = start + annotation.length_utf16 * 2
    if end > len(text):
        return "out_of_bounds"
    try:
        # Strict decoding fails when either end falls inside a surrogate pair.
        surface = text[start:end].decode("utf-16-le", errors="strict")
    except UnicodeDecodeError:
        return "splits_character"
    if surface != annotation.surface_text:
        return "surface_mismatch"
    return None


def _payload_problem(annotation: AnnotationInput, ingredient_ids: set[UUID]) -> str | None:
    if isinstance(annotation, TimerAnnotationInput):
        if annotation.maximum_seconds < annotation.minimum_seconds:
            return "reversed_range"
        return None
    if annotation.ingredient_id not in ingredient_ids:
        return "unknown_ingredient"
    return None
