# Phase 8 — Editor, publish, and conflict recovery

**Goal:** I can write a recipe, publish it, and survive a version conflict without losing what I typed.

**Prerequisites:** carry-forward from phase 7 — store and list working.

The conflict behavior is the point of this phase. Everything else is a form.

---

## What you build

`Features/Library/Editor/RecipeEditorView.swift` and its view model.

A `Form` with title, source URL, and notes, plus two `ForEach` sections for ingredients and instructions supporting add, delete, and drag-to-reorder.

- Reordering changes **local array order only**. `position` is recomputed server-side on save. Don't send positions.
- **Save** keeps the recipe a draft, always, regardless of completeness.
- **Publish** is a separate button. If the server returns `incomplete`, highlight the named fields inline — the response tells you exactly which ones.
- On `conflict`: stop, **keep the typed text on screen**, offer a Reload action. Never silently overwrite. Never auto-retry.

Leave visual room in each ingredient and instruction row for a future thumbnail. Don't build the picker — `image_path` stays `NULL` this release.

Add accessibility identifiers to the fields, the publish button, and the save button.

---

## ✅ CHECKPOINT 8

*What I do, on device:*

1. New recipe, title only, Save → the list shows it as a draft.
2. Force-quit, relaunch → the draft is still there.
3. Add three ingredients, drag the third to first, Save, reopen → the new order persisted.
4. Publish with no instructions → it stays a draft, and the instructions section is visibly flagged.
5. Add an instruction, Publish → the badge changes to published.
6. **The conflict test.** Open the recipe in the editor and type a change, but don't save. In the dashboard Table Editor, edit that same recipe's title directly and save it there. Back in the app, hit Save.

*Pass on step 6 — all three must hold:*
- I see a conflict message with a Reload option.
- **My typed text is still on screen.**
- The dashboard value was not overwritten.

*This is the step that decides the phase.* If my text vanishes, or if the app quietly wins and stomps the dashboard change, that's a fail regardless of how good the rest looks.

*Likely failure on step 3:* positions coming back as `0,1,2` in the original order means the reordered array isn't what's being sent, or the server is sorting by `id` somewhere.

---

## Carry-forward block

```
EDITOR_PATH=Uni/Uni/Features/Library/Editor/
DRAFT_RETENTION=pass/fail
REORDER=pass/fail
PUBLISH_VALIDATION=pass/fail
CONFLICT_PRESERVES_INPUT=pass/fail
A11Y_IDENTIFIERS=
COMMIT=
```
