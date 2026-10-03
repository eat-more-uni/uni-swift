import asyncio
from typing import Any

from httpx import ASGITransport, AsyncClient, Response

from app.deps import current_user
from app.main import app

from tests.fake_supabase import FakeSupabase

FLOUR = "00000000-0000-0000-0000-0000000000f1"
MIX = "00000000-0000-0000-0000-0000000000e1"
BAKE = "00000000-0000-0000-0000-0000000000e2"


def parse(body: dict[str, Any], signed_in: bool = True) -> Response:
    if signed_in:
        app.dependency_overrides[current_user] = lambda: (FakeSupabase(), "user-id")

    async def request() -> Response:
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            return await client.post("/v1/annotations/parse", json=body)

    try:
        return asyncio.run(request())
    finally:
        app.dependency_overrides.clear()


def test_returns_new_matches_under_their_instruction() -> None:
    response = parse(
        {
            "ingredients": [{"id": FLOUR, "text": "flour", "quantity": "2", "unit": "cups"}],
            "instructions": [
                {"id": MIX, "text": "Mix the flour.", "annotations": []},
                {"id": BAKE, "text": "Bake 20-25 minutes.", "annotations": []},
            ],
        }
    )

    assert response.status_code == 200
    assert response.json() == {
        "annotations": [
            {
                "instruction_id": MIX,
                "kind": "ingredient",
                "start_utf16": 8,
                "length_utf16": 5,
                "surface_text": "flour",
                "ingredient_id": FLOUR,
            },
            {
                "instruction_id": BAKE,
                "kind": "timer",
                "start_utf16": 5,
                "length_utf16": 13,
                "surface_text": "20-25 minutes",
                "minimum_seconds": 1200,
                "maximum_seconds": 1500,
            },
        ]
    }


def test_existing_annotations_are_not_returned_again() -> None:
    existing = {
        "id": "00000000-0000-0000-0000-0000000000a1",
        "kind": "ingredient",
        "origin": "automatic",
        "start_utf16": 8,
        "length_utf16": 5,
        "surface_text": "flour",
        "ingredient_id": FLOUR,
    }

    response = parse(
        {
            "ingredients": [{"id": FLOUR, "text": "flour"}],
            "instructions": [{"id": MIX, "text": "Mix the flour.", "annotations": [existing]}],
        }
    )

    assert response.json() == {"annotations": []}


def test_parses_an_unsaved_draft_without_touching_the_database() -> None:
    client = FakeSupabase()
    app.dependency_overrides[current_user] = lambda: (client, "user-id")

    response = parse({"instructions": [{"id": MIX, "text": "Rest 5 minutes."}]}, signed_in=False)

    assert response.status_code == 200
    assert client.writes == []


def test_requires_a_signed_in_cook() -> None:
    assert parse({"instructions": []}, signed_in=False).status_code == 401


def test_rejects_a_malformed_request() -> None:
    response = parse({"instructions": [{"text": "No id."}]})

    assert (response.status_code, response.json()["code"]) == (422, "invalid")
