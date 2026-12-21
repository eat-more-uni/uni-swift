import asyncio
import json
import sys
from pathlib import Path
from types import SimpleNamespace

import httpx
import pytest

from app import imports
from app.deps import current_user
from app.fetch import FetchResponse, RateLimiter, fetch_html
from app.main import app
from app.social_post import caption_source


FIXTURES = json.loads((Path(__file__).parent / "fixtures/social_post_captions.json").read_text())


def unexpected(*_args, **_kwargs):
    pytest.fail("The caption flow must not fetch a platform, call AI, or write a recipe")


@pytest.fixture(autouse=True)
def offline_import(monkeypatch):
    monkeypatch.setenv("SOCIAL_EGRESS_VERIFIED", "1")
    monkeypatch.setenv("OPENAI_API_KEY", "test-key")
    monkeypatch.setenv("IMPORT_DEBUG_LOG_TEXT", "1")
    monkeypatch.setitem(sys.modules, "openai", SimpleNamespace(OpenAI=unexpected))
    monkeypatch.setattr(imports, "fetch_html", unexpected)
    monkeypatch.setattr(imports, "fetch_image", unexpected)
    monkeypatch.setattr(imports, "import_social_caption", unexpected)
    monkeypatch.setattr(imports, "limiter", RateLimiter())
    # This object has no write methods; trying to persist a result would fail.
    app.dependency_overrides[current_user] = lambda: (object(), "caption-test")
    try:
        yield
    finally:
        app.dependency_overrides.pop(current_user, None)


def post(path, body):
    async def request():
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
            return await client.post(f"/v1/{path}", json=body)

    return asyncio.run(request())


@pytest.mark.parametrize("fixture", FIXTURES, ids=lambda entry: entry["platform"])
def test_direct_url_and_pasted_caption_produce_an_unsaved_recipe(fixture, caplog):
    url, caption = fixture["url"], fixture["caption"]
    # A URL (even with extension-provided page text) must not auto-extract.
    link = post("import", {"url": url, "shared_text": caption})
    assert link.status_code == 422
    assert link.json()["code"] == "social_caption_required"
    assert "can't read this post directly" in link.json()["message"]

    result = post("import/text", {"source_url": url, "text": caption, "image_url": "https://example.com/cover.jpg"})
    assert result.status_code == 200
    assert result.json() == fixture["recipe"]
    assert fixture["recipe"]["title"] not in caplog.text
    assert "synthetic" not in caplog.text


@pytest.mark.parametrize("fixture", FIXTURES, ids=lambda entry: entry["platform"])
@pytest.mark.parametrize(("text", "present", "warning"), [
    ("Ingredients:\n• Salt to taste", "ingredients", "missing_instructions"),
    ("Instructions:\n1. Season to taste.", "instructions", "missing_ingredients"),
])
def test_partial_captions_never_fill_missing_fields(fixture, text, present, warning):
    result = post("import/text", {"source_url": fixture["url"], "text": text})
    assert result.status_code == 200
    assert result.json()[present]
    assert warning in result.json()["warnings"]
    assert "missing_title" in result.json()["warnings"]
    assert "title" not in result.json()
    assert warning.removeprefix("missing_") not in result.json()


@pytest.mark.parametrize("fixture", FIXTURES, ids=lambda entry: entry["platform"])
def test_detached_unmarked_recipe_text_is_omitted_with_warning(fixture):
    text = "Toast\nIngredients:\nBread\n#breakfast\nButter\nSteps:\nToast the bread.\n\nSpread the butter."
    result = post("import/text", {"source_url": fixture["url"], "text": text})
    assert result.status_code == 200
    recipe = result.json()
    assert recipe["ingredients"] == [{"text": "Bread"}]
    assert recipe["instructions"] == ["Toast the bread."]
    assert "caption_text_omitted" in recipe["warnings"]


@pytest.mark.parametrize("fixture", FIXTURES, ids=lambda entry: entry["platform"])
@pytest.mark.parametrize(("text", "code", "status"), [
    ("  \n", "no_recipe_found", 422),
    ("Full recipe in the video! #dinner", "no_recipe_found", 422),
    ("Ingredients:\n#food\nMethod:\n", "no_recipe_found", 422),
    ("Ingredients:\nSalt\nDirections:\nMix.\n\nIngredients:\nPepper", "social_caption_format", 422),
    ("a" * 8_001, "too_large", 413),
])
def test_missing_or_unsupported_content_does_not_make_a_draft(fixture, text, code, status):
    result = post("import/text", {"source_url": fixture["url"], "text": text})
    assert result.status_code == status
    assert result.json()["code"] == code
    assert "ingredients" not in result.json()


@pytest.mark.parametrize("url", [
    "https://vm.tiktok.com/UniTest/",
    "https://tiktok.com/t/UniTest/",
    "https://www.tiktok.com/@uni_fixture",
    "https://www.instagram.com/share/reel/UniFixture_01/",
    "https://www.instagram.com/stories/uni_fixture/1234/",
    "https://www.instagram.com:443/reel/UniFixture_01/",
    "https://www。instagram。com/reel/UniFixture_01/",
    "https://viewer@www.instagram.com/reel/UniFixture_01/",
    "http://www.tiktok.com/@uni_fixture/video/9000000000000000001",
])
def test_unsupported_links_never_reach_the_website_importer(url):
    for path, body in (
        ("import", {"url": url}),
        ("import/text", {"source_url": url, "text": FIXTURES[0]["caption"]}),
    ):
        result = post(path, body)
        assert result.status_code == 422
        assert result.json()["code"] == "unsupported_social_link"


@pytest.mark.parametrize("target", [entry["url"].split("#")[0] for entry in FIXTURES])
def test_website_redirect_to_platform_cannot_fetch_the_post_or_use_shared_text(monkeypatch, target):
    visited = []

    def get(url, _address, _timeout):
        visited.append(url)
        assert url == "https://example.com/redirect"
        return FetchResponse(302, {"location": target}, [])

    monkeypatch.setattr(imports, "fetch_html", lambda url: fetch_html(
        url, resolver=lambda *_: ["93.184.216.34"], requester=get,
    ))
    result = post("import", {"url": "https://example.com/redirect", "shared_text": FIXTURES[0]["caption"]})
    assert result.status_code == 422
    assert result.json()["code"] == "unsupported_social_link"
    assert visited == ["https://example.com/redirect"]


def test_caption_import_is_authenticated():
    app.dependency_overrides.pop(current_user)
    result = post("import/text", {"source_url": FIXTURES[0]["url"], "text": FIXTURES[0]["caption"]})
    assert result.status_code == 401


def test_other_direct_post_shapes_and_exact_hostname():
    instagram = caption_source("https://www.instagram.com/p/UniFixture_01/")
    tiktok = caption_source("https://www.tiktok.com/@uni_fixture/photo/9000000000000000002")
    assert instagram and instagram.name == "Instagram"
    assert tiktok and tiktok.name == "TikTok · @uni_fixture"
    assert caption_source("https://tiktok.com.example.org/@uni_fixture/video/9000000000000000001") is None
