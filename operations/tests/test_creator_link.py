import json
from functools import partial

import pytest

import app.creator_link as creator_link
import app.social_import as social_import
from app.creator_link import caption_links, follow_creator_link
from app.fetch import FetchFailed, FetchResponse, fetch_html
from app.reel_import import ReelImportError, import_reel
from app.social_post import CaptionSource
from tests.test_reel_import import FakeClient, caption_extraction, media_extraction, request

POST_URL = "https://www.instagram.com/reel/AbCd12345/"
LINK = "https://www.cookswell.com/creamy-toast"
THIN_CAPTION = f"Creamy toast, full recipe: {LINK}."
EMPTY_EXTRACTION = {"recipe_count": "none", "title": None, "ingredients": [], "instructions": [], "notes": []}


def page(title: str = "Creamy Toast", ingredients=("2 cups flour", "1 tsp salt"), steps=("Mix.", "Bake.")) -> str:
    data = {
        "@context": "https://schema.org", "@type": "Recipe", "name": title,
        "recipeIngredient": list(ingredients),
        "recipeInstructions": [{"@type": "HowToStep", "text": step} for step in steps],
    }
    return f'<html><head><script type="application/ld+json">{json.dumps(data)}</script></head></html>'


def fetcher(html: str, calls: list[str]):
    def fetch(url: str) -> str:
        calls.append(url)
        return html

    return fetch


def test_links_are_trimmed_deduplicated_limited_and_exclude_social_hosts() -> None:
    caption = (
        "See (https://a.example.com/one). Again https://a.example.com/one, "
        "https://www.instagram.com/p/AbCdE1/ https://youtu.be/abcdefghijk "
        "https://b.example.com/two https://c.example.com/three"
    )
    assert caption_links(caption) == ["https://a.example.com/one", "https://b.example.com/two"]


def test_link_fills_a_missing_recipe_and_keeps_the_social_source() -> None:
    calls: list[str] = []
    social = {"source_url": POST_URL, "source_name": "Instagram", "warnings": ["missing_ingredients", "missing_instructions", "missing_image"]}

    result = follow_creator_link(THIN_CAPTION, social, POST_URL, "Instagram", None, fetcher(page(), calls))

    assert calls == [LINK]
    assert result["source_url"] == POST_URL and result["source_name"] == "Instagram"
    assert result["title"] == "Creamy Toast"
    assert [item["text"] for item in result["ingredients"]] == ["flour", "salt"]
    assert result["instructions"] == ["Mix.", "Bake."]
    assert "missing_ingredients" not in result["warnings"] and "missing_instructions" not in result["warnings"]
    assert LINK not in json.dumps(result)


def test_complete_social_result_never_fetches() -> None:
    calls: list[str] = []
    social = {"source_url": POST_URL, "ingredients": [{"text": "flour"}], "instructions": ["Bake."]}
    assert follow_creator_link(THIN_CAPTION, social, POST_URL, "Instagram", None, fetcher(page(), calls)) is None
    assert calls == []


def test_unrelated_page_is_rejected() -> None:
    calls: list[str] = []
    result = follow_creator_link(
        THIN_CAPTION, None, POST_URL, "Instagram", None, fetcher(page(title="Chocolate Lava Cake"), calls),
    )
    assert result is None
    assert calls == [LINK]


def test_page_without_ingredients_and_steps_is_rejected() -> None:
    result = follow_creator_link(
        THIN_CAPTION, None, POST_URL, "Instagram", None, fetcher(page(ingredients=(), steps=()), []),
    )
    assert result is None


def test_at_most_two_links_are_tried() -> None:
    calls: list[str] = []
    caption = "Toast https://a.example.com/x https://b.example.com/y https://c.example.com/z"
    assert follow_creator_link(caption, None, POST_URL, "Instagram", None, fetcher("<html></html>", calls)) is None
    assert calls == ["https://a.example.com/x", "https://b.example.com/y"]


def test_fetch_failure_keeps_going_then_returns_nothing() -> None:
    def failing(_url: str) -> str:
        raise FetchFailed

    assert follow_creator_link(THIN_CAPTION, None, POST_URL, "Instagram", None, failing) is None


@pytest.mark.parametrize("address", ["127.0.0.1", "10.0.0.5", "169.254.169.254", "::1"])
def test_private_and_local_addresses_are_refused(monkeypatch, address) -> None:
    requested: list[str] = []

    def requester(*args):
        requested.append(args[0])
        return FetchResponse(200, {"content-type": "text/html"}, [page().encode()])

    monkeypatch.setattr(
        creator_link, "fetch_html",
        partial(fetch_html, resolver=lambda *_: [address], requester=requester),
    )
    caption = "Creamy toast http://localhost/creamy-toast http://intranet.example/creamy-toast"
    assert follow_creator_link(caption, None, POST_URL, "Instagram", None) is None
    assert requested == []


def test_literal_local_links_are_refused_by_the_fetcher() -> None:
    requested: list[str] = []
    result = follow_creator_link(
        "Creamy toast http://127.0.0.1/creamy-toast http://[::1]/creamy-toast", None, POST_URL, "Instagram", None,
        lambda url: fetch_html(url, requester=lambda *args: requested.append(args[0])),
    )
    assert result is None
    assert requested == []


def caption_source() -> CaptionSource:
    return CaptionSource(POST_URL, "Instagram")


def test_caption_route_follows_the_link_when_caption_has_no_recipe(monkeypatch) -> None:
    calls: list[str] = []
    monkeypatch.setattr(social_import, "acquire_metadata", lambda _url: {"description": THIN_CAPTION})
    monkeypatch.setattr(creator_link, "fetch_html", fetcher(page(), calls))
    client = FakeClient(caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION))

    result = social_import.import_post_caption(caption_source(), lambda: client)

    assert calls == [LINK]
    assert result["source_url"] == POST_URL
    assert result["instructions"] == ["Mix.", "Bake."]


def test_caption_route_without_a_usable_link_keeps_the_original_error(monkeypatch) -> None:
    monkeypatch.setattr(social_import, "acquire_metadata", lambda _url: {"description": "Yum #food"})
    monkeypatch.setattr(creator_link, "fetch_html", lambda _url: pytest.fail("fetched"))
    client = FakeClient(caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION))
    with pytest.raises(social_import.SocialImportError) as error:
        social_import.import_post_caption(caption_source(), lambda: client)
    assert error.value.code == "no_recipe_found"


def test_caption_route_fetch_failure_keeps_the_original_error(monkeypatch) -> None:
    monkeypatch.setattr(social_import, "acquire_metadata", lambda _url: {"description": THIN_CAPTION})

    def failing(_url: str) -> str:
        raise FetchFailed

    monkeypatch.setattr(creator_link, "fetch_html", failing)
    client = FakeClient(caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION))
    with pytest.raises(social_import.SocialImportError) as error:
        social_import.import_post_caption(caption_source(), lambda: client)
    assert error.value.code == "no_recipe_found"


def test_caption_route_full_caption_never_fetches(monkeypatch) -> None:
    caption = f"Toast\n2 cups flour\n1 tsp salt\nMix flour and salt.\nBake for 10 minutes.\n{LINK}"
    monkeypatch.setattr(social_import, "acquire_metadata", lambda _url: {"description": caption})
    monkeypatch.setattr(creator_link, "fetch_html", lambda _url: pytest.fail("fetched"))
    result = social_import.import_post_caption(caption_source(), lambda: FakeClient(caption_extraction=caption_extraction()))
    assert result["title"] == "Toast"


def test_reel_route_follows_the_link_when_media_finds_nothing(monkeypatch) -> None:
    calls: list[str] = []
    monkeypatch.setattr(creator_link, "fetch_html", fetcher(page(), calls))
    client = FakeClient(
        caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION),
        media_extraction=type(media_extraction())(recipe_count="none", title=None, servings=None, components=[], steps=[]),
    )
    result = import_reel(request(caption=THIN_CAPTION), lambda: client)
    assert calls == [LINK]
    assert result["source_url"] == POST_URL and result["source_name"] == "Instagram"
    assert result["instructions"] == ["Mix.", "Bake."]


def test_reel_route_follows_the_link_when_media_is_missing(monkeypatch) -> None:
    monkeypatch.setattr(creator_link, "fetch_html", fetcher(page(), []))
    client = FakeClient(caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION))
    result = import_reel(request(caption=THIN_CAPTION, audio_base64=None, audio_seconds=None, frames_base64=[]), lambda: client)
    assert result["title"] == "Creamy Toast"


def test_reel_route_full_media_result_never_fetches(monkeypatch) -> None:
    monkeypatch.setattr(creator_link, "fetch_html", lambda _url: pytest.fail("fetched"))
    client = FakeClient(
        caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION), media_extraction=media_extraction(),
    )
    result = import_reel(request(caption=THIN_CAPTION), lambda: client)
    assert result["title"] == "Flatbread"


def test_reel_route_fetch_failure_keeps_the_original_error(monkeypatch) -> None:
    def failing(_url: str) -> str:
        raise FetchFailed

    monkeypatch.setattr(creator_link, "fetch_html", failing)
    client = FakeClient(caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION))
    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption=THIN_CAPTION, audio_base64=None, audio_seconds=None, frames_base64=[]), lambda: client)
    assert error.value.code == "media_required"


def test_reel_route_follows_the_link_when_screening_finds_no_recipe(monkeypatch) -> None:
    calls: list[str] = []
    monkeypatch.setattr(creator_link, "fetch_html", fetcher(page(), calls))
    client = FakeClient(caption_extraction=type(caption_extraction())(**EMPTY_EXTRACTION), media_extraction=media_extraction(), route="none")
    result = import_reel(request(caption=THIN_CAPTION), lambda: client)
    assert calls == [LINK]
    assert result["title"] == "Creamy Toast"


def partial_caption_extraction():
    return type(caption_extraction())(
        recipe_count="one", title="Toast", ingredients=["2 cups flour"], instructions=[], notes=[],
    )


def test_reel_route_partial_caption_without_link_keeps_the_media_error(monkeypatch) -> None:
    monkeypatch.setattr(creator_link, "fetch_html", lambda _url: pytest.fail("fetched"))
    client = FakeClient(caption_extraction=partial_caption_extraction())
    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption="Toast\n2 cups flour", audio_base64=None, audio_seconds=None, frames_base64=[]), lambda: client)
    assert error.value.code == "media_required"


def test_reel_route_partial_caption_is_kept_when_the_link_fails(monkeypatch) -> None:
    def failing(_url: str) -> str:
        raise FetchFailed

    monkeypatch.setattr(creator_link, "fetch_html", failing)
    client = FakeClient(caption_extraction=partial_caption_extraction())
    caption = f"Toast\n2 cups flour\nFull recipe: {LINK}"
    result = import_reel(request(caption=caption, audio_base64=None, audio_seconds=None, frames_base64=[]), lambda: client)
    assert result["title"] == "Toast"
