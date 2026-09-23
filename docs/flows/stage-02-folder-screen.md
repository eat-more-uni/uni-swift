# Stage 2 flows: inside a folder

Source: `Uni - all flows.dc.html`, flow 14 (cards 14.1 to 14.6), plus 6.10 to
6.12 for rename and delete, and the folder-sharing entry in
`Uni - handoff for coming soon features.dc.html`. Every card is drawn by
`UniScreen.dc.html` (screen `folder`, and `folders` for delete).

Token names are from `Uni/Uni/Features/Shared/UniTheme.swift`. "No token" marks
a value `UniTheme` does not have.

## Screens

### Folder contents, with actions

One folder's recipes, with buttons to add recipes and share the folder, and a
••• menu for the rest.

### Folder actions sheet

A bottom sheet of everything else you can do to the folder.

### Select recipes

A full-screen picker for adding several recipes to the folder in one pass.

### Rename folder

A bottom sheet with the folder's name, editable.

### Share folder

What tapping Share folder opens. The design and the stage doc disagree on what
this is. See open questions.

### Delete folder

A confirmation dialog. The design only reaches it from the Folders screen in
edit mode.

---

## Folder contents, with actions

### On the screen

1. **Header row**, 12pt side padding:
   - Back chevron, 44pt hit area, 22pt icon in `UniColor.ink1`.
   - Folder name, `UniFont.title1`, and under it the count in `UniFont.meta`
     ("4 recipes", or "Empty").
   - View switch, 34 by 32pt, same treatment as stage 1: selected fill
     `UniColor.terracottaWash`, icon `UniColor.terracottaInk`, unselected icon
     `UniColor.ink3`, pill border `UniColor.hairlineStrong`.
   - ••• button, 40 by 44pt, lucide `ellipsis` in `UniColor.ink1`.
     Accessibility label "Folder actions".
2. **Action row**, `UniSpace.s5` side gutter, 14pt below the header, two
   buttons sharing the width 10pt apart. Each is 42pt tall, a pill
   (`UniRadius.pill`), 1pt `UniColor.hairlineStrong` border, fill
   `UniColor.canvas`, icon and label in `UniColor.ink1` at 14pt medium
   (`UniFont.label`):
   - "Add recipes", lucide `plus`.
   - "Share folder", lucide `share-2`.
3. **Recipes**, gallery or list, as in `stage-01-gallery-list.md`.

### What the cook can do

- **Add recipes.** Opens select recipes.
- **Share folder.** Opens share folder.
- **•••.** Opens the folder actions sheet.
- **Back.** Returns to Kitchen or the Folders screen.
- **Tap a recipe.** Opens it.

### States

- **Empty.** Header and both buttons still show. Below them, "Empty folder" and
  "Drag recipes here from your library." (see stage 1).
- **Loading, error.** Not drawn.

### Copy

| Where | String |
|---|---|
| Buttons | Add recipes, Share folder |
| ••• (accessibility) | Folder actions |
| Count | 4 recipes, or Empty |

---

## Folder actions sheet

### On the screen

A bottom sheet, top corners 20pt (no token), fill `UniColor.canvas`, over a
40% dark scrim, rising over `UniMotion.sheet`. A 36 by 4pt handle in
`UniColor.hairlineStrong`. Then four 56pt rows, each a 19pt icon and a label at
16pt medium, all in `UniColor.ink1`:

1. lucide `list-plus`, "Add from unfiled"
2. lucide `square-check-big`, "Edit what's in here"
3. lucide `pencil`, "Rename folder"
4. lucide `share-2`, "Share folder"

No destructive row.

### What the cook can do

- **Add from unfiled.** Opens select recipes.
- **Edit what's in here.** Also opens select recipes in the design. See open
  questions.
- **Rename folder.** Opens rename folder.
- **Share folder.** Opens share folder.
- **Tap the scrim.** Closes the sheet.

### Copy

| Where | String |
|---|---|
| Rows | Add from unfiled, Edit what's in here, Rename folder, Share folder |

---

## Select recipes

### On the screen

Full screen, over everything. The dock is hidden.

1. **Top bar**, a `UniColor.hairline` rule under it:
   - "Cancel" on the left, 15pt medium, `UniColor.ink3` (no token for 15pt).
   - "Add to Weeknights" centred, 15pt semibold, `UniColor.ink1`.
2. **Section label.** "Unfiled", `UniFont.overline`.
3. **One row per recipe**, a `UniColor.hairline` rule under each:
   - 22pt checkbox, radius 6pt (no token). Checked: fill and border
     `UniColor.teal`, white check. Unchecked: `UniColor.hairlineStrong`
     border.
   - 44pt thumbnail, radius 10pt (no token), `UniColor.surfaceWarm2` when
     there is no cover.
   - Title at 16pt medium in `UniColor.ink1`, meta under it in
     `UniFont.meta`.
4. **Bottom bar**, a `UniColor.hairline` rule above it. One full-width 50pt
   button, radius `UniRadius.md`, fill `UniGradient.cta`, label in white at
   15pt semibold, counting the picks.

### What the cook can do

- **Tap a row.** Toggles it. The button's count changes.
- **Tap the counted button.** Files every pick into the folder and returns to
  the folder.
- **Cancel.** Returns to the folder with nothing filed.

### States

- **Some picked (14.4).** Two of five checked, button reads "Add 2 recipes".
- **None picked, nothing to pick, saving, partial failure.** Not drawn.

### Copy

| Where | String |
|---|---|
| Cancel | Cancel |
| Title | Add to Weeknights (Add to *folder name*) |
| Section | Unfiled |
| Meta samples | Unfiled, Draft |
| Button | Add 2 recipes (Add *n* recipes) |

---

## Rename folder

### On the screen

A bottom sheet, same frame as the actions sheet.

1. **Title.** "Rename folder", `UniFont.title2`.
2. **Name field.** 52pt, radius `UniRadius.md`, fill `UniColor.surfaceWarm`,
   1pt `UniColor.hairlineStrong` border, 16pt medium in `UniColor.ink1`,
   prefilled with the current name. Placeholder "Folder name".
3. **Error line**, only on a duplicate name, 13pt medium in the design's
   danger red (no token). The field border turns the same red.
4. **Buttons**, side by side, 50pt, radius `UniRadius.md`: "Cancel" with a
   `UniColor.hairlineStrong` border, and "Save" filling the rest of the row
   with `UniGradient.cta`, white label.

### What the cook can do

- **Save.** Renames the folder. The header and the Kitchen tile update.
- **Cancel, or the scrim.** Closes with no change.

### States

- **Duplicate name (6.11).** Red border and the error line. The design draws
  this on the create sheet, prefilled "Baking".
- **Empty name, saving.** Not drawn.

### Copy

| Where | String |
|---|---|
| Title | Rename folder |
| Placeholder | Folder name |
| Duplicate error | You already have a folder called Baking. (…called *name*.) |
| Buttons | Cancel, Save |

---

## Share folder

### On the screen, as designed (14.5)

A bottom sheet, same frame.

1. **Title.** "Share Weeknights", `UniFont.title2`.
2. **Body.** `UniFont.bodySmall`, `UniColor.ink3`.
3. **Link box.** Radius `UniRadius.md`, fill `UniColor.surfaceWarm`,
   `UniColor.hairline` border, a lucide `link` in `UniColor.terracottaInk`,
   the URL at 14pt in `UniColor.ink2`, one line, truncated.
4. **Buttons.** "Copy link" filled with `UniGradient.cta`, and "Stop sharing"
   with a `UniColor.hairlineStrong` border.

### What the stage ships instead

A Coming soon sheet, with nothing tappable but dismiss. The handoff doc agrees:
"The Share folder button ships and opens a Coming soon sheet."
`ComingSoonView` shows "Coming soon!" and one sentence.

### Copy

| Where | String |
|---|---|
| Designed title | Share Weeknights (Share *folder name*) |
| Designed body | Anyone with the link can read the 4 recipes in this folder. Drafts stay private. |
| Designed link | uni.app/r/weeknights-9f2 |
| Designed buttons | Copy link, Stop sharing |
| Coming soon headline | Coming soon! |
| Coming soon sentence | Not in the design. See open questions. |

---

## Delete folder

### On the screen

A centred dialog, 24pt from each side, 24pt padding, radius 18pt (no token),
fill `UniColor.canvas`, a heavy shadow, over a 40% dark scrim. It scales in
from 86% over 240ms.

1. **Title**, 19pt semibold, `UniColor.ink1` (no token).
2. **Body**, 15pt regular, `UniColor.ink3`.
3. **Buttons**, stacked, 50pt, radius `UniRadius.md`: "Delete folder" filled
   with the design's danger red (no token), white label; "Cancel" filled with
   `UniColor.surfaceWarm2`, label `UniColor.ink1`.

### What the cook can do

- **Delete folder.** Deletes the folder. Its recipes stay.
- **Cancel, or the scrim.** Closes with no change.

### Copy

| Where | String |
|---|---|
| Title | Delete the folder Baking? (Delete the folder *name*?) |
| Body | The 14 recipes in it stay in your library. Only the folder goes. |
| Buttons | Delete folder, Cancel |

---

## Open questions

- **Share: live sheet or Coming soon.** The design draws a working share sheet
  with a link, Copy link and Stop sharing. `03-stage-02-folder-screen.md` and
  the handoff doc both say Coming soon, because sharing needs the visibility
  model `archive/19-LIMITATIONS.md` has not built. The designed body also
  promises "Anyone with the link can read", which nothing in the schema can
  back: every table is owner-only.
- **Coming soon sentence for sharing.** The handoff gives placeholder sentences
  for Feed, Pantry and social import, but none for folder sharing. The goal it
  states is "a read-only link to a folder". Someone has to write the sentence.
- **Delete is not on the folder screen.** Checkpoint 2.3 deletes the folder
  from the folder screen. The design's ••• sheet has no delete row. It only
  deletes from the Folders screen after Edit. Add a row, or change the
  checkpoint.
- **Edit what's in here has no design.** Both "Add from unfiled" and "Edit
  what's in here" open the same select screen in the prototype. Removal needs
  its own title, preselected members and a counted remove button. None is
  drawn.
- **Unfiled or everything not in this folder.** The select screen lists one
  section, "Unfiled". The stage doc says the picker shows every recipe not
  already in the folder, which includes recipes filed elsewhere. The design's
  rows are also labelled "Draft" and "Unfiled" at once in places, so the meta
  rule is unclear.
- **Add recipes and Add from unfiled are the same action.** Both go to the
  same screen. If the picker shows more than unfiled recipes, the sheet label
  is wrong.
- **Zero picks.** What the button says, and whether it is disabled, with
  nothing selected is not drawn.
- **Partial failure.** Adding loops over one write per recipe. If the third of
  five fails, the design has nothing to say.
- **Rename differs.** Design: a sheet titled "Rename folder" with a "Save"
  button, and the duplicate error inline under the field. Shipped: a system
  alert titled "Rename Folder" with a "Rename" button, and errors in a
  separate "Folder Error" alert.
- **Delete copy differs.** Design: "Delete the folder Baking?", "The 14 recipes
  in it stay in your library. Only the folder goes." Shipped: "Delete
  Baking?", "Recipes in this folder will be kept.", "Delete Folder".
- **Where delete lands.** After deleting from inside a folder, the design does
  not say where you go. The stage doc names this as the likely failure.
- **Token gaps.** `UniTheme` has no danger red, and no token for the 20pt sheet
  corners, the 18pt dialog radius, the 6pt checkbox radius, the 10pt thumbnail
  radius, or the 15pt and 19pt text sizes.
