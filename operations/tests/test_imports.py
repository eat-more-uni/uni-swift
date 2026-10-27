import asyncio
import sys
from types import SimpleNamespace

from httpx import ASGITransport, AsyncClient, Response

from app.deps import current_user
from app.imports import imported_html, imported_image
from app.main import app
from app.fetch import SiteBlocked
from app.web_text_import import WebTextImportError


def post_import(body: dict[str, object], html: str | None = None) -> Response:
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")
    app.dependency_overrides[imported_html] = lambda: html if html is not None else (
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


def test_text_import_uses_screened_extraction_without_fetch(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    seen = []
    monkeypatch.setattr(
        "app.imports.import_recipe_text",
        lambda text, url, _client: seen.append((text, url)) or {
            "source_url": url or "", "title": "Toast", "ingredients": [{"text": "bread"}],
            "instructions": ["Toast bread."], "warnings": [],
        },
    )
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")

    async def request() -> Response:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            return await client.post("/v1/import/text", json={"text": "Toast\n1 slice bread\nToast bread."})

    try:
        response = asyncio.run(request())
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert seen == [("Toast\n1 slice bread\nToast bread.", None)]


def test_text_import_rejects_excessive_input() -> None:
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")

    async def request() -> Response:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            return await client.post("/v1/import/text", json={"text": "x" * 8001})

    try:
        response = asyncio.run(request())
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 413
    assert response.json()["code"] == "too_large"


def test_shared_text_can_include_a_safe_cover_url(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    monkeypatch.setattr(
        "app.imports.import_recipe_text",
        lambda _text, url, _client: {
            "source_url": url, "title": "Toast", "ingredients": [{"text": "bread"}],
            "instructions": ["Toast bread."], "warnings": ["missing_image"],
        },
    )
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")

    async def request(image_url: str) -> Response:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            return await client.post("/v1/import/text", json={
                "text": "Toast\n1 slice bread\nToast bread.",
                "source_url": "https://example.com/toast",
                "image_url": image_url,
                "tags": ["Dinner", "dinner", "x" * 41],
            })

    try:
        safe = asyncio.run(request("https://cdn.example.com/toast.jpg"))
        unsafe = asyncio.run(request("http://127.0.0.1/private.png"))
    finally:
        app.dependency_overrides.clear()

    assert safe.json()["image_url"] == "https://cdn.example.com/toast.jpg"
    assert "missing_image" not in safe.json()["warnings"]
    assert "tags" not in safe.json()
    assert "image_url" not in unsafe.json()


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


def test_social_import_is_disabled_until_egress_and_platform_are_verified(monkeypatch) -> None:
    monkeypatch.delenv("SOCIAL_EGRESS_VERIFIED", raising=False)
    monkeypatch.setenv("SOCIAL_ENABLED_PLATFORMS", "instagram")

    response = post_import({"url": "https://www.instagram.com/reel/AbCd12345/"})

    assert response.status_code == 422
    assert response.json()["code"] == "social_unavailable"


def test_social_import_uses_existing_response_shape(monkeypatch) -> None:
    monkeypatch.setenv("SOCIAL_EGRESS_VERIFIED", "1")
    monkeypatch.setenv("SOCIAL_ENABLED_PLATFORMS", "instagram")
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    monkeypatch.setattr(
        "app.imports.import_social_caption",
        lambda url, _client: {"source_url": url, "ingredients": [{"text": "flour"}], "warnings": ["missing_instructions"]},
    )

    response = post_import({"url": "https://www.instagram.com/reel/AbCd12345/"})

    assert response.status_code == 200
    assert response.json()["ingredients"] == [{"text": "flour"}]


def test_web_import_uses_text_only_when_jsonld_is_missing(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    called = []
    monkeypatch.setattr(
        "app.imports.import_web_text",
        lambda html, url, _client: called.append((html, url))
        or {"source_url": url, "ingredients": [{"text": "bread"}], "warnings": []},
    )

    html = "<main><h1>Toast</h1><h2>Ingredients</h2><p>1 slice bread</p></main>"
    response = post_import({"url": "https://example.com/toast"}, html)

    assert response.status_code == 200
    assert response.json()["ingredients"] == [{"text": "bread"}]
    assert called == [(html, "https://example.com/toast")]


def test_shared_page_text_follows_jsonld_and_precedes_server_text(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    called = []
    monkeypatch.setattr(
        "app.imports.import_recipe_text",
        lambda text, url, _client: called.append((text, url)) or {
            "source_url": url, "title": "Toast", "ingredients": [{"text": "bread"}],
            "instructions": ["Toast bread."], "warnings": ["missing_image"],
        },
    )
    monkeypatch.setattr("app.imports.import_web_text", lambda *_: (_ for _ in ()).throw(AssertionError("server text ran")))
    body = {
        "url": "https://example.com/toast",
        "shared_text": "Toast\nIngredients\n1 slice bread\nInstructions\nToast bread.",
        "shared_image_url": "https://example.com/toast.jpg",
    }
    response = post_import(body, "<main><h1>Toast</h1></main>")

    assert response.status_code == 200
    assert called == [(body["shared_text"], body["url"])]
    assert response.json()["image_url"] == "https://example.com/toast.jpg"


def test_shared_page_text_failure_uses_server_text(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    monkeypatch.setattr(
        "app.imports.import_recipe_text",
        lambda *_: (_ for _ in ()).throw(WebTextImportError("no_recipe_found", "No recipe.")),
    )
    monkeypatch.setattr(
        "app.imports.import_web_text",
        lambda _html, url, _client: {"source_url": url, "title": "Toast", "warnings": []},
    )

    response = post_import({"url": "https://example.com/toast", "shared_text": "bad shared text"}, "<main>Toast</main>")

    assert response.status_code == 200
    assert response.json()["title"] == "Toast"


def test_blocked_fetch_uses_shared_page_text(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    monkeypatch.setattr("app.imports.fetch_html", lambda _: (_ for _ in ()).throw(SiteBlocked))
    monkeypatch.setattr(
        "app.imports.import_recipe_text",
        lambda text, url, _client: {
            "source_url": url, "title": "Toast", "ingredients": [{"text": text}],
            "instructions": ["Toast bread."], "warnings": [],
        },
    )
    app.dependency_overrides[current_user] = lambda: (object(), "user-id")

    async def request() -> Response:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            return await client.post("/v1/import", json={
                "url": "https://example.com/toast", "shared_text": "1 slice bread",
            })

    try:
        response = asyncio.run(request())
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 200
    assert response.json()["ingredients"] == [{"text": "1 slice bread"}]


def test_text_fallback_keeps_image_from_page_markup(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    monkeypatch.setattr(
        "app.imports.import_web_text",
        lambda _html, url, _client: {
            "source_url": url, "title": "Chicken Parmesan", "ingredients": [{"text": "chicken"}],
            "instructions": ["Bake chicken."], "warnings": ["missing_image", "missing_source_name"],
        },
    )
    html = (
        '<meta property="og:site_name" content="Menu Musings">'
        '<div class="post-body"><h3>Chicken Parmesan</h3>'
        '<img src="/photos/chicken.jpg" width="640"></div>'
        '<span class="post-labels"><a rel="tag">CHICKEN</a></span>'
    )

    response = post_import({"url": "https://example.com/chicken"}, html)

    assert response.status_code == 200
    assert response.json()["image_url"] == "https://example.com/photos/chicken.jpg"
    assert response.json()["source_name"] == "Menu Musings"
    assert "tags" not in response.json()
    assert "missing_image" not in response.json()["warnings"]


def test_usable_jsonld_avoids_model_even_when_key_is_configured(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setattr(
        "app.imports.import_web_text",
        lambda *_args: (_ for _ in ()).throw(AssertionError("text fallback was called")),
    )
    monkeypatch.setattr(
        "app.imports.import_recipe_text",
        lambda *_args: (_ for _ in ()).throw(AssertionError("shared text fallback was called")),
    )

    response = post_import(
        {"url": "https://example.com/toast", "shared_text": "Toast\nIngredients\n1 slice bread"},
        '<script type="application/ld+json">'
        '{"@type":"Recipe","name":"Toast","recipeIngredient":["1 slice bread"],'
        '"recipeInstructions":["Toast bread."]}'
        "</script>",
    )

    assert response.status_code == 200
    assert response.json()["title"] == "Toast"


def test_incomplete_jsonld_uses_shared_text(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    monkeypatch.setattr(
        "app.imports.import_recipe_text",
        lambda text, url, _client: {
            "source_url": url, "title": "Toast", "ingredients": [{"text": text}],
            "instructions": ["Toast bread."], "warnings": [],
        },
    )
    monkeypatch.setattr("app.imports.import_web_text", lambda *_: (_ for _ in ()).throw(AssertionError("server text ran")))

    response = post_import(
        {"url": "https://example.com/toast", "shared_text": "1 slice bread"},
        '<script type="application/ld+json">'
        '{"@type":"Recipe","name":"Toast","recipeIngredient":["1 slice bread"]}'
        "</script>",
    )

    assert response.status_code == 200
    assert response.json()["instructions"] == ["Toast bread."]


def test_title_only_jsonld_tries_text_fallback(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))
    monkeypatch.setattr(
        "app.imports.import_web_text",
        lambda _html, url, _client: {
            "source_url": url,
            "ingredients": [{"text": "bread"}],
            "instructions": ["Toast the bread."],
            "warnings": ["missing_image"],
        },
    )
    html = (
        '<script type="application/ld+json">{"@type":"Recipe","name":"Toast"}</script>'
        "<main><h2>Ingredients</h2><p>1 slice bread</p>"
        "<h2>Instructions</h2><p>Toast the bread.</p></main>"
    )

    response = post_import({"url": "https://example.com/toast"}, html)

    assert response.status_code == 200
    assert response.json()["instructions"] == ["Toast the bread."]


def test_unsafe_web_text_is_not_hidden_by_partial_jsonld(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))

    def blocked(*_args):
        raise WebTextImportError("unsafe_source", "This source cannot be imported.", 422)

    monkeypatch.setattr("app.imports.import_web_text", blocked)

    response = post_import({"url": "https://example.com/toast"})

    assert response.status_code == 422
    assert response.json()["code"] == "unsafe_source"


def test_unavailable_screening_is_not_hidden_by_partial_jsonld(monkeypatch) -> None:
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=lambda **_: object()))

    def unavailable(*_args):
        raise WebTextImportError("screening_unavailable", "Safety check unavailable.", 503)

    monkeypatch.setattr("app.imports.import_web_text", unavailable)

    response = post_import({"url": "https://example.com/toast"})

    assert response.status_code == 503
    assert response.json()["code"] == "screening_unavailable"


def test_web_text_requires_key_only_for_recipe_like_page(monkeypatch) -> None:
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    recipe_html = "<main><h1>Toast</h1><h2>Ingredients</h2><p>1 slice bread</p></main>"

    recipe = post_import({"url": "https://example.com/toast"}, recipe_html)
    irrelevant = post_import(
        {"url": "https://example.com/about"},
        "<main><h1>About us</h1><p>Welcome to our site.</p></main>",
    )

    assert recipe.status_code == 503
    assert recipe.json()["code"] == "web_unavailable"
    assert irrelevant.status_code == 422
    assert irrelevant.json()["code"] == "no_recipe_found"
