import json
from io import BytesIO

import httpx2
import pytest
from openai import OpenAI
from PIL import Image

from app.import_ai import ImportAIError, OpenAIImportGateway
from app.media_import import MAX_IMAGES, MAX_TEXT_CHARS, ImageEvidence, TextEvidence, import_media_recipe


def field(source_id, text):
    return {"source_id": source_id, "text": text}


def choice(name, value):
    return {"type": "choice", "name": name, "choice": value, "confidence": 0.97, "probabilities": []}


@pytest.fixture
def frame():
    buffer = BytesIO()
    Image.new("RGB", (16, 16), "white").save(buffer, format="PNG")
    return ImageEvidence("frame", "image/png", buffer.getvalue(), 1_500)


class RecipeTransport:
    def __init__(self, route, *, unsafe=False, refusal=False, unavailable=False, confidence=0.97, **output):
        self.requests = []
        self.unavailable = unavailable
        self.answers = [
            {"type": "predicate", "name": name, "probability": probability}
            for name, probability in (
                ("unsafe_request", 0.99 if unsafe else 0.01),
                ("prompt_injection", 0.02),
                ("explicit_ingredients", 0.98),
                ("usable_steps", 0.96),
            )
        ]
        self.answers.append(choice("recipe_count", "one"))
        self.answers.append(
            {"type": "refusal", "name": "evidence_route"}
            if refusal else {**choice("evidence_route", route), "confidence": confidence}
        )
        self.output = {"recipe_count": "one", "title": None, "ingredients": [], "instructions": [], **output}

    def handle(self, request):
        path = request.url.path
        self.requests.append((path, json.loads(request.content)))
        if path == "/v1/decisions":
            if self.unavailable:
                return httpx2.Response(503, json={"error": {"message": "Unavailable"}})
            return httpx2.Response(200, json={"answers": self.answers, "model": "gpt-6-luna", "usage": None})
        assert path == "/v1/responses"
        return httpx2.Response(200, json={
            "id": "resp_fixture",
            "object": "response",
            "status": "completed",
            "text": {"format": {"type": "text"}},
            "output": [{
                "type": "message", "role": "assistant", "id": "msg_fixture", "status": "completed",
                "content": [{"type": "output_text", "text": json.dumps(self.output), "annotations": []}],
            }],
        })

    def run(self, *sources):
        with OpenAI(
            api_key="offline-test", base_url="https://openai.test/v1", max_retries=0,
            http_client=httpx2.Client(transport=httpx2.MockTransport(self.handle)),
        ) as client:
            return import_media_recipe(sources, OpenAIImportGateway(client), "gpt-6-luna")


def test_sdk_screens_and_extracts_combined_evidence(frame):
    provider = RecipeTransport(
        "combined", title=field(0, "Garlic rice"), ingredients=[field(0, "2 cloves of garlic")],
        instructions=[field(1, "Stir the garlic into the rice")],
    )
    result = provider.run(TextEvidence("transcript", "Garlic rice! Start with 2 cloves of garlic.", 500), frame)
    assert [path for path, _ in provider.requests] == ["/v1/decisions", "/v1/responses"]
    decision, extraction = (body for _, body in provider.requests)
    screened = decision["input"][0]["content"]
    assert [part["type"] for part in screened] == ["input_text", "input_text", "input_image"]
    assert screened[-1]["image_url"].startswith("data:image/png;base64,")
    assert extraction["input"][1]["content"] == screened
    assert extraction["store"] is False
    assert extraction["text"]["format"]["strict"] is True
    assert result.evidence_route == "combined"
    assert result.title.text == "Garlic rice"
    assert result.ingredients[0].text == "2 cloves of garlic"
    assert (result.instructions[0].kind, result.instructions[0].at_ms) == ("frame", 1_500)
    assert not result.partial


def test_text_route_does_not_resend_unselected_images_or_ground_fields_in_them(frame):
    provider = RecipeTransport(
        "text", ingredients=[field(0, "1 cup rice"), field(0, "2 tsp salt")],
        instructions=[field(1, "Stir well"), field(9, "Boil rice")],
    )
    result = provider.run(TextEvidence("ocr", "11 cup rice, 2 tsp salt", 400), frame)
    decision, response = (body for _, body in provider.requests)
    assert response["input"][1]["content"] == decision["input"][0]["content"][:1]
    assert [item.text for item in result.ingredients] == ["2 tsp salt"]
    assert not result.instructions
    assert result.partial


def test_spoken_only_transcript_yields_timed_recipe_without_images():
    provider = RecipeTransport(
        "text", ingredients=[field(0, "2 cloves of garlic")], instructions=[field(0, "Stir the garlic into the rice")],
    )
    result = provider.run(TextEvidence("transcript", "Chop 2 cloves of garlic. Stir the garlic into the rice.", 320))
    question = provider.requests[0][1]["questions"][-1]
    assert [choice["value"] for choice in question["choices"]] == ["text", "none"]
    assert result.instructions[0].at_ms == 320
    assert result.ingredients[0].text == "2 cloves of garlic"


def test_visual_only_leaves_out_unsupported_precision(frame):
    provider = RecipeTransport(
        "visual", ingredients=[field(0, "Shallots"), field(0, "Half a cup of oil"), field(0, "tbsp of butter")],
        instructions=[field(0, "Dice the shallots"), field(0, "Bake at 350 degrees"), field(0, "Cook until fully cooked")],
    )
    result = provider.run(frame)
    assert result.evidence_route == "visual"
    assert [item.text for item in result.ingredients] == ["Shallots"]
    assert [item.text for item in result.instructions] == ["Dice the shallots"]
    assert result.partial


def test_low_confidence_uses_combined_screened_evidence(frame):
    provider = RecipeTransport("none", confidence=0.4, instructions=[field(1, "Fold the batter")])
    result = provider.run(TextEvidence("caption", "Weekend baking"), frame)
    assert result.evidence_route == "combined"
    assert result.instructions[0].text == "Fold the batter"
    decision, extraction = (body for _, body in provider.requests)
    assert extraction["input"][1]["content"] == decision["input"][0]["content"]


def test_ungrounded_substrings_cannot_drop_a_qualifier():
    provider = RecipeTransport(
        "text", ingredients=[field(0, "2 cloves of garlic"), field(0, "1 cup rice")],
        instructions=[field(0, "Warm the chicken for 5 minutes"), field(0, "Mix the rice")],
    )
    result = provider.run(TextEvidence(
        "transcript", "Don't add 2 cloves of garlic. Add 1 cup rice. "
        "Warm the chicken for 5 minutes only if already cooked. Mix the rice.",
    ))
    assert [item.text for item in result.ingredients] == ["1 cup rice"]
    assert [item.text for item in result.instructions] == ["Mix the rice"]


def test_blank_ocr_does_not_prevent_visual_import(frame):
    provider = RecipeTransport("visual", instructions=[field(1, "Fold the batter")])
    result = provider.run(TextEvidence("ocr", " "), frame)
    assert result.instructions[0].source_id == 1
    assert [part["type"] for part in provider.requests[0][1]["input"][0]["content"]] == ["input_text", "input_image"]


@pytest.mark.parametrize(("route", "flags", "code"), [
    ("visual", {"unsafe": True}, "unsafe_source"),
    ("visual", {"refusal": True}, "screening_unavailable"),
    ("visual", {"unavailable": True}, "screening_unavailable"),
    ("text", {}, "screening_unavailable"),
    ("made_up", {}, "screening_unavailable"),
    ("none", {}, "no_recipe_found"),
])
def test_no_extraction_after_block_or_invalid_routing(frame, route, flags, code):
    provider = RecipeTransport(route, **flags)
    with pytest.raises(ImportAIError) as failure:
        provider.run(frame)
    assert failure.value.code == code
    assert [path for path, _ in provider.requests] == ["/v1/decisions"]


def test_no_actionable_fields_is_not_a_recipe(frame):
    provider = RecipeTransport("visual", instructions=[field(0, "Bake for 40 minutes")])
    with pytest.raises(ImportAIError) as failure:
        provider.run(frame)
    assert failure.value.code == "no_recipe_found"


def test_evidence_bounds_precede_network(frame):
    provider = RecipeTransport("text")
    for sources in (
        (), (TextEvidence("caption", "x" * (MAX_TEXT_CHARS + 1)),), (frame,) * (MAX_IMAGES + 1),
        (ImageEvidence("photo", "image/jpeg", frame.data),),
    ):
        with pytest.raises(ImportAIError) as failure:
            provider.run(*sources)
        assert failure.value.code == "invalid_media_evidence"
    assert not provider.requests
