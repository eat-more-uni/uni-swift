import json
from base64 import b64encode
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from threading import Lock
from uuid import UUID

import httpx
import pytest
from fastapi.testclient import TestClient
from PIL import Image
from supabase import create_client
from supabase.lib.client_options import SyncClientOptions

from app import deps, meal_publish
from app.main import app

ACTOR = "10000000-0000-0000-0000-000000000001"
OTHER = "10000000-0000-0000-0000-000000000002"
RECIPE = "10000000-0000-0000-0000-000000000003"
SUBMISSION = "10000000-0000-0000-0000-000000000004"
PREVIEW = {"title": "Toast", "ingredients": ["Bread"], "instructions": ["Toast."]}


def jpeg(color="red", size=(120, 80)):
    target = BytesIO()
    exif = Image.Exif()
    exif[274] = 6  # Orientation: upright output must be 80 × 120.
    exif[270] = "private camera metadata"
    Image.new("RGB", size, color).save(target, "JPEG", exif=exif, comment=b"private comment")
    return b64encode(target.getvalue()).decode()


class Upstream:
    """Use real SDK request/response parsing against a disposable local transport."""

    def __init__(self):
        self.objects = {}
        self.meals = {}
        self.events = []
        self.drop_upload_response = False
        self.drop_rpc_response = False
        self.unavailable_before_upload = False
        self.preview_changed = False
        self.access = {"status": "eligible", "rules_version": 1}
        self.deny_at_publish = False
        self.lock = Lock()

    def handle(self, request):
        with self.lock:
            return self._respond(request)

    def _respond(self, request):
        path = request.url.path
        token = request.headers.get("authorization")
        self.events.append((request.method, path, token))
        if path == "/auth/v1/user":
            ids = {"Bearer invited-token": ACTOR, "Bearer other-invite": OTHER}
            if token not in ids:
                return httpx.Response(401, json={"message": "invalid token"})
            return httpx.Response(200, json={"id": ids[token], "aud": "authenticated",
                                             "created_at": "2026-01-01T00:00:00Z", "app_metadata": {}, "user_metadata": {}})
        if path == "/rest/v1/rpc/social_access":
            assert request.headers["apikey"] == deps.SUPABASE_PUBLISHABLE_KEY
            assert token in {"Bearer invited-token", "Bearer other-invite"}
            assert json.loads(request.read()) == {}
            return httpx.Response(200, json=self.access)
        assert request.headers["apikey"] == meal_publish.SUPABASE_SECRET_KEY
        if path.startswith("/storage/v1/object/"):
            name = path.split("/")[-1]
            assert path.split("/")[-2] == "social-meals"
            assert name.endswith(".jpg") and str(UUID(name[:-4])) == name[:-4]
            if request.method == "POST":
                assert request.headers["x-upsert"] == "false"
                if self.unavailable_before_upload:
                    raise httpx.ReadTimeout("offline before write", request=request)
                if name in self.objects:
                    return httpx.Response(409, json={"statusCode": "409", "message": "Exists", "error": "Duplicate"})
                # storage-py uploads multipart bytes, regardless of input type.
                payload = request.read()
                start = payload.index(b"\xff\xd8")
                end = payload.rindex(b"\xff\xd9") + 2
                self.objects[name] = payload[start:end]
                if self.drop_upload_response:
                    self.drop_upload_response = False
                    raise httpx.ReadTimeout("offline after object write", request=request)
                return httpx.Response(200, json={"Key": f"social-meals/{name}"})
            assert request.method == "GET"
            if name in self.objects:
                return httpx.Response(200, content=self.objects[name])
            return httpx.Response(404, json={"statusCode": "404", "message": "Missing", "error": "not_found"})
        payload = json.loads(request.read())
        if path == "/rest/v1/rpc/social_meal_recipe_preview":
            assert payload.keys() == {"actor_id", "kitchen_recipe_id"}
            return httpx.Response(200, json=PREVIEW if payload == {"actor_id": ACTOR, "kitchen_recipe_id": RECIPE} else None)
        assert path == "/rest/v1/rpc/publish_social_meal"
        assert payload["actor_id"] in (ACTOR, OTHER)
        meal_id = payload["meal_id"]
        assert f"{meal_id}.jpg" in self.objects
        assert payload["photo_aspect_ratio"] == pytest.approx(2 / 3)
        if self.deny_at_publish:
            return httpx.Response(403, json={"code": "42501", "message": "Social access is unavailable",
                                             "details": None, "hint": None})
        if self.preview_changed:
            return httpx.Response(400, json={"code": "23514", "message": "The public recipe preview changed; review it again",
                                             "details": None, "hint": None})
        existing = self.meals.setdefault(meal_id, payload)
        assert existing == payload
        if self.drop_rpc_response:
            self.drop_rpc_response = False
            raise httpx.ReadTimeout("offline after post commit", request=request)
        return httpx.Response(200, json=meal_id)


@pytest.fixture
def harness(monkeypatch):
    upstream = Upstream()
    monkeypatch.setenv("UNI_SOCIAL_MEAL_PUBLISH", "YES")
    with httpx.Client(transport=httpx.MockTransport(upstream.handle)) as transport:
        def make_client(url, key):
            return create_client(url, key, SyncClientOptions(httpx_client=transport))

        monkeypatch.setattr(deps, "create_client", make_client)
        monkeypatch.setattr(meal_publish, "create_client", make_client)
        with TestClient(app) as api:
            yield api, upstream


def auth(token="invited-token"):
    return {"Authorization": f"Bearer {token}"}


def submission(**updates):
    return {"submission_id": SUBMISSION, "kitchen_recipe_id": RECIPE,
            "confirmed_recipe": PREVIEW, "photo": jpeg(), "caption": "Lunch", **updates}


@pytest.mark.parametrize("token", [None, "invalid-token"])
def test_unauthenticated_preview_and_write_do_not_touch_service(harness, token):
    api, upstream = harness
    headers = auth(token) if token else {}
    assert api.get(f"/v1/social/kitchen-recipes/{RECIPE}/meal-preview", headers=headers).status_code == 401
    assert api.post("/v1/social/meals", headers=headers, json=submission()).status_code == 401
    assert not any(path.startswith(("/storage/", "/rest/v1/rpc/")) for _, path, _ in upstream.events)


def test_disabled_by_default(harness, monkeypatch):
    api, upstream = harness
    monkeypatch.delenv("UNI_SOCIAL_MEAL_PUBLISH")
    assert api.post("/v1/social/meals", headers=auth(), json=submission()).status_code == 404
    assert all(path == "/auth/v1/user" for _, path, _ in upstream.events)


@pytest.mark.parametrize("decision", ["needs_enrollment", "staged_out", "suspended", "disabled", "signed_out", "unknown", None])
def test_server_access_denial_precedes_preview_or_storage(harness, decision):
    api, upstream = harness
    upstream.access = {"status": decision} if decision else [{"id": ACTOR}]
    preview = api.get(f"/v1/social/kitchen-recipes/{RECIPE}/meal-preview", headers=auth())
    post = api.post("/v1/social/meals", headers=auth(), json=submission())
    assert [(r.status_code, r.json()["code"]) for r in (preview, post)] == [(403, "meal_access")] * 2
    assert not upstream.objects and not upstream.meals
    assert {path for _, path, _ in upstream.events} == {"/auth/v1/user", "/rest/v1/rpc/social_access"}


def test_gate_change_after_photo_staging_does_not_publish(harness):
    api, upstream = harness
    upstream.deny_at_publish = True
    post = api.post("/v1/social/meals", headers=auth(), json=submission())
    assert (post.status_code, post.json()["code"]) == (403, "meal_access")
    assert len(upstream.objects) == 1 and not upstream.meals


def test_preview_reads_only_authenticated_owners_projection(harness):
    api, upstream = harness
    path = f"/v1/social/kitchen-recipes/{RECIPE}/meal-preview"
    result = api.get(path, headers=auth())
    assert result.status_code == 200, result.text
    assert result.json() == PREVIEW
    assert api.get(path, headers=auth("other-invite")).status_code == 404
    assert not upstream.objects and not upstream.meals


@pytest.mark.parametrize("invalid", [{"actor_id": OTHER}, {"confirmed_recipe": None},
                                     {"shared_recipe_id": RECIPE}, {"photo": "not jpeg"},
                                     {"photo": jpeg(size=(400, 80))}])
def test_invalid_input_does_not_stage_photo(harness, invalid):
    api, upstream = harness
    response = api.post("/v1/social/meals", headers=auth(), json=submission(**invalid))
    assert response.status_code == 422, response.text
    assert not upstream.objects and not upstream.meals


def test_chunked_body_is_bounded_before_decode(harness):
    api, upstream = harness
    chunks = (b"a" * (1024 * 1024) for _ in range(4))
    response = api.post("/v1/social/meals", headers=auth(), content=chunks)
    assert response.status_code == 413
    assert not upstream.objects and not upstream.meals


def test_retry_after_lost_upload_and_publish_responses(harness):
    api, upstream = harness
    upstream.drop_upload_response = upstream.drop_rpc_response = True
    original = submission()
    first = api.post("/v1/social/meals", headers=auth(), json=original)
    assert first.status_code == 503, first.text
    assert len(upstream.objects) == len(upstream.meals) == 1
    second = api.post("/v1/social/meals", headers=auth(), json=original)
    assert second.status_code == 200, second.text
    meal_id = second.json()["meal_id"]
    assert set(upstream.meals) == {meal_id}
    assert upstream.meals[meal_id]["confirmed_recipe"] == PREVIEW
    jpeg_bytes = upstream.objects[f"{meal_id}.jpg"]
    with Image.open(BytesIO(jpeg_bytes)) as actual:
        assert actual.format == "JPEG" and actual.size == (80, 120)
        assert not actual.getexif() and "comment" not in actual.info and "icc_profile" not in actual.info
    conflict = api.post("/v1/social/meals", headers=auth(), json=submission(photo=jpeg("blue")))
    assert conflict.status_code == 409 and conflict.json()["code"] == "meal_submission_conflict"
    assert upstream.objects[f"{meal_id}.jpg"] == jpeg_bytes


def test_failed_upload_without_an_object_does_not_publish(harness):
    api, upstream = harness
    upstream.unavailable_before_upload = True
    first = api.post("/v1/social/meals", headers=auth(), json=submission())
    assert first.status_code == 503
    assert not upstream.objects and not upstream.meals
    upstream.unavailable_before_upload = False
    assert api.post("/v1/social/meals", headers=auth(), json=submission()).status_code == 200


def test_parallel_duplicates_use_one_immutable_object_and_one_meal_id(harness):
    api, upstream = harness
    body = submission(kitchen_recipe_id=None, confirmed_recipe=None, shared_recipe_id=RECIPE)
    with ThreadPoolExecutor(max_workers=2) as executor:
        responses = list(executor.map(lambda _: api.post("/v1/social/meals", headers=auth(), json=body), range(2)))
    assert [r.status_code for r in responses] == [200, 200]
    assert responses[0].json() == responses[1].json()
    assert len(upstream.objects) == len(upstream.meals) == 1
    other = api.post("/v1/social/meals", headers=auth("other-invite"), json=body)
    assert other.status_code == 200 and other.json() != responses[0].json()
    assert len(upstream.objects) == len(upstream.meals) == 2


def test_stale_confirmation_is_rejected_without_publishing(harness):
    api, upstream = harness
    upstream.preview_changed = True
    response = api.post("/v1/social/meals", headers=auth(), json=submission())
    assert response.status_code == 409 and response.json()["code"] == "meal_recipe_changed"
    assert not upstream.meals and len(upstream.objects) == 1
