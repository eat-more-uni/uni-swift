# Phase 7 — Models, store, and the library list

**Goal:** the recipe I created by `curl` last phase shows up in the app.

**Prerequisites:** carry-forward from phase 6 — endpoints live, a test recipe ID.

---

## What you build

`Models.swift`, `RecipeStore.swift`, `APIClient.swift`, `Features/Library/LibraryView.swift`.

### Reads go straight to PostgREST

One query, children embedded and sorted:

```swift
let recipes: [Recipe] = try await supabase
  .from("recipes")
  .select("*, ingredients:recipe_ingredients(*), instructions:recipe_instructions(*)")
  .order("updated_at", ascending: false)
  .order("position", ascending: true, referencedTable: "recipe_ingredients")
  .order("position", ascending: true, referencedTable: "recipe_instructions")
  .execute()
  .value
```

Sort by `position` again in Swift after decoding. One line, and a future PostgREST change can't silently scramble someone's instructions.

**The list screen doesn't need children.** Select recipe columns plus counts here; fetch the full graph on detail (phase 9).

### APIClient

About 40 lines: attach `supabase.auth.session.accessToken` as a bearer token, encode the body, decode either the response or the error envelope into:

```swift
enum RecipeError: Error { case conflict, incomplete([String]), offline, unauthorized, unknown(Error) }
```

Five cases, nothing more. This is not a generated client and doesn't need to be.

### LibraryView

Recipes newest-updated first. Each row: cover thumbnail or placeholder, title (or "Untitled draft"), draft badge, folder count. Toolbar: new, import, folders, profile — the last three can be stubs this phase.

States: loading, actionable empty, error with retry, offline.

### Tests

XCTest for error decoding and the conflict path in `RecipeStore`. Skip view tests.

---

## ✅ CHECKPOINT 7

*What I do, on the simulator:*

1. Sign in → the recipe I created by `curl` in phase 6 appears, with the right title and a draft badge.
2. Sign in as a second account (magic link to another address) → an empty state with an actual call to action, not a blank screen.
3. Back on the first account, turn on airplane mode and pull to refresh → an offline message.

*Pass:* all three. Step 3 specifically must **not** show a spinner forever, and must **not** show the previously loaded rows as though they were current.

*Likely failure:* a decode error on load usually means the embedded-children key names in `select()` don't match the `CodingKeys` in `Models.swift`.

---

## Carry-forward block

```
MODELS=Recipe, Ingredient, Instruction, Folder
STORE_METHODS=
API_CLIENT_ERRORS=RecipeError (5 cases)
LIST_RENDERS=pass/fail
SECOND_TEST_ACCOUNT=
COMMIT=
```
