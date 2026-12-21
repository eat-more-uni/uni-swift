from typing import Annotated

from fastapi import Depends, FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from supabase import Client

from .account import router as account_router
from .auto_annotate import router as auto_annotate_router
from .deps import current_user
from .imports import router as import_router
from .meal_publish import router as meal_publish_router
from .recipes import RecipeAPIError, error_response, router

app = FastAPI()
app.include_router(router)
app.include_router(account_router)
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
