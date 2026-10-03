"""POST /v1/annotations/parse: Auto annotate for a recipe draft. Works on
what the app sends, saved or not, and writes nothing."""

from typing import Annotated, Any
from uuid import UUID

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from supabase import Client

from .annotation_parser import IngredientMatch, parse_instruction
from .deps import current_user

router = APIRouter(prefix="/v1")
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]


class DraftIngredient(BaseModel):
    id: UUID
    text: str


class DraftRange(BaseModel):
    """An annotation the instruction already has; only its range matters."""

    start_utf16: int = Field(ge=0)
    length_utf16: int = Field(gt=0)


class DraftInstruction(BaseModel):
    id: UUID
    text: str
    annotations: list[DraftRange] = Field(default_factory=list)


class ParseRequest(BaseModel):
    ingredients: list[DraftIngredient] = Field(default_factory=list)
    instructions: list[DraftInstruction] = Field(default_factory=list)


@router.post("/annotations/parse")
def parse_annotations(request: ParseRequest, _authenticated: Authenticated) -> dict[str, list[dict[str, Any]]]:
    """New ingredient and timer annotations for every instruction, without
    IDs or origin: the app assigns both when it applies them."""
    ingredients = [(str(ingredient.id), ingredient.text) for ingredient in request.ingredients]
    found = []
    for instruction in request.instructions:
        existing = [(annotation.start_utf16, annotation.length_utf16) for annotation in instruction.annotations]
        for match in parse_instruction(instruction.text, ingredients, existing):
            kind = "ingredient" if isinstance(match, IngredientMatch) else "timer"
            found.append({"instruction_id": str(instruction.id), "kind": kind, **vars(match)})
    return {"annotations": found}
