# Stage 3 — Tags

**Goal:** a recipe carries free-text tags that survive a restart, and a second
account cannot read them.

**Prerequisites:** carry-forward from stage 2. `flows/stage-03-tags.md` read.
The first stage that touches the database and the Python service, so read
`archive/01-CONTEXT.md` and `archive/04-phase-02-schema.md` before starting.

**Design assets:** the chip treatment. Chips are square at `UniRadius.xs`, so
they read differently from the pill-shaped folder chips. A tag describes, a
folder files.

---

## What you build

A migration, a third child table in the recipe write, and two pieces of UI.

Tags are free text: cuisines, flavours, occasions, whatever the cook would
search for. There is no controlled vocabulary to model.

- **Migration.** `recipe_tags(recipe_id, user_id, name)` with
  `primary key (recipe_id, name)`, a check on trimmed length 1 to 40, an index
  on `(user_id, name)`, and the same owner-only RLS policy the other five
  tables use. Store names as typed and compare case-insensitively.
- **The write.** `_replace_children` in `operations/app/recipes.py` already
  replaces two child tables. Tags become the third, with `tags: list[str]` on
  `RecipeInput` and de-duplication in `validation.py`.
- **Detail.** Chips under the recipe title.
- **Editor.** A free-text field between notes and ingredients that suggests
  from the cook's existing tag names as they type.

**Tags are not part of `missing_for_publish`.** A recipe with no tags is
finished. Adding them to publish validation would make every existing recipe
unpublishable.

**This is a recipe write, so it goes through FastAPI.** It spans more than one
table. That is the rule, not a preference.

---

## ✅ CHECKPOINT 3.1 — the table

*What I do:*

1. Run the migration. `recipe_tags` exists with the primary key, the check and
   the index.
2. Insert a tag row by hand as user A. It lands.
3. Read it as user B. Nothing comes back.
4. Insert a 41-character name. The check rejects it.
5. Extend `supabase/tests/rls.test.sql` and run it. It passes.

*Pass:* all five. Step 3 is the one that matters, and step 5 is how it stays
true.

*Likely failure:* the RLS policy is copied but `user_id` is never set on
insert, so every read comes back empty, including user A's own.

---

## ✅ CHECKPOINT 3.2 — the write path

*What I do:*

1. `curl` a recipe write with three tags. All three are stored.
2. Write the same recipe again with two of them. The third is gone, because
   the write replaces children rather than adding to them.
3. Write the same tag twice in one call. One row is stored.
4. Write a recipe with no tags at all and publish it. It publishes, because
   tags are not required.

*Pass:* all four. Step 4 is the regression that would break every existing
recipe.

*Likely failure:* de-duplication compares raw strings, so "Spicy" and "spicy"
both land and the primary key rejects the write.

---

## ✅ CHECKPOINT 3.3 — the UI

*What I do:*

1. Open a recipe, add three tags, save.
2. Force-quit and reopen. All three are on the recipe.
3. Add the same tag twice from the editor. One chip.
4. Start typing a tag you have used before. It is suggested.
5. Look at a recipe with tags and folders. The chips and the folder pills are
   visibly different shapes.

*Pass:* all five.

*Likely failure:* the suggestion list is built from the open recipe's tags
instead of every tag the cook has, so it only ever suggests what is already
there.

---

## Carry-forward block

```
MIGRATION=supabase/migrations/
TAGS_TABLE=recipe_tags
RLS_TEST_EXTENDED=pass/fail
REPLACE_CHILDREN_HANDLES_TAGS=pass/fail
TAGS_NOT_REQUIRED_FOR_PUBLISH=pass/fail
TAGS_SURVIVE_RESTART=pass/fail
COMMIT=
```
