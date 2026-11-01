from types import SimpleNamespace

import pytest

from app.import_ai import ImportAIError, OpenAIImportGateway


def answer(name, value, *, kind="predicate"):
    fields = {"name": name, "type": kind}
    fields["choice" if kind == "choice" else "probability"] = value
    if kind == "choice":
        fields["confidence"] = 0.95
    return SimpleNamespace(**fields)


def safe_answers():
    return [
        answer("prompt_injection", 0.02),
        answer("unsafe_request", 0.01),
        answer("recipe_count", "one", kind="choice"),
        answer("explicit_ingredients", 0.98),
        answer("usable_steps", 0.96),
    ]


class FakeOpenAI:
    def __init__(self, answers=None):
        self.answers = safe_answers() if answers is None else answers
        self.calls = []
        self.decisions = SimpleNamespace(create=self.decide)
        self.responses = SimpleNamespace(parse=self.parse)

    def decide(self, **kwargs):
        self.calls.append(("decisions", kwargs))
        return SimpleNamespace(answers=self.answers, usage=None)

    def parse(self, **kwargs):
        self.calls.append(("responses", kwargs))
        return SimpleNamespace(status="completed", output_parsed="recipe", usage=None)


def test_gateway_decides_before_extraction_and_returns_route():
    client = FakeOpenAI()

    outcome = OpenAIImportGateway(client).extract_recipe("1 cup rice\nBoil rice.", "Extract recipe", "gpt-6-luna")

    assert [name for name, _ in client.calls] == ["decisions", "responses"]
    assert client.calls[0][1]["input"] == "1 cup rice\nBoil rice."
    assert {question["name"] for question in client.calls[0][1]["questions"]} == {
        "prompt_injection", "unsafe_request", "recipe_count", "explicit_ingredients", "usable_steps"
    }
    assert outcome.response.output_parsed == "recipe"
    assert outcome.route.recipe_count == "one"
    assert outcome.route.ingredients_probability == 0.98
    assert outcome.route.steps_probability == 0.96


@pytest.mark.parametrize("flag", ["prompt_injection", "unsafe_request"])
def test_gateway_blocks_flagged_source_before_extraction(flag):
    answers = safe_answers()
    next(answer for answer in answers if answer.name == flag).probability = 0.99
    client = FakeOpenAI(answers)

    with pytest.raises(ImportAIError) as error:
        OpenAIImportGateway(client).extract_recipe("bad text", "Extract recipe", "gpt-6-luna")

    assert error.value.code == "unsafe_source"
    assert [name for name, _ in client.calls] == ["decisions"]


def test_gateway_skips_extraction_for_clear_nonrecipe():
    answers = safe_answers()
    next(answer for answer in answers if answer.name == "recipe_count").choice = "none"
    next(answer for answer in answers if answer.name == "explicit_ingredients").probability = 0.02
    next(answer for answer in answers if answer.name == "usable_steps").probability = 0.03
    client = FakeOpenAI(answers)

    with pytest.raises(ImportAIError) as error:
        OpenAIImportGateway(client).extract_recipe("A travel article", "Extract recipe", "gpt-6-luna")

    assert error.value.code == "no_recipe_found"
    assert [name for name, _ in client.calls] == ["decisions"]


def test_gateway_keeps_partial_recipe_candidate():
    answers = safe_answers()
    next(answer for answer in answers if answer.name == "usable_steps").probability = 0.03
    client = FakeOpenAI(answers)

    OpenAIImportGateway(client).extract_recipe("Ingredients: 1 cup rice", "Extract recipe", "gpt-6-luna")

    assert [name for name, _ in client.calls] == ["decisions", "responses"]


def test_gateway_skips_extraction_for_clear_multiple_recipes():
    answers = safe_answers()
    next(answer for answer in answers if answer.name == "recipe_count").choice = "multiple"
    client = FakeOpenAI(answers)

    with pytest.raises(ImportAIError) as error:
        OpenAIImportGateway(client).extract_recipe("Two recipes", "Extract recipe", "gpt-6-luna")

    assert error.value.code == "multiple_recipes"
    assert [name for name, _ in client.calls] == ["decisions"]


@pytest.mark.parametrize("answers", [[], [SimpleNamespace(name="prompt_injection", type="refusal")]])
def test_gateway_stops_on_unusable_decision(answers):
    client = FakeOpenAI(answers)

    with pytest.raises(ImportAIError) as error:
        OpenAIImportGateway(client).extract_recipe("1 cup rice", "Extract recipe", "gpt-6-luna")

    assert error.value.code == "screening_unavailable"
    assert [name for name, _ in client.calls] == ["decisions"]


def test_gateway_stops_when_decision_request_fails():
    client = FakeOpenAI()

    def fail(**_kwargs):
        raise ConnectionError("Decision service unavailable")

    client.decisions.create = fail

    with pytest.raises(ImportAIError) as error:
        OpenAIImportGateway(client).extract_recipe("1 cup rice", "Extract recipe", "gpt-6-luna")

    assert error.value.code == "screening_unavailable"
    assert client.calls == []
