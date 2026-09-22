# Phase 13 — URL import

**Goal:** paste a recipe URL, get a draft, and fail safely on everything else.

**Prerequisites:** carry-forward from phase 12 — API base URL, editor working.

Two halves: backend first, verified by `curl`, then the UI.

---

## What you build

`app/fetch.py`, `app/extract.py`, the `POST /v1/import` endpoint, and `Features/Import/`.

### The endpoint

Request `{"url": "https://..."}`. Success `200`:

```json
{
  "source_url": "https://example.com/recipe",
  "source_name": "Example Kitchen",
  "title": "Chocolate Chip Cookies",
  "ingredients": [
    {"text": "flour", "quantity": "2", "unit": "cup"},
    {"text": "salt", "quantity": "1", "unit": "tsp"}
  ],
  "instructions": ["Preheat oven to 350F.", "Mix dry ingredients."],
  "image_url": "https://example.com/cookie.jpg",
  "warnings": ["missing_yield"]
}
```

Failure codes: `invalid_url`, `blocked_address`, `fetch_failed`, `too_large`, `timeout`, `no_recipe_found`, `upstream_error`. The client treats `fetch_failed`, `timeout`, and `upstream_error` as retryable; everything else routes to manual entry.

**Import never writes to the database.** It returns data; the client posts it to `POST /v1/recipes` like any other draft, so validation and versioning apply unchanged. This is deliberate — it keeps one write path, not two.

### Fetch safety — non-negotiable

Reject non-`http(s)` schemes and non-standard ports. Resolve DNS and reject loopback, link-local, private, reserved, and cloud metadata addresses — and **re-check after every redirect**, not just the first request. Cap redirects at 3, body at 2 MB (decompressed too), total time at 10 seconds. Accept only `text/html`. Set a descriptive User-Agent. Rate-limit per user.

Mock network, DNS, and clock in tests. `pytest` must cover: loopback, private IPv4 and IPv6, metadata endpoints, redirect-to-private, redirect loops, oversized compressed and uncompressed bodies, and timeout — every one failing closed.

### Extraction

Parse `application/ld+json`. Handle a bare object and `@graph`. Pick the first node whose `@type` includes `Recipe`. Normalize `recipeInstructions`, which may be plain strings, `HowToStep` objects, or nested `HowToSection` groups, into a flat ordered string array. Split leading quantities and known units from `recipeIngredient` strings. Keep the original ingredient text when the split is ambiguous. Strip HTML. **Never invent a field**: if it's absent, omit it and add a warning. No Recipe node means `no_recipe_found`.

Test against committed HTML fixtures with no network access, asserting identical output every run. Target under 3 seconds end to end.

### Import UI

URL field, Paste button, progress with cancel, then a review screen with source attribution and a warning banner for missing fields. "Edit" opens the result in the phase 8 editor. "Save" posts it as a draft. On failure: the specific reason, plus Retry and "Create manually."

---

## ✅ CHECKPOINT 12A — backend

*What I run, by `curl`:*

1. A real recipe URL I pick → `200` with structured JSON, ingredients **in the order they appear on the page**.
2. `http://localhost/` → `blocked_address`.
3. `http://169.254.169.254/` → `blocked_address`.
4. A news article URL → `no_recipe_found`.
5. A `file:///etc/passwd` URL → `invalid_url`.

*Pass:* all five. Number 3 is the cloud metadata endpoint — protection that catches `localhost` but misses this one is the classic near-miss.

Then have me run `pytest` and confirm the safety suite is green.

---

## ✅ CHECKPOINT 12B — the app

*What I do:*

1. Paste a recipe URL → progress → review screen with source attribution → Edit → change one line → Save → it's a draft in my library **with my edit intact**.
2. Paste a non-recipe URL → a clear message and a "Create manually" button that actually opens an empty editor.
3. Start an import and hit Cancel mid-progress → nothing saved, no stray draft in the list.

*Pass:* all three.

*Likely failure:* step 3 leaving a draft behind means the save is firing before the user confirms, rather than on the Save button.

---

## Carry-forward block

```
IMPORT_ENDPOINT=POST /v1/import
IMPORT_PATH=Uni/Uni/Features/Import/
SSRF_SUITE=pass/fail
EXTRACTION_FIXTURES=
IMPORT_UI=pass/fail
MEASURED_LATENCY=
COMMIT=
```
