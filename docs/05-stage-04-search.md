# Stage 4 — Search

**Goal:** search your kitchen by title, ingredient or tag, and the result says
why it matched.

**Prerequisites:** carry-forward from stage 3, tags shipped.
`flows/stage-04-search.md` read.

**Design assets:** none beyond `UniTheme`.

---

## What you build

One query change and one screen.

The blocker is small and specific. `fetchLibrary()` in `RecipeStore.swift`
selects `"*, recipe_folders(folder_id)"`, so the list holds no ingredient text
to match against. The single-recipe query beneath it already embeds children,
which is the shape to copy.

- Extend the library embed to
  `ingredients:recipe_ingredients(text), tags:recipe_tags(name)`.
- `Features/Search/SearchView.swift` matches in memory across title,
  ingredient text and tag name. One query, no new endpoint.
- A result says where it matched: "Ingredient · gochujang", "Tag · Spicy". The
  match site is known locally, so this costs nothing.
- The Folders scope matches the same string against folder names and counts
  matching members.

**Keep the scopes a hard toggle, not one merged list.** A folder hit answers
"where did I put it". A recipe hit answers "which recipe". Merging them answers
neither.

**Feed search is not in this stage.** Searching other people's recipes belongs
to the feed and stays behind the Coming soon screen. The field on Kitchen
searches your kitchen, and the placeholder says so.

---

## ✅ CHECKPOINT 4.1 — the list still loads

*What I do:*

1. Open Kitchen after the embed change. Every recipe is there.
2. Folder tiles still show the right counts and covers.
3. Pull to refresh. No slower than it was, on a real library.
4. A recipe with no ingredients and no tags still loads.

*Pass:* all four. This checkpoint exists because widening the embed is the part
that can quietly break the app.

*Likely failure:* the embed renames a field the decoder expects, so `Recipe`
fails to decode and Kitchen shows the error state.

---

## ✅ CHECKPOINT 4.2 — searching recipes

*What I do:*

1. Search an ingredient you know is inside one recipe but not in its title. It
   comes back, labelled as an ingredient match.
2. Search a tag. It comes back, labelled as a tag match.
3. Search a word from a title. It comes back, labelled as a title match.
4. Search in the wrong case, and with trailing spaces. Same results.
5. Search nonsense. The empty state, not a blank screen.

*Pass:* all five.

*Likely failure:* a recipe that matches on two fields appears twice.

---

## ✅ CHECKPOINT 4.3 — searching folders

*What I do:*

1. Switch to the Folders scope with the same string. Folders come back, with a
   count of matching members.
2. A folder whose name does not match but whose recipes do behaves as the flow
   file says. Decide this and write it down.
3. Switch back to Recipes. The string is still there and the results return.

*Pass:* all three.

*Likely failure:* switching scope clears the field, so comparing the two takes
retyping.

---

## Carry-forward block

```
SEARCH_PATH=Uni/Uni/Features/Search/SearchView.swift
EMBED=ingredients:recipe_ingredients(text), tags:recipe_tags(name)
LIBRARY_STILL_LOADS=pass/fail
MATCH_SITE_SHOWN=pass/fail
FOLDER_SCOPE=pass/fail
COMMIT=
```

**Revisit when** a kitchen passes roughly 500 recipes, or the embed makes the
list query slow. Postgres full-text search over a generated `tsvector` is a
migration plus one query change, and it keeps this UI.
