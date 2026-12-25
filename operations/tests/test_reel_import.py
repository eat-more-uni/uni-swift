import asyncio
import base64
import json
from types import SimpleNamespace

import pytest
from httpx import ASGITransport, AsyncClient

import app.imports as imports
from app.deps import current_user
from app.main import app
from app.reel_import import (
    MAX_BODY_BYTES,
    MAX_FRAME_BYTES,
    ReelImportError,
    ReelRecipeExtraction,
    ReelRequest,
    import_reel,
)
from app.text_evidence import CaptionRecipeExtraction

URL = "https://www.instagram.com/reel/AbCd12345/"
JPEG = b"\xff\xd8\xff" + b"0" * 100
FULL_CAPTION = "Toast\n2 cups flour\n1 tsp salt\nMix flour and salt.\nBake for 10 minutes."


def encoded(data: bytes) -> str:
    return base64.b64encode(data).decode()


class FakeClient:
    def __init__(self, caption_extraction=None, media_extraction=None, route="combined"):
        self.caption_extraction = caption_extraction
        self.media_extraction = media_extraction
        self.route = route
        self.transcriptions = []
        self.parses = []
        self.decision_inputs = []
        self.decisions = SimpleNamespace(create=self._decide)
        self.responses = SimpleNamespace(parse=self._parse)
        self.audio = SimpleNamespace(transcriptions=SimpleNamespace(create=self._transcribe))

    def _decide(self, **kwargs):
        self.decision_inputs.append(kwargs)
        answers = [
            SimpleNamespace(name="prompt_injection", type="predicate", probability=0.01),
            SimpleNamespace(name="unsafe_request", type="predicate", probability=0.01),
            SimpleNamespace(name="recipe_count", type="choice", choice="one", confidence=0.95),
            SimpleNamespace(name="explicit_ingredients", type="predicate", probability=0.95),
            SimpleNamespace(name="usable_steps", type="predicate", probability=0.95),
        ]
        if any(q["name"] == "evidence_route" for q in kwargs["questions"]):
            answers.append(SimpleNamespace(name="evidence_route", type="choice", choice=self.route, confidence=0.95))
        return SimpleNamespace(answers=answers, usage=None)

    def _parse(self, **kwargs):
        self.parses.append(kwargs)
        parsed = self.media_extraction if kwargs["text_format"] is ReelRecipeExtraction else self.caption_extraction
        return SimpleNamespace(output_parsed=parsed, status="completed", usage=None)

    def _transcribe(self, **kwargs):
        self.transcriptions.append(kwargs)
        return SimpleNamespace(text="Add two cups of flour and bake.")


def caption_extraction():
    return CaptionRecipeExtraction(
        recipe_count="one", title="Toast", ingredients=["2 cups flour", "1 tsp salt"],
        instructions=["Mix flour and salt.", "Bake for 10 minutes."], notes=[],
    )


def media_extraction():
    return ReelRecipeExtraction(
        recipe_count="one", title="Flatbread", servings="4",
        components=[{"name": None, "ingredients": [
            {"quantity": "2", "unit": "cups", "name": "flour"},
            {"quantity": None, "unit": None, "name": "salt"},
        ]}],
        steps=["Mix.", "Bake."],
    )


def request(**overrides):
    values = {"source_url": URL, "caption": "", "audio_base64": encoded(b"audio"),
              "audio_seconds": 30.0, "frames_base64": [encoded(JPEG)] * 3}
    values.update(overrides)
    return ReelRequest(**values)


def test_sufficient_caption_skips_transcription_and_frames() -> None:
    client = FakeClient(caption_extraction=caption_extraction())

    result = import_reel(request(caption=FULL_CAPTION), lambda: client)

    assert result["source_url"] == URL
    assert result["title"] == "Toast"
    assert client.transcriptions == []
    assert [call["text_format"] for call in client.parses] == [CaptionRecipeExtraction]


def test_insufficient_caption_transcribes_and_sends_frames_with_transcript() -> None:
    client = FakeClient(
        caption_extraction=CaptionRecipeExtraction(
            recipe_count="none", title=None, ingredients=[], instructions=[], notes=[]),
        media_extraction=media_extraction(),
    )

    result = import_reel(request(caption="Yum #food"), lambda: client)

    assert client.transcriptions[0]["model"] == "gpt-transcribe"
    parts = client.parses[-1]["input"][1]["content"]
    assert sum(part["type"] == "input_image" for part in parts) == 3
    assert any("Spoken transcript" in part.get("text", "") for part in parts)
    assert result["source_url"] == URL and result["source_name"] == "Instagram"
    assert result["ingredients"] == [{"text": "flour", "quantity": "2", "unit": "cups"}, {"text": "salt"}]
    assert result["instructions"] == ["Mix.", "Bake."]
    assert result["notes"] == "Serves 4"


def test_media_is_required_when_caption_is_insufficient() -> None:
    client = FakeClient(caption_extraction=caption_extraction())
    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption="", audio_base64=None, audio_seconds=None, frames_base64=[]), lambda: client)
    assert error.value.code == "media_required"
    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption="", frames_base64=[]), lambda: client)
    assert error.value.code == "media_required"


def test_server_setting_turns_media_off(monkeypatch) -> None:
    monkeypatch.setenv("REEL_MEDIA_IMPORT_ENABLED", "0")
    with pytest.raises(ReelImportError) as error:
        import_reel(request(), lambda: FakeClient())
    assert (error.value.code, error.value.status_code) == ("reel_media_disabled", 503)


@pytest.mark.parametrize(("overrides", "code"), [
    ({"audio_seconds": 181.0}, "too_long"),
    ({"audio_seconds": None}, "too_long"),
    ({"audio_base64": encoded(b"a" * 4_000_001)}, "too_large"),
    ({"frames_base64": [encoded(JPEG + b"0" * MAX_FRAME_BYTES)]}, "too_large"),
    ({"frames_base64": [encoded(b"not a jpeg")]}, "invalid_media"),
    ({"frames_base64": ["!!!"]}, "invalid_media"),
    ({"source_url": "https://example.com/reel/AbCd12345/"}, "unsupported_social_link"),
])
def test_server_enforces_limits(overrides, code) -> None:
    with pytest.raises(ReelImportError) as error:
        import_reel(request(**overrides), lambda: FakeClient())
    assert error.value.code == code


def test_too_many_frames_rejected_by_schema() -> None:
    with pytest.raises(ValueError):
        request(frames_base64=[encoded(JPEG)] * 61)


def post(body: bytes, headers: dict[str, str] | None = None):
    app.dependency_overrides[current_user] = lambda: (object(), "reel-user")

    async def send():
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            return await client.post("/v1/import/reel", content=body, headers=headers or {})

    try:
        return asyncio.run(send())
    finally:
        app.dependency_overrides.clear()


def test_route_returns_recipe_and_rate_limits(monkeypatch) -> None:
    client = FakeClient(caption_extraction=caption_extraction())
    monkeypatch.setattr(imports, "_reel_model_client", lambda: client)
    monkeypatch.setattr(imports, "reel_limiter", imports.RateLimiter(limit=2, window_seconds=600))
    body = json.dumps({"source_url": URL, "caption": FULL_CAPTION}).encode()

    assert post(body).status_code == 200
    assert post(body).status_code == 200
    assert post(body).status_code == 429


def test_route_rejects_oversized_body(monkeypatch) -> None:
    monkeypatch.setattr(imports, "reel_limiter", imports.RateLimiter())
    response = post(b"x" * (MAX_BODY_BYTES + 1))
    assert response.status_code == 413


def test_route_rejects_malformed_body(monkeypatch) -> None:
    monkeypatch.setattr(imports, "reel_limiter", imports.RateLimiter())
    assert post(b"{").status_code == 422


THUMBNAIL = "https://scontent.cdninstagram.com/v/t51/thumb.jpg"


def test_reel_with_thumbnail_returns_image_url_from_media_path() -> None:
    client = FakeClient(
        caption_extraction=CaptionRecipeExtraction(
            recipe_count="none", title=None, ingredients=[], instructions=[], notes=[]),
        media_extraction=media_extraction(),
    )

    result = import_reel(request(caption="Yum #food", image_url=THUMBNAIL), lambda: client)

    assert result["image_url"] == THUMBNAIL
    assert "missing_image" not in result["warnings"]


def test_caption_only_path_keeps_thumbnail() -> None:
    client = FakeClient(caption_extraction=caption_extraction())

    result = import_reel(request(caption=FULL_CAPTION, image_url=THUMBNAIL), lambda: client)

    assert result["image_url"] == THUMBNAIL
    assert "missing_image" not in result["warnings"]


def test_reel_without_thumbnail_warns_missing_image() -> None:
    client = FakeClient(
        caption_extraction=CaptionRecipeExtraction(
            recipe_count="none", title=None, ingredients=[], instructions=[], notes=[]),
        media_extraction=media_extraction(),
    )

    result = import_reel(request(caption="Yum #food"), lambda: client)

    assert "image_url" not in result
    assert "missing_image" in result["warnings"]


def test_unsafe_thumbnail_url_is_dropped() -> None:
    client = FakeClient(caption_extraction=caption_extraction())

    result = import_reel(request(caption=FULL_CAPTION, image_url="http://127.0.0.1/a.jpg"), lambda: client)

    assert "image_url" not in result
    assert "missing_image" in result["warnings"]
