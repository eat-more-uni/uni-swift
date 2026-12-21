import binascii
import io
import os
from base64 import b64decode
from uuid import NAMESPACE_URL, UUID, uuid5

from fastapi import APIRouter, Depends, Request
from httpx import HTTPError
from PIL import Image, ImageOps
from postgrest.exceptions import APIError
from pydantic import BaseModel, ConfigDict, Field, ValidationError, model_validator
from starlette.concurrency import run_in_threadpool
from storage3.exceptions import StorageException
from supabase import Client, create_client

from .account import SUPABASE_SECRET_KEY
from .deps import SUPABASE_URL
from .recipes import Authenticated, RecipeAPIError

router = APIRouter(prefix="/v1/social")
IMAGE_LIMIT = 2 * 1024 * 1024
BODY_LIMIT = 3 * 1024 * 1024
PIXEL_LIMIT = 20_000_000
MEAL_NAMESPACE = uuid5(NAMESPACE_URL, "https://eatmoreuni.com/social/meal-submission")
UPSTREAM_ERRORS = (APIError, HTTPError, StorageException)


class PublicRecipe(BaseModel):
    model_config = ConfigDict(extra="forbid")
    title: str = Field(min_length=1, max_length=200)
    ingredients: list[str] = Field(min_length=1, max_length=100)
    instructions: list[str] = Field(min_length=1, max_length=100)


class Submission(BaseModel):
    model_config = ConfigDict(extra="forbid")
    submission_id: UUID
    kitchen_recipe_id: UUID | None = None
    shared_recipe_id: UUID | None = None
    confirmed_recipe: PublicRecipe | None = None
    caption: str | None = Field(default=None, max_length=500)
    photo: str = Field(max_length=4 * ((IMAGE_LIMIT + 2) // 3))

    @model_validator(mode="after")
    def require_one_confirmed_recipe(self):
        if (self.kitchen_recipe_id is None) == (self.shared_recipe_id is None):
            raise ValueError("one recipe is required")
        if (self.confirmed_recipe is None) != (self.kitchen_recipe_id is None):
            raise ValueError("confirm the Kitchen preview")
        return self


def unavailable() -> RecipeAPIError:
    return RecipeAPIError("meal_retry", "Couldn’t confirm the post. Try again with the same photo and recipe.", 503)


def eligible_actor(authenticated: Authenticated) -> str:
    client, user_id = authenticated
    if os.environ.get("UNI_SOCIAL_MEAL_PUBLISH") != "YES":
        raise RecipeAPIError("meal_disabled", "Meal posting is unavailable.", 404)
    try:
        access = client.rpc("social_access").execute().data
    except UPSTREAM_ERRORS:
        raise unavailable() from None
    if not isinstance(access, dict) or access.get("status") != "eligible":
        raise social_access_denied()
    return user_id


def social_access_denied() -> RecipeAPIError:
    return RecipeAPIError("meal_access", "Social access is unavailable.", 403)


def admin_client() -> Client:
    return create_client(SUPABASE_URL, SUPABASE_SECRET_KEY)


@router.get("/kitchen-recipes/{recipe_id}/meal-preview")
def recipe_preview(recipe_id: UUID, actor_id: str = Depends(eligible_actor)) -> PublicRecipe:
    try:
        fields = admin_client().rpc("social_meal_recipe_preview", {
            "actor_id": actor_id, "kitchen_recipe_id": str(recipe_id),
        }).execute().data
    except UPSTREAM_ERRORS:
        raise unavailable() from None
    # PostgREST's SDK may normalize a JSON null scalar to an empty list.
    if fields is None or fields == []:
        raise RecipeAPIError("meal_recipe_missing", "That Kitchen recipe is no longer available.", 404)
    try:
        return PublicRecipe.model_validate(fields)
    except ValidationError:
        raise RecipeAPIError("meal_recipe_incomplete", "Choose a recipe with a title, ingredients and instructions.", 422) from None


def prepare_photo(encoded: str) -> tuple[bytes, float]:
    try:
        raw = b64decode(encoded, validate=True)
        if len(raw) > IMAGE_LIMIT:
            raise ValueError("image too large")
        with Image.open(io.BytesIO(raw), formats=["JPEG"]) as source:
            if source.width * source.height > PIXEL_LIMIT:
                raise ValueError("too many pixels")
            upright = ImageOps.exif_transpose(source)
            if not 0.5 <= upright.width / upright.height <= 2:
                raise ValueError("image shape outside gallery range")
            upright.thumbnail((1600, 1600), Image.Resampling.LANCZOS)
            # A fresh pixel-only image carries no EXIF, XMP, comments or ICC.
            clean = Image.new("RGB", upright.size)
            clean.paste(upright.convert("RGB"))
            output = io.BytesIO()
            clean.save(output, format="JPEG", quality=84)
            jpeg = output.getvalue()
            if len(jpeg) > IMAGE_LIMIT:
                raise ValueError("encoded image too large")
            return jpeg, clean.width / clean.height
    except (ValueError, OSError, SyntaxError, binascii.Error, Image.DecompressionBombError):
        raise RecipeAPIError("meal_photo", "Choose a valid photo between 1:2 and 2:1.", 422) from None


def publish(actor_id: str, submission: Submission) -> dict[str, str]:
    jpeg, ratio = prepare_photo(submission.photo)
    meal_id = str(uuid5(MEAL_NAMESPACE, f"{UUID(actor_id)}:{submission.submission_id}"))
    admin = admin_client()
    bucket = admin.storage.from_("social-meals")
    path = f"{meal_id}.jpg"
    try:
        bucket.upload(path, jpeg, {"content-type": "image/jpeg", "cache-control": "0", "upsert": "false"})
    except UPSTREAM_ERRORS:
        # An upload can have committed despite a lost response. Never overwrite
        # or delete an object here; prove that it holds the same prepared bytes.
        try:
            existing = bucket.download(path)
        except UPSTREAM_ERRORS:
            raise unavailable() from None
        if existing != jpeg:
            raise RecipeAPIError("meal_submission_conflict", "This submission already has a different photo.", 409) from None
    try:
        result = admin.rpc("publish_social_meal", {
            "actor_id": actor_id,
            "meal_id": meal_id,
            "shared_recipe_id": str(submission.shared_recipe_id) if submission.shared_recipe_id else None,
            "kitchen_recipe_id": str(submission.kitchen_recipe_id) if submission.kitchen_recipe_id else None,
            "meal_caption": submission.caption,
            "photo_aspect_ratio": ratio,
            "confirmed_recipe": submission.confirmed_recipe.model_dump() if submission.confirmed_recipe else None,
        }).execute().data
    except APIError as error:
        if error.code == "23514" and error.message == "The public recipe preview changed; review it again":
            raise RecipeAPIError("meal_recipe_changed", "The public recipe changed. Review it before posting.", 409) from None
        if error.code in {"P0002", "23503"}:
            raise RecipeAPIError("meal_recipe_missing", "That recipe is no longer available.", 404) from None
        if error.code == "23505":
            raise RecipeAPIError("meal_submission_conflict", "This submission has already been used.", 409) from None
        if error.code == "42501" and error.message == "Social access is unavailable":
            raise social_access_denied() from None
        raise unavailable() from None
    except HTTPError:
        raise unavailable() from None
    if result != meal_id:
        raise unavailable()
    return {"meal_id": meal_id}


@router.post("/meals")
async def post_meal(request: Request, actor_id: str = Depends(eligible_actor)) -> dict[str, str]:
    # Bound the body before handing it to the decoder, including chunked requests.
    body = bytearray()
    async for chunk in request.stream():
        if len(body) + len(chunk) > BODY_LIMIT:
            raise RecipeAPIError("meal_photo", "That photo is too large. Choose a smaller one.", 413)
        body.extend(chunk)
    try:
        submission = Submission.model_validate_json(body)
    except ValidationError:
        raise RecipeAPIError("meal_invalid", "A photo and one confirmed recipe are required.", 422) from None
    return await run_in_threadpool(publish, actor_id, submission)
