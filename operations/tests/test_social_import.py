from types import SimpleNamespace

import httpx
import pytest
from openai import RateLimitError

from app.social_import import (
    CaptionRecipeExtraction,
    SocialImportError,
    import_social_caption,
    social_platform,
)
from app.social_metadata_worker import _guard_sockets, _public_destination


CAPTION = "Toast\n2 cups flour\n1 tsp salt\nMix flour and salt.\nBake for 10 minutes."
URL = "https://www.instagram.com/reel/AbCd12345/"


class FakeResponses:
    def __init__(self, extraction):
        self.extraction = extraction
        self.calls = []

    def parse(self, **kwargs):
        self.calls.append(kwargs)
        return SimpleNamespace(output_parsed=self.extraction, status="completed", usage=None)


class FakeDecisions:
    def __init__(self):
        self.calls = []

    def create(self, **kwargs):
        self.calls.append(kwargs)
        return SimpleNamespace(answers=[
            SimpleNamespace(name="prompt_injection", type="predicate", probability=0.01),
            SimpleNamespace(name="unsafe_request", type="predicate", probability=0.01),
            SimpleNamespace(name="recipe_count", type="choice", choice="one", confidence=0.95),
            SimpleNamespace(name="explicit_ingredients", type="predicate", probability=0.95),
            SimpleNamespace(name="usable_steps", type="predicate", probability=0.95),
        ], usage=None)


def client_for(extraction):
    responses = FakeResponses(extraction)
    return SimpleNamespace(decisions=FakeDecisions(), responses=responses), responses


@pytest.mark.parametrize(
    ("url", "platform"),
    [
        (URL, "instagram"),
        ("https://www.instagram.com/share/reel/_69O6RoGd/", "instagram"),
        ("https://www.instagram.com/share/p/_69O6RoGd/", "instagram"),
        ("https://www.tiktok.com/@cook/video/1234567890123456789", "tiktok"),
        ("https://www.youtube.com/watch?v=abcdefghijk", "youtube"),
        ("https://youtu.be/abcdefghijk", "youtube"),
        ("https://example.com/recipe", None),
    ],
)
def test_social_host_router(url, platform):
    assert social_platform(url) == platform


@pytest.mark.parametrize(
    ("url", "invalid_social"),
    [
        ("http://www.instagram.com/reel/AbCd12345/", True),
        ("https://www.instagram.com.evil.test/reel/AbCd12345/", False),
        ("https://www.instagram.com:444/reel/AbCd12345/", True),
        ("https://www.instagram.com/@cook", True),
        ("https://www.youtube.com/playlist?list=abc", True),
    ],
)
def test_social_host_router_rejects_invalid_or_lookalike_urls(url, invalid_social):
    if invalid_social:
        with pytest.raises(SocialImportError) as error:
            social_platform(url)
        assert error.value.code == "invalid_url"
    else:
        assert social_platform(url) is None


def test_complete_caption_keeps_verbatim_order(monkeypatch):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": CAPTION, "uploader": "Cook", "title": "Video title"},
    )
    extraction = CaptionRecipeExtraction(
        recipe_count="one",
        title="Toast",
        ingredients=["1 tsp salt", "2 cups flour"],
        instructions=["Bake for 10 minutes.", "Mix flour and salt."],
    )
    client, responses = client_for(extraction)

    result = import_social_caption(URL, client)

    assert result["source_url"] == URL
    assert result["source_name"] == "Cook"
    assert result["title"] == "Toast"
    assert result["ingredients"] == [
        {"text": "flour", "quantity": "2", "unit": "cup"},
        {"text": "salt", "quantity": "1", "unit": "tsp"},
    ]
    assert result["instructions"] == ["Mix flour and salt.", "Bake for 10 minutes."]
    assert result["warnings"] == ["missing_image", "missing_yield"]
    assert len(responses.calls) == 1
    assert len(client.decisions.calls) == 1


def test_partial_caption_has_missing_instructions(monkeypatch):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": "Pasta\n100 g pasta", "uploader": "Cook"},
    )
    client, _ = client_for(CaptionRecipeExtraction(
        recipe_count="one", title="Pasta", ingredients=["100 g pasta"], instructions=[]
    ))

    result = import_social_caption(URL, client)

    assert result["ingredients"] == [{"text": "pasta", "quantity": "100", "unit": "g"}]
    assert "missing_instructions" in result["warnings"]


def test_social_import_preserves_explicit_caption_note(monkeypatch):
    caption = CAPTION + "\nNote: Keep leftovers chilled."
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": caption, "uploader": "Cook"},
    )
    client, _ = client_for(CaptionRecipeExtraction(
        recipe_count="one", title="Toast", ingredients=["2 cups flour"],
        instructions=["Bake for 10 minutes."],
        notes=["Keep leftovers chilled."],
    ))

    result = import_social_caption(URL, client)

    assert result["notes"] == "Keep leftovers chilled."


def test_social_thumbnail_becomes_cover_image(monkeypatch):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {
            "description": CAPTION,
            "uploader": "Cook",
            "thumbnail": "https://cdn.example.com/cover.jpg?expires=123",
        },
    )
    client, _ = client_for(CaptionRecipeExtraction(
        recipe_count="one", title="Toast", ingredients=["2 cups flour"], instructions=[]
    ))

    result = import_social_caption(URL, client)

    assert result["image_url"] == "https://cdn.example.com/cover.jpg?expires=123"
    assert "missing_image" not in result["warnings"]


@pytest.mark.parametrize("thumbnail", [
    "http://127.0.0.1/cover.jpg",
    "https://user:pass@cdn.example.com/cover.jpg",
    "https://cdn.example.com/cover.jpg\nX-Test: injected",
])
def test_social_thumbnail_rejects_unsafe_url(monkeypatch, thumbnail):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": CAPTION, "thumbnail": thumbnail},
    )
    client, _ = client_for(CaptionRecipeExtraction(
        recipe_count="one", title="Toast", ingredients=["2 cups flour"], instructions=[]
    ))

    result = import_social_caption(URL, client)

    assert "image_url" not in result
    assert "missing_image" in result["warnings"]


def test_unsupported_quantity_is_discarded(monkeypatch):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": "Pasta\nPasta\nBoil pasta.", "uploader": "Cook"},
    )
    client, _ = client_for(CaptionRecipeExtraction(
        recipe_count="one", title="Pasta",
        ingredients=["2 cups pasta"], instructions=["Boil pasta."]
    ))

    result = import_social_caption(URL, client)

    assert "ingredients" not in result
    assert result["instructions"] == ["Boil pasta."]
    assert "missing_ingredients" in result["warnings"]


@pytest.mark.parametrize(
    ("extraction", "code"),
    [
        (CaptionRecipeExtraction(recipe_count="none", title=None, ingredients=[], instructions=[]), "no_recipe_found"),
        (CaptionRecipeExtraction(recipe_count="multiple", title=None, ingredients=[], instructions=[]), "multiple_recipes"),
        (None, "extraction_failed"),
    ],
)
def test_no_recipe_multiple_and_refusal(monkeypatch, extraction, code):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": CAPTION, "uploader": "Cook"},
    )
    client, _ = client_for(extraction)

    with pytest.raises(SocialImportError) as error:
        import_social_caption(URL, client)

    assert error.value.code == code


def test_metadata_failure_does_not_call_model(monkeypatch):
    def fail(_url):
        raise SocialImportError("post_unavailable", "Post unavailable", 422)

    monkeypatch.setattr("app.social_import.acquire_metadata", fail)
    client, responses = client_for(None)

    with pytest.raises(SocialImportError) as error:
        import_social_caption(URL, client)

    assert error.value.code == "post_unavailable"
    assert responses.calls == []


def test_social_caption_safety_gate_blocks_extraction(monkeypatch):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": CAPTION, "uploader": "Cook"},
    )
    client, responses = client_for(None)
    client.decisions.create = lambda **_kwargs: SimpleNamespace(answers=[
        SimpleNamespace(name="prompt_injection", type="predicate", probability=0.99),
        SimpleNamespace(name="unsafe_request", type="predicate", probability=0.01),
        SimpleNamespace(name="recipe_count", type="choice", choice="one", confidence=0.95),
        SimpleNamespace(name="explicit_ingredients", type="predicate", probability=0.95),
        SimpleNamespace(name="usable_steps", type="predicate", probability=0.95),
    ], usage=None)

    with pytest.raises(SocialImportError) as error:
        import_social_caption(URL, client)

    assert error.value.code == "unsafe_source"
    assert responses.calls == []


def test_exhausted_api_credits_are_not_retryable(monkeypatch):
    monkeypatch.setattr(
        "app.social_import.acquire_metadata",
        lambda _url: {"description": CAPTION, "uploader": "Cook"},
    )
    request = httpx.Request("POST", "https://api.openai.com/v1/responses")
    response = httpx.Response(429, request=request)
    failure = RateLimitError(
        "No credits remaining",
        response=response,
        body={"code": "credit_balance_exhausted", "type": "insufficient_quota"},
    )

    class FailingResponses:
        def parse(self, **_kwargs):
            raise failure

    client = SimpleNamespace(decisions=FakeDecisions(), responses=FailingResponses())
    with pytest.raises(SocialImportError) as error:
        import_social_caption(URL, client)

    assert error.value.code == "quota_exhausted"
    assert error.value.status_code == 503


@pytest.mark.parametrize("address", ["127.0.0.1", "10.1.2.3", "169.254.169.254", "::1", "fe80::1"])
def test_downloader_blocks_internal_destinations(address):
    with pytest.raises(OSError, match="blocked destination"):
        _public_destination((address, 443))


def test_downloader_checks_all_dns_results_and_pins_public_ip(monkeypatch):
    from app import social_metadata_worker as worker

    monkeypatch.setattr(worker.socket, "getaddrinfo", lambda *_args, **_kwargs: [
        (2, 1, 6, "", ("93.184.216.34", 443)),
        (2, 1, 6, "", ("10.1.2.3", 443)),
    ])
    with pytest.raises(OSError, match="blocked destination"):
        _public_destination(("example.com", 443))

    monkeypatch.setattr(worker.socket, "getaddrinfo", lambda *_args, **_kwargs: [
        (2, 1, 6, "", ("93.184.216.34", 443)),
    ])
    assert _public_destination(("example.com", 443)) == ("93.184.216.34", 443)


def test_downloader_socket_guard_blocks_secondary_requests():
    import socket

    original_connect = socket.socket.connect
    original_connect_ex = socket.socket.connect_ex
    try:
        _guard_sockets()
        with socket.socket() as connection:
            with pytest.raises(OSError, match="blocked destination"):
                connection.connect(("127.0.0.1", 80))
            with pytest.raises(OSError, match="blocked destination"):
                connection.connect_ex(("169.254.169.254", 80))
    finally:
        socket.socket.connect = original_connect
        socket.socket.connect_ex = original_connect_ex


@pytest.mark.parametrize(
    ("url", "description"),
    [
        ("https://www.instagram.com/share/reel/_69O6RoGd/", "Rice\n1 cup rice"),
        ("https://www.tiktok.com/@cook/video/1234567890123456789", "Rice\n1 cup rice"),
        ("https://www.youtube.com/watch?v=abcdefghijk", "Rice\n1 cup rice"),
    ],
)
def test_source_fixtures_preserve_url_without_tracking_query(monkeypatch, url, description):
    acquired = []

    def acquire(acquisition_url):
        acquired.append(acquisition_url)
        return {"description": description, "uploader": "Cook"}

    monkeypatch.setattr("app.social_import.acquire_metadata", acquire)
    client, _ = client_for(CaptionRecipeExtraction(
        recipe_count="one", title="Rice", ingredients=["1 cup rice"], instructions=[]
    ))

    result = import_social_caption(url + "&utm_source=share" if "?" in url else url + "?utm_source=share", client)

    assert result["ingredients"] == [{"text": "rice", "quantity": "1", "unit": "cup"}]
    assert acquired == [url]
