import pytest

from app.annotation_parser import IngredientMatch, TimerMatch, parse_duration, parse_instruction

FLOUR = "flour-id"
SALT = "salt-id"
OIL = "oil-id"
OLIVE_OIL = "olive-oil-id"
BUTTER = "butter-id"


def ingredients_in(text: str, *ingredients: tuple[str, str], existing: list[tuple[int, int]] | None = None) -> list[tuple[str, str]]:
    return [
        (match.surface_text, match.ingredient_id)
        for match in parse_instruction(text, list(ingredients), existing or [])
        if isinstance(match, IngredientMatch)
    ]


def timers_in(text: str, existing: list[tuple[int, int]] | None = None) -> list[tuple[str, int, int]]:
    return [
        (match.surface_text, match.minimum_seconds, match.maximum_seconds)
        for match in parse_instruction(text, [], existing or [])
        if isinstance(match, TimerMatch)
    ]


# Ingredients


def test_matches_an_ingredient_name() -> None:
    assert ingredients_in("Add salt.", (SALT, "salt")) == [("salt", SALT)]


def test_matches_regardless_of_case_and_keeps_the_instruction_text() -> None:
    assert ingredients_in("Butter the pan.", (BUTTER, "butter")) == [("Butter", BUTTER)]


def test_rejects_a_match_inside_a_longer_word() -> None:
    assert ingredients_in("Use salted butter.", (SALT, "salt")) == []


def test_trims_the_ingredient_name() -> None:
    assert ingredients_in("Add salt.", (SALT, "  salt ")) == [("salt", SALT)]


def test_ignores_a_blank_ingredient_name() -> None:
    assert ingredients_in("Add salt.", (SALT, "  ")) == []


def test_longest_ingredient_wins() -> None:
    assert ingredients_in("Heat the olive oil.", (OIL, "oil"), (OLIVE_OIL, "olive oil")) == [
        ("olive oil", OLIVE_OIL)
    ]


def test_shorter_ingredient_still_matches_elsewhere() -> None:
    found = ingredients_in("Heat the olive oil, then more oil.", (OIL, "oil"), (OLIVE_OIL, "olive oil"))

    assert found == [("olive oil", OLIVE_OIL), ("oil", OIL)]


def test_skips_ingredients_that_share_a_name() -> None:
    assert ingredients_in("Melt the butter.", (BUTTER, "butter"), ("other-butter", "Butter ")) == []


def test_finds_every_occurrence() -> None:
    assert ingredients_in("Salt, rest, salt again.", (SALT, "salt")) == [("Salt", SALT), ("salt", SALT)]


def test_existing_annotation_blocks_an_overlapping_match() -> None:
    assert ingredients_in("Add salt and flour.", (SALT, "salt"), (FLOUR, "flour"), existing=[(4, 2)]) == [
        ("flour", FLOUR)
    ]


def test_existing_annotation_that_only_touches_does_not_block() -> None:
    assert ingredients_in("Add salt.", (SALT, "salt"), existing=[(0, 4)]) == [("salt", SALT)]


def test_offsets_count_utf16_after_an_emoji() -> None:
    [match] = parse_instruction("🥣 Add jalapeño.", [("pepper-id", "jalapeño")], [])

    assert (match.start_utf16, match.length_utf16, match.surface_text) == (7, 8, "jalapeño")


def test_does_not_stem_or_singularize() -> None:
    assert ingredients_in("Crack the eggs.", ("egg-id", "egg")) == []


# Timers


@pytest.mark.parametrize(
    ("text", "seconds"),
    [
        ("Rest 30 seconds.", 30),
        ("Rest 1 second.", 1),
        ("Rest 30 sec.", 30),
        ("Rest 30 secs.", 30),
        ("Rest 30s.", 30),
        ("Rest 10 minutes.", 600),
        ("Rest 1 minute.", 60),
        ("Rest 10 min.", 600),
        ("Rest 10 mins.", 600),
        ("Rest 10m.", 600),
        ("Rest 2 hours.", 7200),
        ("Rest 1 hour.", 3600),
        ("Rest 2 hr.", 7200),
        ("Rest 2 hrs.", 7200),
        ("Rest 2h.", 7200),
        ("Rest 1.5 hours.", 5400),
        ("Rest 10 Minutes.", 600),
    ],
)
def test_reads_a_fixed_duration_in_every_unit_form(text: str, seconds: int) -> None:
    [(_, minimum, maximum)] = timers_in(text)

    assert (minimum, maximum) == (seconds, seconds)


@pytest.mark.parametrize(
    "text",
    ["Bake 5-10 minutes.", "Bake 5 - 10 minutes.", "Bake 5–10 minutes.", "Bake 5 to 10 minutes."],
)
def test_reads_a_duration_range(text: str) -> None:
    [(surface, minimum, maximum)] = timers_in(text)

    assert (minimum, maximum) == (300, 600)
    assert surface == text[5:-1]


@pytest.mark.parametrize(
    "text",
    [
        "Rest 0 minutes.",
        "Rest 10-5 minutes.",
        "Rest 1.5 seconds.",
        "Rest ten minutes.",
        "Rest until golden.",
        "Rest 10 minutesish.",
        "Rest -5 minutes.",
    ],
)
def test_ignores_text_that_is_not_a_whole_second_duration(text: str) -> None:
    assert timers_in(text) == []


def test_ignores_a_mixed_unit_duration() -> None:
    assert timers_in("Braise 1 hour 30 minutes.") == []


def test_finds_timers_left_to_right() -> None:
    assert [surface for surface, _, _ in timers_in("Boil 5 minutes, then simmer 20 minutes.")] == [
        "5 minutes",
        "20 minutes",
    ]


def test_ingredient_wins_over_an_overlapping_timer() -> None:
    found = parse_instruction("Add 2 m salt.", [("m-salt", "m salt")], [])

    assert [match.surface_text for match in found] == ["m salt"]


def test_existing_annotation_blocks_a_timer() -> None:
    assert timers_in("Rest 10 minutes.", existing=[(5, 10)]) == []


def test_results_are_sorted_by_range() -> None:
    found = parse_instruction("Rest 10 minutes, then add salt.", [(SALT, "salt")], [])

    assert [match.surface_text for match in found] == ["10 minutes", "salt"]


# A selection the cook timer-annotates


def test_parses_a_selected_duration() -> None:
    assert parse_duration("5 to 10 minutes") == (300, 600)


def test_selected_text_must_be_only_a_duration() -> None:
    assert parse_duration("about 10 minutes") is None
