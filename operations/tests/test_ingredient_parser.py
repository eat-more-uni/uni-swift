from app.ingredient_parser import parse_ingredient


def test_parses_quantity_and_unit() -> None:
    assert parse_ingredient("2 tbsp olive oil") == {
        "text": "olive oil",
        "quantity": "2",
        "unit": "tbsp",
    }


def test_parses_mixed_unicode_fraction() -> None:
    assert parse_ingredient("1 ½ cups flour") == {
        "text": "flour",
        "quantity": "1 ½",
        "unit": "cup",
    }


def test_parses_fraction_without_whole_number() -> None:
    assert parse_ingredient("½ teaspoon salt") == {
        "text": "salt",
        "quantity": "½",
        "unit": "tsp",
    }


def test_parses_count_without_unit() -> None:
    assert parse_ingredient("2 chicken legs") == {
        "text": "chicken legs",
        "quantity": "2",
    }


def test_parses_quantity_range() -> None:
    assert parse_ingredient("2–3 cloves garlic") == {
        "text": "garlic",
        "quantity": "2–3",
        "unit": "clove",
    }


def test_preserves_ingredient_without_quantity() -> None:
    assert parse_ingredient("Salt to taste") == {"text": "Salt to taste"}


def test_preserves_package_expression() -> None:
    assert parse_ingredient("1 (14 oz) can tomatoes") == {
        "text": "1 (14 oz) can tomatoes"
    }


def test_preserves_malformed_fraction() -> None:
    assert parse_ingredient("1//2 cup flour") == {"text": "1//2 cup flour"}


def test_parses_decimal_below_one() -> None:
    assert parse_ingredient("0.5 cup milk") == {
        "text": "milk",
        "quantity": "0.5",
        "unit": "cup",
    }


def test_keeps_unit_modifier_with_amount() -> None:
    assert parse_ingredient("6 heaped cups wombok cabbage, finely shredded") == {
        "text": "wombok cabbage, finely shredded",
        "quantity": "6",
        "unit": "heaped cups",
    }
