# Instruction annotation engine handoff

Give this file to the coding agent with `CONTEXT.md` and the files under
"Read first." Implement the five numbered slices in order and stop at each
checkpoint for verification.

## Goal

Add structured ingredient and timer annotations to recipe instructions.
Ingredient annotations open the linked recipe ingredient and show its quantity.
Timer annotations represent a fixed duration or a duration range.

Instruction text remains ordinary text. Annotation objects are authoritative.
Cooklang inspired the feature, but Uni will not store or generate Cooklang.

## Read first

1. `CONTEXT.md`
2. `docs/adr/0001-structured-instruction-annotations.md`
3. `docs/archive/01-CONTEXT.md`
4. `docs/archive/19-LIMITATIONS.md`
5. `docs/01-STATUS.md`

The existing architecture still applies. Reads go directly to PostgREST.
Recipe writes and annotation parsing go through FastAPI because they span
tables or apply business rules.

## Product contract

### Ingredient annotations

- An ingredient annotation links a range of instruction text to one existing
  recipe ingredient.
- Tapping it opens a small ingredient view with the recipe ingredient's name,
  quantity, and unit.
- The selected instruction text may differ from the ingredient name. For
  example, "the remaining butter" may link to "unsalted butter."
- If no text is selected, choosing an ingredient inserts its name at the
  caret and annotates the inserted text.
- If text is selected, choosing an ingredient preserves that text and links
  it.
- Deleting a recipe ingredient removes its annotations. The instruction text
  stays in place as ordinary text.
- Renaming or reordering a recipe ingredient does not break its annotations.

Queries, substitutions, ingredient images, and canonical ingredient matching
are possible later. They are not part of this work.

### Timer annotations

- A timer annotation covers either a fixed duration or a duration range.
- Supported units are seconds, minutes, and hours, including common singular,
  plural, and abbreviated forms.
- The timer toolbar parses selected text when it can. Otherwise it opens a
  duration picker for the selected text.
- With no selection, the picker inserts readable duration text at the caret
  and annotates it.
- Opening a fixed timer sends that duration to the timer launcher.
- Opening a range uses the maximum duration and lets the cook adjust it before
  sending it to the timer launcher.
- A separate timer name is out of scope. Show the instruction as context.

### Automatic annotation

- Auto annotate is an explicit editor action. It is not a background process.
- It applies matches immediately and does not open a review screen.
- The whole action is undoable as one edit.
- Running it again adds only unannotated matches. It does not replace a manual
  annotation or a valid automatic annotation.
- Automatic ingredient matching is deterministic. Jev, an LLM, embeddings,
  synonyms, and fuzzy matching are out of scope.

## Current code that must change

`operations/app/recipes.py` currently deletes every ingredient and instruction
on each save, then inserts new rows. That changes child IDs and makes durable
annotation links impossible.

`RecipeEditorViewModel.EditableIngredient` and `EditableInstruction` also
create new temporary UUIDs when initialized from stored rows. Their write
models do not send IDs to FastAPI.

Before adding annotations:

1. Preserve existing ingredient and instruction IDs in the editor.
2. Generate UUIDs in the app for new ingredients and instructions.
3. Include those IDs in every recipe write.
4. Reconcile child rows by ID instead of deleting and recreating all of them.
5. Prove with tests that IDs survive edits, renames, and reordering.

This work also removes the unstable-ID problem described in the step-photo
stage, but do not build step photos as part of this feature.

## Data model

Use one table for both annotation kinds. Keep the common lifecycle and range
rules in one place, then expose the rows as discriminated unions in Python and
Swift.

Suggested shape:

```sql
create type annotation_kind as enum ('ingredient', 'timer');
create type annotation_origin as enum ('manual', 'automatic');

create table instruction_annotations (
  id                  uuid primary key,
  user_id             uuid not null,
  recipe_id           uuid not null,
  instruction_id      uuid not null,
  kind                annotation_kind not null,
  origin              annotation_origin not null,
  start_utf16         integer not null check (start_utf16 >= 0),
  length_utf16        integer not null check (length_utf16 > 0),
  surface_text        text not null check (length(surface_text) > 0),
  ingredient_id       uuid,
  minimum_seconds     integer,
  maximum_seconds     integer,

  check (
    (kind = 'ingredient'
      and ingredient_id is not null
      and minimum_seconds is null
      and maximum_seconds is null)
    or
    (kind = 'timer'
      and ingredient_id is null
      and minimum_seconds > 0
      and maximum_seconds >= minimum_seconds)
  )
);
```

Add composite uniqueness to the child tables and use composite foreign keys so
an annotation cannot point across users or recipes:

```sql
alter table recipe_ingredients
  add unique (user_id, recipe_id, id);

alter table recipe_instructions
  add unique (user_id, recipe_id, id);

alter table instruction_annotations
  add foreign key (user_id, recipe_id, instruction_id)
    references recipe_instructions (user_id, recipe_id, id)
    on delete cascade,
  add foreign key (user_id, recipe_id, ingredient_id)
    references recipe_ingredients (user_id, recipe_id, id)
    on delete cascade;
```

The nullable ingredient foreign key is inactive for timer rows. Add an index
on `(instruction_id, start_utf16)`.

Enable RLS, use the existing owner-only policy shape, revoke anonymous access,
and grant authenticated CRUD access. Extend `supabase/tests/rls.test.sql` for
the new table.

PostgreSQL cannot enforce non-overlapping text ranges with the simple checks
above. FastAPI must enforce that rule before writing.

## Range contract

Store ranges as zero-based UTF-16 offsets. `start_utf16` is inclusive and the
end is `start_utf16 + length_utf16`, exclusive. This matches `NSRange` in the
iOS editor.

Store `surface_text` with the range. Before accepting a save, FastAPI must:

1. Confirm that the range is within the instruction.
2. Confirm that it begins and ends on valid Unicode scalar boundaries.
3. Decode that UTF-16 slice and require it to equal `surface_text` exactly.
4. Sort annotations by range and reject any overlap.
5. Require every ingredient annotation to reference an ingredient in the same
   recipe.
6. Require annotation IDs, instruction IDs, and ingredient IDs to be unique in
   the request where uniqueness applies.

Python indexes strings by Unicode code point, not UTF-16 code unit. Validate a
range against `text.encode("utf-16-le")`, multiply offsets by two for byte
positions, and decode the selected bytes strictly. A decode failure means the
range splits a surrogate pair and must be rejected.

Use a specific 422 error such as `invalid_annotation`, with the annotation ID
and reason. Do not silently discard malformed annotations during a save.

## Editing rules

The editor owns range maintenance while the user types.

- An insertion before an annotation shifts its range by the inserted UTF-16
  length.
- An insertion at the annotation's start is treated as before it and shifts
  the annotation.
- An insertion at the annotation's end leaves it unchanged.
- The editor shows each annotation as a chip that replaces its words, so the
  caret can't enter it. Deleting a chip deletes its words and its annotation
  as one undo step.
- Inserting an annotation at the caret adds a space on either side where a
  neighboring word would otherwise touch it.
- Code that changes the text directly still follows the model rules: an
  insertion strictly inside an annotation, or a deletion or replacement that
  overlaps it, removes the annotation and keeps the text.
- Edits after an annotation do not affect it.
- Removing an annotation never removes or replaces instruction characters.
- Deleting an ingredient removes local annotations that reference it. The
  database cascade enforces the same rule for persisted data.

Keep this range transformation in a pure Swift type with table-driven unit
tests. Do not bury it in view callbacks.

## Stable child writes

Extend the request models:

```text
IngredientInput
  id
  text
  quantity
  unit

InstructionInput
  id
  text
  annotations[]
```

Each annotation write includes its ID, kind, origin, range, surface text, and
kind-specific payload.

For a recipe update, validate the complete payload before claiming the recipe
version. After a successful claim:

1. Read the existing child and annotation IDs for the recipe.
2. Delete annotations omitted from retained instructions.
3. Delete omitted ingredients and instructions. Foreign keys remove their
   annotations.
4. Batch-upsert the incoming ingredients and instructions by `id`, assigning
   contiguous positions from array order.
5. Batch-upsert annotations after both parent collections exist.
6. Return the recipe with nested annotations sorted by range.

Keep operations batched. The position uniqueness constraints are deferrable,
so verify that one batch upsert can swap positions without changing IDs.

Recipe writes remain non-transactional across PostgREST requests. That is an
accepted limitation in `docs/archive/19-LIMITATIONS.md`. Validate everything
before the first mutation and do not add a stored procedure. If the additional
write steps make the limitation unacceptable during implementation, stop and
propose the documented `asyncpg` upgrade rather than moving business logic
into SQL.

Update direct recipe reads to include nested annotations under each
instruction.

## Swift object model

Expose annotations as a discriminated union. The names may follow Swift style,
but the JSON representation must use the same `kind` discriminator as Python.

```swift
enum InstructionAnnotation: Identifiable, Codable {
    case ingredient(IngredientAnnotation)
    case timer(TimerAnnotation)
}
```

Both payloads carry the common ID, origin, range, and surface text. The
ingredient payload carries `ingredientID`. The timer payload carries minimum
and maximum seconds. A fixed timer has equal values.

`EditableIngredient` and `EditableInstruction` must retain persisted IDs and
generate IDs only for new rows. `EditableInstruction` owns its annotations.
Include annotations and child IDs in dirty-state snapshots.

## Automatic parser

Keep parsing in a pure Python module. Put the HTTP wrapper in FastAPI, but make
the matcher callable without FastAPI or Supabase.

Suggested endpoint:

```text
POST /v1/annotations/parse
```

The request contains recipe ingredient IDs and names, instruction IDs and
text, and existing annotation ranges. The response contains new matches only.
The app assigns annotation UUIDs, marks them `automatic`, and applies all
matches as one undoable edit.

The same endpoint must work for a manually entered recipe and an imported
draft. Do not make persistence a prerequisite. Unsaved rows already have
client-generated UUIDs.

### Ingredient matching

1. Trim ingredient names for matching without changing stored names.
2. Group names with Unicode-aware case-insensitive comparison.
3. Treat duplicate normalized names as ambiguous and skip them.
4. Search for the complete ingredient name at word boundaries.
5. Consider longer ingredient names before shorter names.
6. Match every non-overlapping occurrence, not only the first.
7. Never overlap an existing manual or automatic annotation.
8. Return the exact instruction substring as `surface_text`.

Examples:

- `salt` matches `Add salt.`
- `salt` does not match `salted butter`.
- `olive oil` wins over `oil` when both could cover the same text.
- Two recipe ingredients both named `butter` produce no automatic link.
- `Butter` in the instruction may link to `butter` in the ingredient list.

Do not singularize, stem, infer synonyms, or strip preparation phrases. Those
are semantic matches, not exact matches.

### Timer matching

Use regex and exact numeric conversion. Accept positive integer or decimal
numbers with:

- second, seconds, sec, secs, s
- minute, minutes, min, mins, m
- hour, hours, hr, hrs, h

Accept fixed durations such as `10 minutes` and ranges such as `5-10 minutes`,
`5 to 10 minutes`, and the same form with an en dash. Convert with `Decimal`
and store whole seconds. Reject zero, negative values, a maximum below the
minimum, and values that do not convert to whole seconds.

Do not parse word numbers, mixed-unit phrases such as `1 hour 30 minutes`, or
qualitative phrases such as `until golden` in the first version.

Existing annotations win over new candidates. Among new candidates, resolve
ingredient matches longest-first, then timer matches from left to right. Skip
any candidate that overlaps an accepted range.

## Editor interface

Replace the current multiline `TextField` instruction row with a focused
annotated editor that can expose selection, caret position, styled ranges, and
text-change ranges on iOS 17.

A `UIViewRepresentable` around `UITextView` is the direct route. `UITextView`
exposes `selectedRange`, attributed text, and delegate callbacks using
`NSRange`, which matches the persistence contract. Keep range transformation
outside the wrapper so it remains unit-testable.

For the focused instruction, show toolbar actions:

- Ingredient: open a picker of the recipe's ingredients, including quantity
  and unit.
- Timer: open the duration editor.
- Auto annotate: send the current draft to the parser and apply its matches.

Do not expose `@`, `~`, Cooklang syntax, or raw annotation offsets.

Render annotations as styled text, not attachments that replace characters.
This makes deletion safe: removing the attribute leaves the original text.
Use distinct visual treatments for ingredients and timers, with sufficient
contrast in light and dark mode.

If no recipe ingredient exists, disable the ingredient action and explain
"Add an ingredient first." Auto annotate may still find timers.

## Recipe detail interface

Render instruction annotations as tappable inline ranges while preserving the
instruction's wrapping and punctuation.

- An ingredient opens the linked ingredient and its quantity.
- A fixed timer sends its duration to the timer launcher immediately.
- A timer range opens at its maximum and allows adjustment before launch.
- Plain instruction text behaves as text.

VoiceOver labels must state the action and value. Examples:

- "Butter, ingredient, 2 tablespoons"
- "5 to 10 minutes, timer"

If an annotation somehow fails to decode, show the instruction as plain text.
Do not make the whole recipe detail fail to render.

### Timer runtime boundary

Define a small timer-launching interface that accepts a duration and instruction
context. Test annotation interactions against a recording implementation.

This handoff does not choose how many timers may run, how countdown state
survives app termination, or whether local notifications fire in the
background. No timer runtime exists in the repository today. Do not hide one
of those product choices inside the annotation work. The annotation feature is
complete when fixed and ranged annotations send the correct duration through
the interface and the range adjustment UI works.

## Implementation order

Write the failing test before each behavior change. Keep each commit to one
concern using the repository's commit format.

### 1. Stable child identity

- Add IDs to Python and Swift write models.
- Preserve and generate IDs in the editor.
- Replace delete-and-reinsert with ID reconciliation.
- Keep positions contiguous after reorder, insertion, and deletion.

Checkpoint: create a recipe, record child IDs, rename and reorder its rows,
save again, and confirm the same IDs remain attached to the same content.

### 2. Annotation persistence

- Add the migration, RLS policy, and SQL tests.
- Add Python validation and discriminated request models.
- Persist and return nested annotations.
- Add Swift decoding, encoding, snapshots, and store support.

Checkpoint: save one manual ingredient annotation and one timer annotation,
force-quit, reopen, and confirm both ranges and targets survive.

### 3. Deterministic parser

- Add pure exact ingredient matching.
- Add pure timer regex parsing.
- Add the authenticated parse endpoint.
- Apply the response as one undoable editor action.

Checkpoint: run Auto annotate twice. The first run adds every valid match. The
second run changes nothing. One Undo removes the first run's additions.

### 4. Manual editor actions

- Add the selection-aware instruction editor.
- Add ingredient selection and insertion.
- Add timer selection and insertion.
- Implement and test range shifts and invalidation.

Checkpoint: annotate selected text, type before it, edit inside it, delete its
ingredient, and confirm each rule in this document.

### 5. Detail interactions

- Render inline ingredient and timer actions.
- Add the ingredient popup.
- Add fixed and range timer behavior.
- Add accessibility labels and plain-text fallback.

Checkpoint: open ingredient, fixed-timer, and range-timer annotations with
VoiceOver on and off. Confirm that the timer launcher receives the fixed value
or adjusted range value, and that unannotated text remains selectable and
readable.

## Required tests

### Python

Cover one caller-visible behavior per test:

- exact match, case-insensitive match, and word-boundary rejection
- longest ingredient wins
- ambiguous duplicate ingredient is skipped
- every repeated occurrence is found
- existing ranges block overlaps
- fixed timer and timer range for every supported unit family
- malformed, zero, negative, reversed, and non-integral-second timers fail
- UTF-16 ranges work with emoji and non-ASCII ingredient names
- out-of-bounds, surrogate-splitting, mismatched-surface, and overlapping
  annotations are rejected
- cross-recipe ingredient references are rejected
- ingredient and instruction IDs survive rename and reorder
- deleting an ingredient deletes its annotation but not instruction text
- stale recipe versions leave children and annotations untouched

Run:

```sh
cd operations
.venv/bin/pytest
```

Expected result: the full Python suite passes.

### SQL

Extend the RLS suite for anonymous refusal and cross-user read, insert, update,
and delete isolation on `instruction_annotations`. Add a database test that a
cross-recipe composite foreign key fails and ingredient deletion cascades only
the linked annotation.

Run from the repository root:

```sh
supabase test db
```

Expected result: every pgTAP assertion passes.

### Swift

Cover:

- annotation union decoding and encoding
- loaded child IDs survive editor conversion
- new child IDs survive repeated snapshots and writes
- an edit before a range shifts it
- an edit inside or across a range removes it
- edits at both range boundaries follow the contract
- deleting an ingredient removes only its annotations
- Auto annotate applies and undoes as one change
- a range timer chooses its maximum as the initial duration
- malformed annotation data falls back to plain instruction text

Run the `UniTests` test plan in Xcode. If the local simulator is available,
also run:

```sh
xcodebuild test \
  -project Uni/Uni.xcodeproj \
  -scheme Uni \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Expected result: all unit tests pass. Do not claim UI automation passed on a
machine that cannot launch the existing XCUITest runner.

## Non-goals

- Cooklang parsing, storage, or export
- Jev or another model in the production parser
- semantic ingredient matching, synonyms, substitutions, or stemming
- canonical pantry ingredients
- ingredient images or annotation images
- named timers
- qualitative timers such as "until golden"
- timer concurrency, persistence, and background notifications
- background parsing while the cook types
- review or suggestion queues
- offline parsing or offline recipe editing

## Done when

- Ingredient and instruction IDs remain stable across every recipe save.
- Manual ingredient and timer annotations work for a selection and at a caret.
- Auto annotate adds only deterministic exact matches and is undoable.
- Editing through an annotation removes only the annotation.
- Deleting an ingredient leaves the instruction text intact.
- Ingredient annotations survive ingredient rename and reorder.
- Fixed and range annotations send the specified duration to the timer
  launcher.
- Invalid or cross-recipe annotations cannot be saved.
- Direct recipe reads return annotations under their instructions.
- Python, SQL, and Swift unit suites pass.
- The five manual checkpoints above pass on an iOS 17 device or simulator.

## References

- Cooklang syntax inspiration: <https://cooklang.org/docs/spec/>
- TypeSafe's regex-first extraction pattern:
  <https://docs.typesafe.ai/cookbooks/pre_parsed_value_extraction_cookbook>
- Jev's documented numeric and generation limits:
  <https://docs.typesafe.ai/model-jaggedness/jev-1.13>
- UIKit selection ranges:
  <https://developer.apple.com/documentation/uikit/uitextview/selectedrange>
- UIKit attributed text:
  <https://developer.apple.com/documentation/uikit/uitextview/attributedtext>
