import logging
import os
from datetime import datetime
from typing import Annotated, Any, Literal
from uuid import UUID

from fastapi import APIRouter, Depends
from postgrest.exceptions import APIError
from pydantic import BaseModel, Field, ValidationError
from supabase import Client

from .deps import current_user
from .fetch import RateLimiter
from .recipes import RecipeAPIError
from .social_post import CaptionImportError, caption_source

router = APIRouter(prefix="/v1/import/jobs")
logger = logging.getLogger(__name__)
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]
submit_limiter = RateLimiter(limit=20, window_seconds=600)

JobState = Literal["queued", "running", "ready", "saved", "failed", "cancelled", "expired"]


class ImportJobResult(BaseModel):
    recipe: dict[str, Any]
    sources: list[dict[str, Any]] = Field(default_factory=list)
    warnings: list[str] = Field(default_factory=list)
    coverage: dict[str, Any] = Field(default_factory=dict)


class ImportJob(BaseModel):
    id: UUID
    state: JobState
    source_kind: Literal["share", "url", "text", "media"]
    created_at: datetime
    updated_at: datetime
    ready_at: datetime | None = None
    expires_at: datetime | None = None
    saved_at: datetime | None = None
    saved_recipe_id: UUID | None = None
    error_code: str | None = None
    result: ImportJobResult | None = None


class SubmitRequest(BaseModel):
    idempotency_key: str = Field(min_length=1, max_length=128)
    source_kind: Literal["share", "url"]
    url: str = Field(min_length=1, max_length=2048)


class SaveRequest(BaseModel):
    recipe_id: UUID


def unavailable() -> RecipeAPIError:
    return RecipeAPIError("upstream_error", "Imports are unavailable right now. Try again shortly.", 503)


def rpc_job(client: Client, name: str, params: dict[str, Any]) -> ImportJob:
    try:
        data = client.rpc(name, params).execute().data
    except APIError as error:
        raise mapped_error(error) from None
    except Exception:
        raise unavailable() from None
    if isinstance(data, list) and len(data) == 1:
        data = data[0]
    if not data:
        raise RecipeAPIError("job_not_found", "That import was not found.", 404)
    try:
        return ImportJob.model_validate(data)
    except ValidationError:
        raise unavailable() from None


def mapped_error(error: APIError) -> RecipeAPIError:
    code = str(getattr(error, "code", ""))
    if code == "22023":
        return RecipeAPIError("idempotency_conflict", "That request key was already used for a different import.", 409)
    if code == "23514":
        return RecipeAPIError("invalid_state", "That import can't be changed in its current state.", 409)
    if code == "42501":
        return RecipeAPIError("job_not_found", "That import was not found.", 404)
    return unavailable()


@router.post("", status_code=202)
def submit_job(request: SubmitRequest, authenticated: Authenticated) -> ImportJob:
    client, user_id = authenticated
    if os.getenv("SOCIAL_EGRESS_VERIFIED") != "1":
        raise RecipeAPIError(
            "social_unavailable",
            "Import from this social site is not available yet. Use Import text to paste the recipe.",
            422,
        )
    try:
        source = caption_source(request.url)
    except CaptionImportError as error:
        raise RecipeAPIError(error.code, error.message, 422) from error
    if source is None or source.is_share_link and request.source_kind != "share":
        raise RecipeAPIError("invalid_url", "Enter a direct public post URL.", 422)
    if not submit_limiter.allow(user_id):
        raise RecipeAPIError("upstream_error", "import rate limit exceeded; try again in a minute", 429)
    job = rpc_job(client, "import_job_submit_url", {
        "p_idempotency_key": request.idempotency_key,
        "p_source_kind": request.source_kind,
        "p_source_url": request.url,
    })
    logger.info("import_job id=%s event=accepted state=%s", job.id, job.state)
    wake_worker()
    return job


@router.get("")
def list_jobs(authenticated: Authenticated, limit: int = 50) -> list[ImportJob]:
    client, _ = authenticated
    try:
        rows = client.rpc("import_jobs_list", {"p_limit": limit}).execute().data
    except APIError as error:
        raise mapped_error(error) from None
    except Exception:
        raise unavailable() from None
    try:
        return [ImportJob.model_validate(row) for row in rows or []]
    except ValidationError:
        raise unavailable() from None


@router.get("/{job_id}")
def get_job(job_id: UUID, authenticated: Authenticated) -> ImportJob:
    client, _ = authenticated
    return rpc_job(client, "import_job_get", {"p_id": str(job_id)})


@router.post("/{job_id}/cancel")
def cancel_job(job_id: UUID, authenticated: Authenticated) -> ImportJob:
    client, _ = authenticated
    return rpc_job(client, "import_job_cancel", {"p_id": str(job_id)})


@router.post("/{job_id}/save")
def save_job(job_id: UUID, request: SaveRequest, authenticated: Authenticated) -> ImportJob:
    client, _ = authenticated
    return rpc_job(client, "import_job_save", {"p_id": str(job_id), "p_recipe_id": str(request.recipe_id)})


_wake_callbacks: list[Any] = []


def register_wake(callback: Any) -> None:
    _wake_callbacks.append(callback)


def wake_worker() -> None:
    for callback in _wake_callbacks:
        callback()
