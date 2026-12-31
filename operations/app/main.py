import os
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from typing import Annotated

from fastapi import Depends, FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from supabase import Client

from .account import router as account_router
from .auto_annotate import router as auto_annotate_router
from .deps import current_user
from .import_jobs import register_wake, router as import_jobs_router
from .import_worker import ImportJobWorker
from .imports import _caption_model_client, router as import_router
from .meal_publish import admin_client, router as meal_publish_router
from .recipes import RecipeAPIError, error_response, router


@asynccontextmanager
async def lifespan(_app: FastAPI) -> AsyncIterator[None]:
    if os.environ.get("IMPORT_JOBS_WORKER") != "1":
        yield
        return
    worker = ImportJobWorker(admin_client, _caption_model_client)
    register_wake(worker.wake.set)
    worker.start()
    try:
        yield
    finally:
        worker.stop()


app = FastAPI(lifespan=lifespan)
app.include_router(router)
app.include_router(account_router)
app.include_router(import_jobs_router)
app.include_router(import_router)
app.include_router(auto_annotate_router)
app.include_router(meal_publish_router)


@app.exception_handler(RecipeAPIError)
def handle_recipe_error(_request: Request, error: RecipeAPIError) -> JSONResponse:
    return error_response(error)


@app.exception_handler(RequestValidationError)
def handle_invalid_request(
    _request: Request,
    _error: RequestValidationError,
) -> JSONResponse:
    return error_response(RecipeAPIError("invalid", "invalid request", 422))


@app.get("/v1/health")
def health(
    authenticated: Annotated[tuple[Client, str], Depends(current_user)],
) -> dict[str, str]:
    _, user_id = authenticated
    return {"user_id": user_id}
