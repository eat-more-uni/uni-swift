# Stage 5 flows: ingredient and step photos

Source: `Uni - all flows.dc.html`, cards 15.7 and 15.8, and the cover cards
3.7 to 3.10 for upload states. Every card is drawn by `UniScreen.dc.html`
(screens `detail` and `editor`).

Token names are from `Uni/Uni/Features/Shared/UniTheme.swift`. "No token" marks
a value `UniTheme` does not have.

Flow 15's own summary: "Ingredient photos are 40px thumbs on the row; step
photos are full-width under the method text, both optional and both edited
inline."

## Screens

### Recipe, with photos

The recipe you are reading. An ingredient can carry a small photo at the end
of its row, and a step can carry a wide photo under its text.

### Editor, photos per row

The recipe form. Each ingredient row gets a photo button, and each step gets
a photo slot or an add button.

---

## Recipe, with photos

### On the screen

Only the ingredient and method sections change. The header, source, folders,
tags and notes stay as in `stage-03-tags.md`.

1. **Ingredients header.** "Ingredients · 6" in `UniFont.overline`, 32pt
   above the list.
2. **Ingredient rows**, a `UniColor.hairline` rule under each:
   - The number, 13pt monospace in `UniColor.gray`, right-aligned in 18pt.
   - The text, 17pt regular in `UniColor.ink1` (no token; between
     `UniFont.body` and `UniFont.title2`).
   - When the ingredient has a photo: a 40pt square at the row's end, radius
     `UniRadius.sm`.
3. **Method header.** "Method" in `UniFont.overline`, 36pt above the steps.
4. **Steps**, 28pt apart:
   - A 30pt numbered disc, `UniRadius.pill`, fill `UniColor.surfaceWarm2`,
     14pt semibold in `UniColor.ink1`.
   - The text, 20pt regular at 1.6 line height in `UniColor.ink1` (no token).
     Flow 5 calls this "the one indulgence": sized to read from arm's length.
   - When the step has a photo: full width of the text column, 150pt tall,
     radius `UniRadius.md`, 14pt under the text.
5. **Closing line**, unchanged: a lucide `soup` in `UniColor.hairlineStrong`,
   "That's the last step. Enjoy it." in `UniFont.bodySmall` `UniColor.gray`,
   and a 40pt `UniColor.hairline` rule.

### What the cook can do

- Nothing new. The photos are not tappable in the design.

### States

- **With photos (15.7).** Ingredients 3 and 6 have photos, steps 1 and 3 have
  photos.
- **No photos.** Rows look as they do today.
- **Photo loading.** Not drawn for rows. Flow 7 says covers show a warm
  placeholder while the signed URL resolves and fade in. The same treatment
  presumably applies.
- **Photo failed to load.** Not drawn.

### Copy

| Where | String |
|---|---|
| Ingredients header | Ingredients · 6 (Ingredients · *n*) |
| Method header | Method |
| Closing line | That's the last step. Enjoy it. |

---

## Editor, photos per row

### On the screen

Only the ingredient and method sections change.

1. **Ingredients header.** "Ingredients" in `UniFont.overline`, with a count on
   the right in `UniFont.meta` ("4 of 6", or "none yet").
2. **Ingredient rows**, 8pt apart. Each row is a card: 1pt `UniColor.hairline`
   border, radius `UniRadius.md`, fill `UniColor.canvas`. Inside, left to
   right:
   - A grip handle, lucide `grip-vertical` in `UniColor.hairlineStrong`, 44pt
     tall.
   - The text, 15pt regular in `UniColor.ink1`.
   - **Photo button**, new. 36pt square, radius `UniRadius.sm`, 1pt
     `UniColor.hairline` border. Empty: fill `UniColor.surfaceWarm` with a
     15pt lucide `camera` in `UniColor.ink3`. Set: filled with the photo, no
     icon. Accessibility label "Ingredient photo".
   - Remove, a lucide `x` in `UniColor.gray`. Accessibility label "Remove".
3. **Add ingredient.** A 48pt dashed button, `UniColor.hairlineStrong` border,
   radius `UniRadius.md`, plus and label in `UniColor.ink3`.
4. **Method header.** "Method" in `UniFont.overline`, count on the right
   ("2 of 4").
5. **Step rows**, same card as ingredients, top-aligned:
   - Grip handle.
   - Step number, 13pt monospace in `UniColor.gray`.
   - The text, 15pt regular in `UniColor.ink1`, then 10pt below it one of:
     - **Photo set:** the photo, full width of the text column, 96pt tall,
       radius 10pt (no token). A 28pt `UniColor.floatGlass` circle in its
       top-right corner holds a 13pt lucide `trash-2` in `UniColor.ink1`.
       Accessibility label "Remove step photo".
     - **No photo:** a "Step photo" button, 32pt tall, dashed 1pt
       `UniColor.hairlineStrong` border, radius `UniRadius.sm`, lucide
       `camera` and label at 13pt medium in `UniColor.ink3`.
   - Remove, a lucide `x` in `UniColor.gray`.
6. **Add step.** Same dashed button as Add ingredient.

### What the cook can do

- **Tap the ingredient photo button.** Adds a photo to that ingredient. The
  design does not show a picker or what tapping a set photo does.
- **Tap Step photo.** Adds a photo to that step.
- **Tap the trash on a step photo.** Removes it.
- **Drag a grip.** Reorders the row. Its photo travels with it
  (checkpoint 5.3).
- **Remove a row.** Removes the row and its photo.
- **Save draft or Share.** Saves the photos with the recipe.

### States

- **With photos (15.8).** Ingredient 3 has a photo, step 1 has a photo.
- **New recipe (3.1).** No rows, counts read "none yet".
- **Uploading, too large, failed.** Drawn only for the cover (3.9, 3.10). See
  below and open questions.

The cover's upload states, which are the nearest design for a row photo:

- **Uploading (3.9).** A panel, radius 14pt (no token), fill
  `UniColor.surfaceWarm`: a 48pt preview at radius 10pt, "Uploading · 64%" at
  14pt medium in `UniColor.ink1`, a "Cancel" pill with a
  `UniColor.hairlineStrong` border, and a 4pt progress bar in
  `UniColor.terracotta` on `UniColor.surfaceWarm2`.
- **Too large (3.10).** A panel in the design's danger wash (no token): "Photo
  is 22 MB. Limit is 8 MB." at 14pt semibold in `UniColor.ink1`, and a "Pick
  another" pill. Flow 7: "Refusals happen before any bytes move and state the
  numbers."

### Copy

| Where | String |
|---|---|
| Section | Ingredients, Method |
| Counts | 4 of 6, 2 of 4, none yet |
| Photo button (accessibility) | Ingredient photo |
| Step photo button | Step photo |
| Remove step photo (accessibility) | Remove step photo |
| Remove row (accessibility) | Remove |
| Add buttons | Add ingredient, Add step |
| Cover upload | Uploading · 64% |
| Cover refusal | Photo is 22 MB. Limit is 8 MB. |
| Cover refusal button | Pick another |

## Open questions

- **Row upload states are not drawn.** A 36pt ingredient button has no room for
  "Uploading · 64%" or a size refusal. Whether rows reuse the cover's inline
  panel, show progress on the button, or upload only on save is undecided.
  The shipped editor already defers one upload: an imported cover waits for
  save ("The cover will be uploaded when you save or publish.").
- **Removing an ingredient photo.** Step photos have a trash button. Ingredient
  photos have none. Tapping a set photo presumably offers replace and remove,
  but it is not drawn.
- **"Method" and "Add step", or "Instructions".** The design says Method, Add
  step and Step photo. The shipped detail and editor say "Instructions" and
  "Add instruction". The schema table is `recipe_instructions`.
- **Counts read "4 of 6".** The editor's "4 of 6" and "2 of 4" imply the
  editor knows a total beyond the rows it shows. Nothing in the schema holds
  that total. It may be a prototype artefact of slicing sample data.
- **8 MB or 10 MB.** The design's refusal says "Limit is 8 MB". The shipped
  cover upload refuses above 10 MB ("Cover images must be 10 MB or
  smaller."). The new `recipe-steps` bucket needs a limit too, and nothing
  says whether it matches either number.
- **Photos in the draft-exit comparison.** `RecipeEditorView` asks before
  leaving when edited values differ from loaded ones. Adding or removing a row
  photo should count as a change. The exit dialog (15.9) does not mention
  photos.
- **Consistent with the limitations doc.** `archive/19-LIMITATIONS.md` reserved
  `image_path` on both child tables for exactly this. No contradiction, but the
  doc's line "`image_path` is written but never read" stops being true once
  this ships.
- **Token gaps.** No token for the 17pt ingredient text, the 20pt method text,
  the 10pt and 14pt radii, or the danger wash.
