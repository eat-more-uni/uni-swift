"""Inspect a website import locally, including model decisions and extraction output."""

import json
import os
from pathlib import Path

from dotenv import load_dotenv
from openai import OpenAI

from app.extract import NoRecipeFound, extract_recipe
from app.fetch import FetchError, fetch_html
from app.page_metadata import enrich_recipe, extract_page_metadata
from app.web_text_import import WebTextImportError, candidate_text, import_web_text


def show(label: str, value: object) -> None:
    payload = value.model_dump(mode="json", exclude_none=True) if hasattr(value, "model_dump") else value
    print(f"{label}: {json.dumps(payload, ensure_ascii=False, indent=2, default=str)}")


class LoggedDecisions:
    def __init__(self, client: OpenAI) -> None:
        self.client = client

    def create(self, **kwargs):
        print(f"Calling Decisions API: {kwargs['model']}")
        response = self.client.decisions.create(**kwargs)
        show("Decisions API output", response)
        return response


class LoggedResponses:
    def __init__(self, client: OpenAI) -> None:
        self.client = client

    def parse(self, **kwargs):
        print(f"Calling Responses API: {kwargs['model']}")
        response = self.client.responses.parse(**kwargs)
        show("Responses API output", response)
        return response


class LoggedClient:
    def __init__(self, client: OpenAI) -> None:
        self.decisions = LoggedDecisions(client)
        self.responses = LoggedResponses(client)


def main() -> None:
    load_dotenv(Path(__file__).with_name(".env"))
    url = input("Recipe URL: ").strip()
    try:
        html = fetch_html(url)
    except FetchError as error:
        print(f"Path: fetch failed ({error.code}) — {error.message}")
        return

    try:
        structured = extract_recipe(html, url)
    except NoRecipeFound:
        structured = None
    if structured and (structured.get("ingredients") or structured.get("instructions")):
        print("Path: Recipe JSON-LD; no API calls")
        show("Import result", enrich_recipe(structured, extract_page_metadata(html, url)))
        return

    print("Path: incomplete Recipe JSON-LD → page text fallback" if structured else "Path: page text fallback")
    excerpt = candidate_text(html)
    print(f"Candidate text ({len(excerpt)} characters):\n{excerpt}")
    if not excerpt:
        print("No recipe text found; no API calls")
        return
    if not os.getenv("OPENAI_API_KEY"):
        print("Set OPENAI_API_KEY to run Decisions and extraction")
        return

    client = LoggedClient(OpenAI(timeout=20.0, max_retries=0))
    try:
        show("Import result", enrich_recipe(import_web_text(html, url, client), extract_page_metadata(html, url)))
    except WebTextImportError as error:
        print(f"Import error: {error.code} — {error.message}")
        if structured and error.code not in {"unsafe_source", "screening_unavailable", "quota_exhausted"}:
            print("Path: partial Recipe JSON-LD after text fallback failed")
            show("Import result", enrich_recipe(structured, extract_page_metadata(html, url)))


if __name__ == "__main__":
    main()
