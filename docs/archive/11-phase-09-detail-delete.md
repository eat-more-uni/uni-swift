# Phase 9 — Detail and delete

**Goal:** a readable recipe, and a delete that actually cleans up.

**Prerequisites:** carry-forward from phase 8 — editor working.

Short phase.

---

## What you build

`Features/Library/Detail/RecipeDetailView.swift`.

Cover image (placeholder for now — covers are phase 12), title, source attribution link, status, numbered ingredients, numbered instructions, folder chips (stub — folders are phase 10).

Toolbar: edit, folders, cover menu, delete.

Delete uses `confirmationDialog` and is the only destructive path in the app. It sends `expected_version` like any other mutation, so a stale delete returns `conflict` and is recoverable — the recipe must not vanish from the UI on a failed delete.

This screen fetches the **full** graph with children embedded, unlike the list.

---

## ✅ CHECKPOINT 9

*What I do:*

1. Open a recipe → ordered ingredients and instructions match exactly what I see in the editor.
2. Tap delete, then Cancel → the recipe is still in the list, and still in the dashboard Table Editor.
3. Tap delete, then Confirm → gone from detail, gone from the list, gone from the Table Editor.
4. In the Table Editor, check `recipe_ingredients` → the deleted recipe's child rows are gone too.

*Pass:* all four. Step 4 confirms the `on delete cascade` is doing its job — if child rows linger, they're orphaned forever and nothing in the app will ever show them to me.

*Likely failure:* step 2 leaving the recipe gone from the list but present in the database means the UI is optimistically removing before the server confirms.

---

## Carry-forward block

```
DETAIL_PATH=Uni/Uni/Features/Library/Detail/
DETAIL_RENDERS=pass/fail
DELETE_CASCADE=pass/fail
COMMIT=
```
