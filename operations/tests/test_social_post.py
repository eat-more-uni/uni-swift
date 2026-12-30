import asyncio
import json
import socket
import sys
from pathlib import Path
from types import SimpleNamespace

import httpx
import pytest

from app import imports, social_import, social_metadata_worker
from app.social_import import acquire_metadata as real_acquire_metadata
from app.deps import current_user
from app.fetch import FetchResponse, RateLimiter, SocialPostLinkRequired, fetch_html, resolve_social_share
from app.main import app
from app.social_post import caption_source
from test_social_import import CAPTION, client_for


FIXTURES = json.loads((Path(__file__).parent / "fixtures/social_post_captions.json").read_text())


def model_recipe(fixture):
    recipe = fixture["recipe"]
    return {**recipe, "warnings": [w for w in recipe["warnings"] if w != "caption_text_omitted"]}


def model_for_fixture(monkeypatch, fixture):
    recipe = model_recipe(fixture)
    extraction = social_import.CaptionRecipeExtraction(
        recipe_count="one", title=recipe["title"],
        ingredients=[" ".join(row[key] for key in ("quantity", "unit", "text") if key in row) for row in recipe["ingredients"]],
        instructions=recipe["instructions"], notes=[recipe["notes"]] if "notes" in recipe else [],
    )
    client, responses = client_for(extraction)
    monkeypatch.setattr(imports, "_caption_model_client", lambda: client)
    return client, responses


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
    monkeypatch.setattr(social_import, "acquire_metadata", unexpected)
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
def test_share_link_imports_the_fetched_caption(fixture, monkeypatch, caplog):
    client, responses = model_for_fixture(monkeypatch, fixture)
    visited = []

    def metadata(url):
        visited.append(url)
        return {"description": fixture["caption"], "thumbnail": "https://example.com/ignored.jpg"}

    monkeypatch.setattr(social_import, "acquire_metadata", metadata)
    result = post("import", {"url": fixture["url"]})
    assert result.status_code == 200
    assert result.json() == model_recipe(fixture)
    assert len(client.decisions.calls) == len(responses.calls) == 1
    assert visited == [fixture["recipe"]["source_url"]]
    assert fixture["recipe"]["title"] not in caplog.text


@pytest.mark.parametrize("fixture", FIXTURES, ids=lambda entry: entry["platform"])
def test_direct_url_and_pasted_caption_fallback(fixture, caplog, monkeypatch):
    monkeypatch.delenv("SOCIAL_EGRESS_VERIFIED")
    url, caption = fixture["url"], fixture["caption"]
    link = post("import", {"url": url, "shared_text": caption})
    assert link.status_code == 422
    assert link.json()["code"] == "social_caption_required"
    assert "Paste the written recipe" in link.json()["message"]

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
    "https://vm.tiktok.com/@uni_fixture/video/9000000000000000001",
    "https://tiktok.com/t/",
    "https://www.tiktok.com/@uni_fixture",
    "https://www.instagram.com/share/stories/UniFixture_01/",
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


@pytest.mark.parametrize(("index", "shared_url", "clean_url"), [
    (0, "https://vm.tiktok.com/UniTest/?foo=bar", "https://vm.tiktok.com/UniTest/"),
    (0, "https://tiktok.com/t/UniTest/", "https://www.tiktok.com/t/UniTest/"),
    (1, "https://www.instagram.com/share/reel/UniFixture_01/", "https://www.instagram.com/share/reel/UniFixture_01/"),
    (1, "https://www.instagram.com/share/UniFixture_01/?igsh=abc", "https://www.instagram.com/share/UniFixture_01/"),
])
def test_share_redirect_resolves_to_attributed_recipe(monkeypatch, index, shared_url, clean_url):
    fixture = FIXTURES[index]
    target = fixture["recipe"]["source_url"]
    model_for_fixture(monkeypatch, fixture)
    calls = []
    closed = []

    def requester(url, address, _timeout):
        calls.append((url, address))
        return FetchResponse(302, {"location": fixture["url"]}, [], lambda: closed.append(True))

    def metadata(url):
        source = resolve_social_share(caption_source(url), resolver=lambda *_: ["93.184.216.34"], requester=requester)
        return {"source_url": source.url, "description": fixture["caption"]}

    monkeypatch.setattr(social_import, "acquire_metadata", metadata)
    result = post("import", {"url": shared_url})
    assert result.status_code == 200
    assert result.json()["source_url"] == target
    assert result.json() == model_recipe(fixture)
    assert calls == [(clean_url, "93.184.216.34")]
    assert closed == [True]


@pytest.mark.parametrize("target", [
    "https://example.com/other-page",
    "https://www.instagram.com/reel/UniFixture_01/",
])
def test_social_share_does_not_follow_other_hosts(target):
    source = caption_source("https://vm.tiktok.com/UniTest/")
    visited = []

    def requester(url, *_):
        visited.append(url)
        return FetchResponse(302, {"location": target}, [])

    with pytest.raises(SocialPostLinkRequired):
        resolve_social_share(source, resolver=lambda *_: ["93.184.216.34"], requester=requester)
    assert visited == [source.url]


@pytest.mark.parametrize("metadata", [{}, {"description": "Recipe in the video", "source_url": FIXTURES[0]["recipe"]["source_url"]}, None])
def test_missing_caption_or_unavailable_post_falls_back(monkeypatch, metadata):
    monkeypatch.delenv("OPENAI_API_KEY")

    def acquire(_url):
        if metadata is None:
            raise social_import.SocialImportError("post_unavailable", "Could not read this post")
        return metadata

    monkeypatch.setattr(social_import, "acquire_metadata", acquire)
    url = "https://vm.tiktok.com/UniTest/"
    result = post("import", {"url": url})
    if metadata and metadata.get("description"):
        assert (result.status_code, result.json()["code"]) == (503, "screening_unavailable")
    else:
        assert (result.status_code, result.json()["code"]) == (422, "social_caption_required")
    pasted = post("import/text", {"source_url": url, "text": FIXTURES[0]["caption"]})
    assert pasted.status_code == 200
    assert pasted.json()["source_url"] == url


@pytest.mark.parametrize("fixture", FIXTURES, ids=lambda entry: entry["platform"])
@pytest.mark.parametrize("screening", ["allow", "block", "unavailable"])
@pytest.mark.parametrize("caption", [CAPTION, "Ingredients:\n" + CAPTION])
def test_share_screens_before_model_regardless_of_caption_format(monkeypatch, fixture, screening, caption):
    monkeypatch.setattr(social_import, "acquire_metadata", lambda _url: {
        "description": caption, "thumbnail": "https://example.com/not-used.jpg",
    })
    extraction = social_import.CaptionRecipeExtraction(
        recipe_count="one", title="Toast", ingredients=["2 cups flour", "1 tsp cinnamon"],
        instructions=["Bake for 10 minutes."],
    )
    client, responses = client_for(extraction)
    decide = client.decisions.create
    parse = responses.parse
    events = []

    def screen(**kwargs):
        events.append("decision")
        assert kwargs["input"] == caption
        if screening == "unavailable":
            raise RuntimeError("screening unavailable")
        result = decide(**kwargs)
        if screening == "block":
            result.answers[0].probability = 1
        return result

    def extract(**kwargs):
        events.append("model")
        assert kwargs["store"] is False
        return parse(**kwargs)

    client.decisions.create = screen
    client.responses.parse = extract
    monkeypatch.setattr(imports, "_caption_model_client", lambda: client)
    result = post("import", {"url": fixture["url"]})
    if screening == "allow":
        assert events == ["decision", "model"]
        assert result.status_code == 200
        body = result.json()
        assert body["source_url"] == fixture["recipe"]["source_url"]
        assert body["source_name"] == fixture["recipe"]["source_name"]
        assert body["ingredients"] == [{"quantity": "2", "unit": "cup", "text": "flour"}]
        assert body["instructions"] == ["Bake for 10 minutes."]
        assert "image_url" not in body
    else:
        assert events == ["decision"]
        assert responses.calls == []
        assert (result.status_code, result.json()["code"]) == {
            "block": (422, "unsafe_source"), "unavailable": (503, "screening_unavailable"),
        }[screening]


def test_partial_fetched_recipe_has_both_lists_for_the_share_client(monkeypatch):
    monkeypatch.setattr(social_import, "acquire_metadata", lambda _url: {"description": "Ingredients:\n1 cup rice"})
    client, _ = client_for(social_import.CaptionRecipeExtraction(
        recipe_count="one", title=None, ingredients=["1 cup rice"], instructions=[],
    ))
    monkeypatch.setattr(imports, "_caption_model_client", lambda: client)
    result = post("import", {"url": FIXTURES[0]["url"]})
    assert result.status_code == 200
    assert result.json()["instructions"] == []
    assert result.json()["ingredients"] == [{"quantity": "1", "unit": "cup", "text": "rice"}]


def test_share_worker_resolves_under_socket_guard_and_returns_source_url(monkeypatch):
    import yt_dlp
    from yt_dlp.globals import plugin_dirs

    short = "https://vm.tiktok.com/UniTest/"
    canonical = FIXTURES[0]["recipe"]["source_url"]
    visited = []
    connected = []
    original_connect = socket.socket.connect
    original_connect_ex = socket.socket.connect_ex

    class Downloader:
        def __init__(self, options):
            assert options["skip_download"]

        def __enter__(self):
            return self

        def __exit__(self, *_):
            return False

        def extract_info(self, url, *, download):
            assert (url, download) == (canonical, False)
            return {"description": CAPTION}

    def request(url, address, _timeout):
        visited.append(url)
        with socket.socket() as connection:
            connection.connect((address, 443))
        return FetchResponse(302, {"location": canonical}, [])

    def run(command, *, stdout, **_kwargs):
        assert command[1:] == ["-m", "app.social_metadata_worker", short]
        with monkeypatch.context() as worker:
            worker.setattr(sys, "argv", command[2:])
            worker.setattr(sys, "stdout", SimpleNamespace(buffer=stdout))
            worker.setattr(social_metadata_worker.resource, "setrlimit", lambda *_: None)
            worker.setattr(plugin_dirs, "value", plugin_dirs.value)
            worker.setattr(yt_dlp, "YoutubeDL", Downloader)
            worker.setattr(socket.socket, "connect", lambda _socket, endpoint: connected.append(endpoint))
            worker.setattr(socket.socket, "connect_ex", original_connect_ex)
            worker.setattr(social_metadata_worker, "resolve_social_share", lambda source: resolve_social_share(
                source, resolver=lambda *_: ["93.184.216.34"], requester=request,
            ))
            code = social_metadata_worker.main()
        assert socket.socket.connect is original_connect
        return SimpleNamespace(returncode=code)

    monkeypatch.setattr(social_import.subprocess, "run", run)
    assert real_acquire_metadata(short)["source_url"] == canonical
    assert visited == [short]
    assert connected == [("93.184.216.34", 443)]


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


@pytest.mark.parametrize("fixture", FIXTURES, ids=lambda entry: entry["platform"])
@pytest.mark.parametrize(("egress", "caption", "logged"), [
    (None, "unused", "error=fetch_disabled"),
    ("1", "", "error=no_recipe_found detail=No usable recipe caption was found."),
])
def test_failed_caption_import_logs_the_reason_without_the_link(fixture, egress, caption, logged, monkeypatch, caplog):
    if egress is None:
        monkeypatch.delenv("SOCIAL_EGRESS_VERIFIED")
    monkeypatch.setattr(social_import, "acquire_metadata", lambda url: {"description": caption})
    assert post("import", {"url": fixture["url"]}).status_code == 422
    reasons = [r.getMessage() for r in caplog.records if r.levelname == "WARNING" and r.name == "app.imports"]
    assert len(reasons) == 1
    assert logged in reasons[0]
    assert fixture["url"] not in reasons[0]
