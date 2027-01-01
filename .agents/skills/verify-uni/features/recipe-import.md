# Recipe import

## Sub-features

- Dismiss and reopen import without duplicating the route.
- Cancel a pending import without changing the seeded library.
- Open exactly one editable draft without publishing it.
- See a no-recipe failure, tap **Import text**, and reach the text entry.

## How to get to it (user POV)

In the library, tap **+ → New recipe**, then enter a recipe link and press **Go**. To test cancellation, close while the app is reading the recipe.

## Driving it with XCUITest

```sh
python3 scripts/verify_uni.py run recipe-import --simulator "$UNI_SIMULATOR_ID"
```

[`PRImportJourneyTests`](../../../../Uni/UniUITests/PRImportJourneyTests.swift) asserts the route count, the seeded library after cancel, and the draft title, editable state, and Publish action after success. It also asserts the no-recipe message, that no Retry is offered, and that **Import text** opens the text entry. Inspect `cancel-library-unchanged`, `single-editable-unpublished-draft` and `no-recipe-text-entry` in the run's screenshot map.

## Gotchas

This uses a synthetic link and a fixture network boundary. It proves the iOS interaction, not live parsing, database persistence, or publishing. A skipped test, missing screenshot, or result from a different commit does not prove the journey.
