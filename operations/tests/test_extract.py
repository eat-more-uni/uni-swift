from pathlib import Path

import pytest

from app.extract import NoRecipeFound, extract_recipe


FIXTURES = Path(__file__).parent / "fixtures"


def test_extracts_graph_recipe_in_source_order() -> None:
    html = (FIXTURES / "recipe_graph.html").read_text()

    result = extract_recipe(html, "https://example.com/recipe")

    assert result == {
        "source_url": "https://example.com/recipe",
        "source_name": "Example Kitchen",
        "title": "Chocolate Chip Cookies",
        "ingredients": [
            {"text": "flour", "quantity": "2", "unit": "cup"},
            {"text": "salt", "quantity": "1", "unit": "tsp"},
        ],
        "instructions": [
            "Preheat oven to 350F.",
            "Mix dry ingredients.",
            "Bake until golden.",
        ],
        "image_url": "https://example.com/cookie.jpg",
        "warnings": ["missing_yield"],
    }


def test_extracts_bare_recipe_without_inventing_fields() -> None:
    html = (FIXTURES / "recipe_bare.html").read_text()

    result = extract_recipe(html, "https://example.com/toast")

    assert result == {
        "source_url": "https://example.com/toast",
        "title": "Toast",
        "ingredients": [{"text": "bread", "quantity": "1", "unit": "slice"}],
        "instructions": ["Toast the bread."],
        "warnings": ["missing_source_name", "missing_image"],
    }


def test_resolves_relative_image_url_against_source_page() -> None:
    html = (
        '<script type="application/ld+json">'
        '{"@type":"Recipe","name":"Toast","image":"/images/toast.jpg"}'
        "</script>"
    )

    result = extract_recipe(html, "https://example.com/recipes/toast")

    assert result["image_url"] == "https://example.com/images/toast.jpg"


def test_rejects_page_without_recipe_node() -> None:
    with pytest.raises(NoRecipeFound):
        extract_recipe(
            '<script type="application/ld+json">{"@type":"NewsArticle"}</script>',
            "https://example.com/news",
        )
