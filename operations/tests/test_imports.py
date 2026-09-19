import asyncio

from httpx import ASGITransport, AsyncClient, Response

from app.deps import current_user
from app.imports import imported_html, imported_image
from app.main import app


def post_import(body: dict[str, object]) -> Response:
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")
    app.dependency_overrides[imported_html] = lambda: (
        '<script type="application/ld+json">'
        '{"@type":"Recipe","name":"Toast"}'
        "</script>"
    )

    async def request() -> Response:
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            return await client.post("/v1/import", json=body)

    try:
        return asyncio.run(request())
    finally:
        app.dependency_overrides.clear()


def test_import_returns_extracted_data_without_writing() -> None:
    response = post_import({"url": "https://example.com/toast"})

    assert response.status_code == 200
    assert response.json() == {
        "source_url": "https://example.com/toast",
        "title": "Toast",
        "warnings": [
            "missing_source_name",
            "missing_ingredients",
            "missing_instructions",
            "missing_image",
            "missing_yield",
        ],
    }


def test_import_rejects_missing_url() -> None:
    response = post_import({})

    assert response.status_code == 422
    assert response.json()["code"] == "invalid"


def test_import_image_returns_bytes_without_writing() -> None:
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")
    app.dependency_overrides[imported_image] = lambda: (b"jpeg", "image/jpeg")

    async def request() -> Response:
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            return await client.post(
                "/v1/import/image",
                json={"url": "https://example.com/cover.jpg"},
            )

    try:
        response = asyncio.run(request())
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.headers["content-type"] == "image/jpeg"
    assert response.content == b"jpeg"
