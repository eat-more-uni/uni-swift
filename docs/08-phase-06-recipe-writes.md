# Phase 6 — Recipe write endpoints

**Goal:** create, update, publish, and delete recipes correctly, proven by `curl` before any UI exists.

**Prerequisites:** carry-forward from phase 5 — API base URL, access token, health check passing.

This is the phase where the interesting logic lives. Take it slowly.

---

## What you build

`app/recipes.py`, `app/validation.py`, and tests.

### Endpoints

| Method | Path | Body | Notes |
|---|---|---|---|
| `POST` | `/v1/recipes` | recipe fields, status | Creates at version 1 |
| `PUT` | `/v1/recipes/{id}` | recipe fields, status, `expected_version` | Save and publish are the same call |
| `DELETE` | `/v1/recipes/{id}` | `expected_version` | Cascade clears children and memberships |

Uniform error body: `{"code": "...", "message": "...", "correlation_id": "..."}`. Codes this phase: `conflict`, `incomplete`, `not_found`, `invalid`.

### Validation — pure functions, no I/O

```python
# app/validation.py
PUBLISH_RULES = {
    "title":        lambda r: bool(r.title.strip()),
    "ingredients":  lambda r: len(r.ingredients) > 0,
    "instructions": lambda r: len(r.instructions) > 0,
}

def missing_for_publish(recipe: RecipeInput) -> list[str]:
    return [field for field, ok in PUBLISH_RULES.items() if not ok(recipe)]
```

Publishing with a non-empty result returns `422` and `{"code": "incomplete", "missing": ["ingredients"]}` so the editor can highlight exactly those fields. **Drafts skip validation entirely** — a draft is allowed to be anything, including empty.

Adding a rule later means adding a lambda here. That is the whole reason this isn't a check constraint.

### Optimistic concurrency

Every mutating request carries `expected_version`. Python does the compare-and-swap through PostgREST:

```python
claimed = (sb.table("recipes")
    .update({**scalar_fields, "status": status,
             "version": expected_version + 1,
             "updated_at": now_iso()})
    .eq("id", recipe_id)
    .eq("version", expected_version)
    .execute())

if not claimed.data:
    raise Conflict()        # -> 409 {"code": "conflict", "current_version": <reread>}
```

Zero rows means the version moved on, the row is gone, or it isn't mine. All three are a conflict to the client; all three resolve by reloading. Don't try to distinguish them.

### Write order matters

There is no cross-request transaction over PostgREST, so sequence the write so the risky part happens **after** the claim:

1. **Claim** — the versioned `UPDATE` above. A losing concurrent writer fails here, before any child row is touched.
2. **Replace children** — delete all `recipe_ingredients` for the recipe, then insert the new set with contiguous `position` values `0..n-1`. Same for `recipe_instructions`. Each is one batched call.
3. Re-read the recipe with children embedded, return it.

Worst case — the process dies between 1 and 2 — leaves a recipe whose version advanced but whose ingredients are stale. I re-save and it's correct. That's an accepted trade; see `18-LIMITATIONS.md`. Don't pre-build the fix.

### Tests

`pytest`, covering:
- `missing_for_publish` against complete, empty-title, no-ingredient, no-instruction, and whitespace-only inputs.
- A stale `expected_version` returns 409 **and leaves child rows untouched**.
- Two concurrent updates at the same version: exactly one wins.
- Child replacement yields contiguous `position` after reorder, insert-in-middle, and delete-all.

---

## ✅ CHECKPOINT 6

Give me a shell script that runs these in order and prints each response body:

1. `POST` a draft with two ingredients → `200`, `version: 1`, `status: draft`.
2. `PUT` publishing it with an empty title → `422`, `{"code": "incomplete", "missing": ["title"]}`.
3. `PUT` with a title → `200`, `status: published`, `version: 2`.
4. `PUT` with `expected_version: 2` and the two ingredients **reordered** → `200`, `version: 3`.
5. `PUT` again with the now-stale `expected_version: 2` → `409`.
6. `DELETE` with the current version → `200`.

*Then I check the database by eye.* After step 4, in the Table Editor: `recipe_ingredients` for that recipe shows `position` values `0` and `1` — contiguous, no gaps, no `2`, and the text matches the order I sent. After step 6, those child rows are gone.

*Pass:* every status code above, and both Table Editor observations.

*Likely failures:*
- Step 2 returns `200` → draft/publish validation is inverted, or publish isn't calling the validator.
- Step 5 returns `200` → the `.eq("version", ...)` filter is missing from the update.
- `position` values like `0, 2` or `1, 2` after step 4 → children are being appended rather than replaced, or position is derived from the old rows.

Also have me run `pytest` and confirm green.

---

## Carry-forward block

```
ENDPOINTS_LIVE=POST /v1/recipes, PUT /v1/recipes/{id}, DELETE /v1/recipes/{id}
ERROR_CODES=conflict|incomplete|not_found|invalid
CURL_SUITE=pass/fail
PYTEST=pass/fail
API_BASE_URL=
ACCESS_TOKEN_READY=yes/no
COMMIT=
```
