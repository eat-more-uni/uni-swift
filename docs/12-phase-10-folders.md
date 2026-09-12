# Phase 10 — Folders

**Goal:** a recipe can live in zero, one, or many folders, and deleting a folder never destroys a recipe.

**Prerequisites:** carry-forward from phase 9 — detail and delete working.

---

## What you build

`Features/Folders/`, plus folder chips on the library list and a folder sheet on detail.

**These writes stay on the client.** Folder create/rename/delete and membership add/remove are each a single row in a single table with no validation beyond a database constraint. Routing them through FastAPI would be ceremony — see the read/write split in the context doc.

- Folder list: create, swipe-to-rename, swipe-to-delete. Delete warns that recipes are kept.
- Assignment: a multi-select sheet writing `recipe_folders` rows directly.
- Library filter chips across the top. **"All" and "Unfiled" are always present** — a recipe in no folder must still be reachable.
- Duplicate name hits the `unique (user_id, name)` constraint and returns Postgres error `23505`. Catch it and surface "You already have a folder with that name." Not a crash, not a silent no-op.

---

## ✅ CHECKPOINT 10

*What I do:*

1. Create two folders: "Weeknight" and "Baking."
2. Assign one recipe to both → it appears under both filter chips.
3. Remove the "Baking" membership → the recipe is still under "Weeknight," and still under "All."
4. Delete the "Baking" folder → **the recipe still exists.** Only the membership row disappears.
5. Create a second folder also named "Weeknight" → a readable error message.
6. Create a recipe and assign it to nothing → it appears under "All" and under "Unfiled."

*Pass:* all six. Step 4 is the one worth checking in the Table Editor too — `recipes` unchanged, `recipe_folders` rows for that folder gone.

*Likely failure:* step 6 is the one that gets missed. If "Unfiled" is implemented as a filter on an empty join it can silently return nothing, and a recipe with no folder becomes invisible.

---

## Carry-forward block

```
FOLDERS_PATH=Uni/Uni/Features/Folders/
MANY_TO_MANY=pass/fail
FOLDER_DELETE_KEEPS_RECIPES=pass/fail
DUPLICATE_NAME_HANDLED=pass/fail
UNFILED_REACHABLE=pass/fail
COMMIT=
```
