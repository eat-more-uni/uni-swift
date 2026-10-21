import re
from typing import TypedDict


class ParsedIngredient(TypedDict, total=False):
    text: str
    quantity: str
    unit: str


UNIT_ALIASES = {
    "bunch": "bunch",
    "bunches": "bunch",
    "can": "can",
    "cans": "can",
    "clove": "clove",
    "cloves": "clove",
    "cup": "cup",
    "cups": "cup",
    "dash": "dash",
    "dashes": "dash",
    "g": "g",
    "gram": "g",
    "grams": "g",
    "head": "head",
    "heads": "head",
    "kg": "kg",
    "kilogram": "kg",
    "kilograms": "kg",
    "l": "l",
    "liter": "l",
    "liters": "l",
    "litre": "l",
    "litres": "l",
    "lb": "lb",
    "lbs": "lb",
    "milliliter": "ml",
    "milliliters": "ml",
    "millilitre": "ml",
    "millilitres": "ml",
    "ml": "ml",
    "ounce": "oz",
    "ounces": "oz",
    "oz": "oz",
    "package": "package",
    "packages": "package",
    "piece": "piece",
    "pieces": "piece",
    "pinch": "pinch",
    "pinches": "pinch",
    "portion": "portion",
    "portions": "portion",
    "pound": "lb",
    "pounds": "lb",
    "slice": "slice",
    "slices": "slice",
    "sprig": "sprig",
    "sprigs": "sprig",
    "stalk": "stalk",
    "stalks": "stalk",
    "tablespoon": "tbsp",
    "tablespoons": "tbsp",
    "tbsp": "tbsp",
    "teaspoon": "tsp",
    "teaspoons": "tsp",
    "tsp": "tsp",
}

_UNICODE_FRACTIONS = "¼½¾⅐⅑⅒⅓⅔⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞"
_NUMBER = (
    rf"(?:\d+\s+\d+/\d+|\d+\s*[{_UNICODE_FRACTIONS}]|"
    rf"\d+/\d+|\d+(?:\.\d+)?|[{_UNICODE_FRACTIONS}])"
)
_QUANTITY = re.compile(
    rf"^(?P<quantity>{_NUMBER}(?:\s*(?:-|–|—|to)\s*{_NUMBER})?)\s+"
    rf"(?P<remainder>.+)$",
    re.IGNORECASE,
)
_UNIT = re.compile(r"^(?P<unit>[A-Za-z]+)\.?(?:\s+)(?P<remainder>.+)$")
_MODIFIED_UNIT = re.compile(
    r"^(?P<modifier>heaped|level|packed|rounded|scant)\s+"
    r"(?P<unit>[A-Za-z]+)\s+(?P<remainder>.+)$",
    re.IGNORECASE,
)


def parse_ingredient(value: str) -> ParsedIngredient:
    original = " ".join(value.split())
    quantity_match = _QUANTITY.match(original)
    if quantity_match is None:
        return {"text": original}

    quantity = quantity_match.group("quantity")
    if any(int(denominator) == 0 for denominator in re.findall(r"\d+/(\d+)", quantity)):
        return {"text": original}

    remainder = quantity_match.group("remainder")
    if remainder.startswith(("(", "[", ",")):
        return {"text": original}

    result: ParsedIngredient = {
        "text": remainder,
        "quantity": quantity,
    }
    modified_unit_match = _MODIFIED_UNIT.match(remainder)
    if modified_unit_match and modified_unit_match.group("unit").lower() in UNIT_ALIASES:
        result["text"] = modified_unit_match.group("remainder")
        result["unit"] = (
            f'{modified_unit_match.group("modifier")} {modified_unit_match.group("unit")}'
        )
        return result
    unit_match = _UNIT.match(remainder)
    if unit_match is None:
        return result

    unit = UNIT_ALIASES.get(unit_match.group("unit").lower())
    if unit is not None:
        result["text"] = unit_match.group("remainder")
        result["unit"] = unit
    return result
