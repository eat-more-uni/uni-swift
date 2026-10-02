import asyncio
from uuid import UUID

from httpx import ASGITransport, AsyncClient, Response

from app.deps import current_user
from app.main import app


def post_recipe(body: dict[str, object]) -> Response:
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")

    async def request() -> Response:
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            return await client.post("/v1/recipes", json=body)

    try:
        return asyncio.run(request())
    finally:
        app.dependency_overrides.clear()


def test_incomplete_publish_returns_missing_fields() -> None:
    response = post_recipe(
        {
            "title": " ",
            "status": "published",
            "ingredients": [{"id": "00000000-0000-0000-0000-0000000000b1", "text": "Bread"}],
            "instructions": [{"id": "00000000-0000-0000-0000-0000000000b2", "text": "Toast it"}],
        }
    )

    assert response.status_code == 422
    assert response.json()["missing"] == ["title"]
    assert UUID(response.json()["correlation_id"])


def test_malformed_payload_returns_invalid_error() -> None:
    response = post_recipe({"status": "public"})

    assert response.status_code == 422
    assert response.json()["code"] == "invalid"
    assert UUID(response.json()["correlation_id"])
