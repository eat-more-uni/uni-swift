# Shared recipe lifecycle

## Editor and Saved contracts

- The Operations create/update recipe payload accepts `social_audience` (`private` or `public`). Omitting it preserves the existing audience; it never publishes a new recipe. Drafts cannot be public. The editor can read persisted audience, origin and adaptation via `social_recipe_editor_context(target_id)`; only the Kitchen owner receives a result. Use the caller’s recipe preference from `my_social_profile` as the initial selection for **new originals**, not as an instruction to publish. Start imports and copies private. Submit the audience shown at Save; never require identity proof for attribution.
- Only link imports are imported. A new recipe is stored as `import` when it has a Source URL and does not declare `origin: "original"`; the stored origin is what decides, so clearing the link later does not make it shareable. An import can never be public. A declared original with a link stays an ordinary recipe. Tagging an import on a meal creates a private `social_recipes` row that only viewers permitted to see that meal can read (title, ingredients, steps, credit and link), and it cannot be bookmarked or copied; the app offers "Import it yourself" instead.
- A new original can send `origin: "original"`; the existing import flows send `origin: "import"`. Shared copies send `copied_from_recipe_id` instead of `origin`, with newly generated child IDs. The server snapshots display-only credit at the time of copying and validates that the original is visible. Existing recipes never accept a new origin or copy ID.
- A public edit and its projection commit together. The projection carries only title, ingredient and instruction text, tags, and display-only origin/name/link/adaptation credit. Do not use external credit to look up a Uni account. No notes, annotations, raw links, or covers are copied to the projection. A stale revision does not change Kitchen or the projection.
- `saved_social_recipes()` returns rows with `bookmark_id`, `saved_at`, `recipe_id`, and `title`. Both content fields are null when unavailable. Render a generic unavailable placeholder keyed by `bookmark_id`; remove it with `remove_social_recipe_bookmark(target_bookmark_id)`. Hiding and restoring the recipe preserves the bookmark and public identity. Source deletion retains only the owner’s removable marker; it cannot recover the recipe. A previously saved Kitchen copy is a separate recipe.

## Local verification

Follow [Uni Social access](social-access.md#try-it-locally) for an isolated local project, synthetic users, and an untracked local xcconfig pointed only at that project. Run `scripts/integration` for the SQL transitions. R1 supplies the server/editor contracts; audience controls and unavailable styling are R2 work, so exercise the audience and Saved transitions with authenticated local API calls until that UI lands.

```sh
XCODE_XCCONFIG_FILE=/absolute/path/to/local-r1.xcconfig \
  UNI_SIMULATOR_ID="$R1_SIMULATOR_UDID" \
  UNI_DERIVED_DATA="$PWD/.build/social-r1" scripts/run-simulator
```

With two enrolled synthetic users, publish a Kitchen recipe using an explicit public save, then open it in Feed and copy it via the existing detail screen. Edit the source title and a tag; check the public detail and the unchanged private copy. From the local API save the source private, restore it, and then delete it; verify direct public fetch and Saved with the second user. Repeat with the existing import preview and check that only canonical attribution is public. The SQL fixture in `supabase/tests/social_recipe_lifecycle.test.sql` gives the exact role and payload setup.
