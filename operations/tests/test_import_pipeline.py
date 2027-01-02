import ast
import re
from pathlib import Path
from types import SimpleNamespace

import pytest

from app import social_import
from app.reel_import import ReelImportError, import_reel
from app.social_import import SocialImportError, import_post_caption
from app.social_post import CaptionImportError, caption_source
from test_reel_import import (
    FULL_CAPTION,
    FakeClient,
    URL,
    caption_extraction,
    media_extraction,
    request,
)
from test_social_import import CAPTION, client_for

POST_URL = "https://www.instagram.com/reel/AbCd12345/"
APP = Path(__file__).resolve().parents[1] / "app"
API_CLIENT = Path(__file__).resolve().parents[2] / "Uni/Uni/APIClient.swift"
PREDICATES = ("prompt_injection", "unsafe_request")


def predicate(name, probability):
    return SimpleNamespace(name=name, type="predicate", probability=probability)


def allowing_answers():
    return [
        predicate("prompt_injection", 0.01),
        predicate("unsafe_request", 0.01),
        SimpleNamespace(name="recipe_count", type="choice", choice="one", confidence=0.95),
        predicate("explicit_ingredients", 0.95),
        predicate("usable_steps", 0.95),
    ]


def with_answers(answers):
    def decide(**_kwargs):
        return SimpleNamespace(answers=answers, usage=None)

    return decide


def unavailable(**_kwargs):
    raise ConnectionError("decisions unavailable")


def caption_client(decide=None):
    client, responses = client_for(
        social_import.CaptionRecipeExtraction(
            recipe_count="one", title="Toast", ingredients=["2 cups flour"], instructions=["Bake for 10 minutes."],
        )
    )
    if decide is not None:
        client.decisions.create = decide
    return client, responses


def serve_caption(monkeypatch, caption=CAPTION, events=None):
    def acquire(_url):
        if events is not None:
            events.append("caption_fetch")
        return {"description": caption}

    monkeypatch.setattr(social_import, "acquire_metadata", acquire)


def run_caption_import(client):
    return import_post_caption(caption_source(POST_URL), lambda: client)


def test_caption_is_fetched_then_screened_then_extracted(monkeypatch):
    events = []
    serve_caption(monkeypatch, events=events)
    client, responses = caption_client()
    decide, parse = client.decisions.create, responses.parse
    client.decisions.create = lambda **kwargs: (events.append("decision"), decide(**kwargs))[1]
    responses.parse = lambda **kwargs: (events.append("extraction"), parse(**kwargs))[1]

    result = run_caption_import(client)

    assert events == ["caption_fetch", "decision", "extraction"]
    assert result["source_url"] == POST_URL


@pytest.mark.parametrize(
    ("decide", "code"),
    [
        (with_answers([predicate("prompt_injection", 0.99), *allowing_answers()[1:]]), "unsafe_source"),
        (with_answers([allowing_answers()[0], predicate("unsafe_request", 0.99), *allowing_answers()[2:]]), "unsafe_source"),
        (with_answers(None), "screening_unavailable"),
        (with_answers([]), "screening_unavailable"),
        (with_answers([SimpleNamespace(name="prompt_injection", type="refusal")]), "screening_unavailable"),
        (
            with_answers([predicate("prompt_injection", 2.0), *allowing_answers()[1:]]),
            "screening_unavailable",
        ),
        (unavailable, "screening_unavailable"),
    ],
    ids=["injection", "unsafe", "missing", "empty", "refused", "malformed", "unavailable"],
)
def test_caption_screening_failure_never_extracts(monkeypatch, decide, code):
    serve_caption(monkeypatch)
    client, responses = caption_client(decide)

    with pytest.raises(SocialImportError) as error:
        run_caption_import(client)

    assert error.value.code == code
    assert responses.calls == []


def test_missing_screening_client_never_extracts(monkeypatch):
    serve_caption(monkeypatch)

    with pytest.raises(SocialImportError) as error:
        import_post_caption(caption_source(POST_URL), lambda: None)

    assert error.value.code == "screening_unavailable"


def test_missing_caption_never_reaches_screening(monkeypatch):
    serve_caption(monkeypatch, caption="")
    client, responses = caption_client()

    with pytest.raises(CaptionImportError) as error:
        run_caption_import(client)

    assert error.value.code == "no_recipe_found"
    assert client.decisions.calls == [] and responses.calls == []


def test_unavailable_post_never_reaches_screening(monkeypatch):
    def fail(_url):
        raise SocialImportError("post_unavailable", "unavailable")

    monkeypatch.setattr(social_import, "acquire_metadata", fail)
    client, responses = caption_client()

    with pytest.raises(SocialImportError) as error:
        run_caption_import(client)

    assert error.value.code == "post_unavailable"
    assert client.decisions.calls == [] and responses.calls == []


def test_media_fallback_is_screened_again_before_extraction() -> None:
    client = FakeClient(
        caption_extraction=social_import.CaptionRecipeExtraction(
            recipe_count="none", title=None, ingredients=[], instructions=[], notes=[]),
        media_extraction=media_extraction(),
    )

    result = import_reel(request(caption="Yum #food"), lambda: client)

    assert len(client.decision_inputs) == 2
    assert isinstance(client.decision_inputs[1]["input"], list)
    assert result["title"] == "Flatbread"


def test_media_fallback_screening_denial_never_extracts_media() -> None:
    client = FakeClient(
        caption_extraction=social_import.CaptionRecipeExtraction(
            recipe_count="none", title=None, ingredients=[], instructions=[], notes=[]),
        media_extraction=media_extraction(),
    )
    caption_decide = client._decide

    def decide(**kwargs):
        if isinstance(kwargs["input"], list):
            return SimpleNamespace(
                answers=[predicate("prompt_injection", 0.99), *allowing_answers()[1:],
                         SimpleNamespace(name="evidence_route", type="choice", choice="combined", confidence=0.95)],
                usage=None,
            )
        return caption_decide(**kwargs)

    client.decisions = SimpleNamespace(create=decide)

    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption="Yum #food"), lambda: client)

    assert error.value.code == "unsafe_source"
    assert [call["text_format"].__name__ for call in client.parses] == ["CaptionRecipeExtraction"]


@pytest.mark.parametrize("answers", [None, [], [SimpleNamespace(name="prompt_injection", type="refusal")]])
def test_media_fallback_malformed_screening_never_extracts_media(answers) -> None:
    client = FakeClient(media_extraction=media_extraction())
    client.decisions = SimpleNamespace(create=with_answers(answers))

    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption=""), lambda: client)

    assert error.value.code == "screening_unavailable"
    assert client.parses == []


def test_media_fallback_unavailable_screening_never_extracts_media() -> None:
    client = FakeClient(media_extraction=media_extraction())
    client.decisions = SimpleNamespace(create=unavailable)

    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption=""), lambda: client)

    assert error.value.code == "screening_unavailable"
    assert client.parses == []


def test_media_fallback_without_screening_client_never_extracts() -> None:
    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption=FULL_CAPTION), lambda: None)

    assert error.value.code == "screening_unavailable"


def test_caption_denial_from_phone_never_falls_through_to_media() -> None:
    client = FakeClient(caption_extraction=caption_extraction(), media_extraction=media_extraction())
    client.decisions = SimpleNamespace(
        create=with_answers([predicate("prompt_injection", 0.99), *allowing_answers()[1:]])
    )

    with pytest.raises(ReelImportError) as error:
        import_reel(request(caption=FULL_CAPTION), lambda: client)

    assert error.value.code == "unsafe_source"
    assert client.parses == [] and client.transcriptions == []


def swift_text_import_codes():
    source = API_CLIENT.read_text()
    block = re.search(r"var pointsToTextImport: Bool \{(.*?)\}", source, re.S).group(1)
    return set(re.findall(r'"([a-z_]+)"', block))


def test_import_text_copy_matches_a_button_the_app_shows(monkeypatch):
    serve_caption(monkeypatch, caption="Just vibes")
    codes = set()

    def capture(action):
        try:
            action()
        except Exception as error:
            if "Import text" in getattr(error, "message", ""):
                codes.add(error.code)

    none = social_import.CaptionRecipeExtraction(recipe_count="none", title=None, ingredients=[], instructions=[], notes=[])
    multiple = social_import.CaptionRecipeExtraction(recipe_count="multiple", title=None, ingredients=[], instructions=[], notes=[])
    for extraction in (none, multiple, None):
        client, _ = client_for(extraction)
        capture(lambda: run_caption_import(client))
    serve_caption(monkeypatch, caption="")
    client, _ = client_for(None)
    capture(lambda: run_caption_import(client))

    assert {"no_recipe_found", "extraction_failed", "multiple_recipes"} <= codes
    assert codes <= swift_text_import_codes()
    assert {"post_unavailable", "social_unavailable", "site_blocked"} <= swift_text_import_codes()


def raised_messages(path):
    for node in ast.walk(ast.parse(path.read_text())):
        if (
            isinstance(node, ast.Call)
            and isinstance(node.func, ast.Name)
            and node.func.id.endswith("Error")
            and len(node.args) >= 2
            and all(isinstance(argument, ast.Constant) and isinstance(argument.value, str) for argument in node.args[:2])
        ):
            yield node.args[0].value, node.args[1].value


def test_every_import_text_message_uses_a_code_with_that_button():
    pointing = {code for path in APP.glob("*.py") for code, message in raised_messages(path) if "Import text" in message}

    assert {"post_unavailable", "social_unavailable", "no_recipe_found"} <= pointing
    assert pointing <= swift_text_import_codes()


@pytest.mark.parametrize("module", ["imports.py", "social_import.py"])
def test_every_link_failure_with_an_import_text_button_names_only_that_button(module):
    messages = [message for code, message in raised_messages(APP / module) if code in swift_text_import_codes()]

    assert messages
    for message in messages:
        assert "Import text" in message
        assert "Try again" not in message and "Create manually" not in message
