from typing import Any, Literal

from pydantic import BaseModel, Field


NONRETRYABLE_API_LIMITS = {
    "credit_balance_exhausted",
    "organization_spend_limit_exceeded",
    "project_spend_limit_exceeded",
    "organization_usage_limit_exceeded",
}


class CaptionRecipeExtraction(BaseModel):
    recipe_count: Literal["none", "one", "multiple", "unclear"]
    title: str | None
    ingredients: list[str]
    instructions: list[str]
    notes: list[str] = Field(default_factory=list)


def verified_snippets(snippets: list[str], source: str) -> list[str]:
    normalized_source = " ".join(source.split()).casefold()
    found: list[tuple[int, str]] = []
    for snippet in snippets[:100]:
        if not isinstance(snippet, str):
            continue
        value = " ".join(snippet.split())
        if not value or len(value) > 2_000:
            continue
        position = normalized_source.find(value.casefold())
        if position >= 0:
            found.append((position, value))
    return [value for _, value in sorted(found, key=lambda item: item[0])]


def api_error_code(error: Exception) -> str | None:
    code = getattr(error, "code", None)
    if isinstance(code, str):
        return code
    body = getattr(error, "body", None)
    if isinstance(body, dict):
        details = body.get("error", body)
        if isinstance(details, dict) and isinstance(details.get("code"), str):
            return details["code"]
    return None
