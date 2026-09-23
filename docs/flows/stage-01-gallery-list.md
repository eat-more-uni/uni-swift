# Stage 1 flows: gallery and list

Source: `Uni - all flows.dc.html`, cards 11.1, 11.2, 1.9, 2.1 to 2.9, 6.6,
6.7, 6.8 and 14.1, 14.2. Every card is drawn by `UniScreen.dc.html`, so the
element details below come from that file (screens `lib` and `folder`).

Token names are from `Uni/Uni/Features/Shared/UniTheme.swift`. Where the design
uses a value `UniTheme` has no token for, the element says "no token" and gives
the nearest one. Those gaps are collected under open questions.

## Screens

### Kitchen

Your recipes, with your folders across the top. Opens as a bento gallery or a
list, and you switch between them in the header.

### Folder contents

The recipes filed in one folder, with the same gallery and list switch. Stage 1
touches only the switch and the two layouts. The header actions belong to
stage 2 (`stage-02-folder-screen.md`).

### Filing sheet

A bottom sheet of folders with checkboxes, opened from the bookmark on any tile
or row. It exists here because the gallery and list both carry that bookmark.

---

## Kitchen

### On the screen

Top to bottom:

1. **Title.** "Kitchen", `UniFont.display2`, `UniColor.ink1`. Side gutter
   `UniSpace.s5`.
2. **Recipe count** under the title: "6 recipes". `UniFont.meta`
   (`UniColor.gray`).
3. **View switch**, top right, level with the title. A pill (`UniRadius.pill`)
   with a 1pt `UniColor.hairlineStrong` border holding two icon-only buttons,
   38 by 34pt: gallery (lucide `layout-grid`) and list (lucide `list`). The
   selected one fills with `UniColor.terracottaWash` and its icon is
   `UniColor.terracottaInk`. The other has no fill and a `UniColor.ink3` icon.
   Accessibility labels "Gallery" and "List".
4. **Offline strip**, only when offline. See states.
5. **Search field.** A 44pt pill, fill `UniColor.surfaceWarm`, border
   `UniColor.hairlineStrong`, search icon and placeholder in `UniColor.gray`,
   placeholder at 15pt regular (no token; nearest `UniFont.body`). It is a
   button: tapping it opens Search. Search itself is stage 4.
6. **Folders header.** "Folders" in `UniFont.overline` on the left, "All
   folders" at 13pt medium in `UniColor.terracottaInk` on the right (no token
   for the size; nearest `UniFont.label`).
7. **Folder strip.** A horizontal scroll of tiles, 10pt apart. Each tile is a
   96 by 66pt mosaic, radius `UniRadius.md`, fill `UniColor.surfaceWarm2`,
   1pt `UniColor.hairline` border, split into four cells of member covers with
   2pt gaps. The folder name sits under it at 13pt medium in `UniColor.ink1`,
   one line, truncated. No count on the tile. The strip ends with a dashed
   `UniColor.hairlineStrong` tile of the same size holding a plus and "New" in
   `UniColor.ink3`.
8. **Recipes header.** "Recipes" in `UniFont.overline` on the left, the count
   again ("6 recipes") in `UniFont.meta` on the right.
9. **Drag hint**, only while a recipe is being dragged. See states.
10. **The recipes**, as a gallery or a list.

**Gallery.** Two columns, 12pt apart horizontally and 18pt vertically. Every
fifth tile (the first, sixth, eleventh) spans both columns. Each tile:

- **Cover.** Full-width tiles are 184pt tall, paired tiles 144pt. Radius 14pt
  (no token; between `UniRadius.md` and `UniRadius.lg`). With no cover, the
  fill is `UniColor.surfaceWarm2` with a faint lucide `utensils` icon in
  `UniColor.gray` at 50% opacity.
- **Bookmark**, top right of the cover, inset 8pt. A 34pt circle of frosted
  glass (`UniColor.floatGlass`) holding a lucide `bookmark`. The icon is
  `UniColor.ink1`, or `UniColor.teal` when the recipe is already in a folder.
  Accessibility label "Add to folder".
- **Title** under the cover, 9pt below it. 16pt, medium weight for a finished
  recipe and regular for a draft, `UniColor.ink1`, one line, truncated (no
  exact token; `UniFont.body` is 16pt regular).
- **Meta line** under the title. `UniFont.meta`, one line, truncated. See
  copy for what it shows.
- A draft tile is drawn at 62% opacity.

**List.** One row per recipe, a 1pt `UniColor.hairline` rule under each row
running the full content width. Each row:

- **Thumbnail**, 56pt square (44pt in compact density), radius `UniRadius.md`.
  The empty placeholder matches the gallery's, at 55% opacity.
- **Title**, 16pt (15pt compact), medium for finished and regular for drafts,
  `UniColor.ink1`, one line, truncated.
- **Meta line**, `UniFont.meta`.
- **Bookmark**, a 44pt hit area on the right, 17pt icon, in
  `UniColor.hairlineStrong`, or `UniColor.teal` when filed.
- A draft row's thumbnail and text sit at 62% opacity. The bookmark does not
  dim.
- Rows are 12pt above and below (9pt compact), 14pt between thumbnail and
  text.

Recipes rise in on load, 8pt upward over 240ms, staggered 28ms apart up to the
ninth.

### What the cook can do

- **Tap the gallery or list button.** Switches layout in place. Header and
  folder strip do not move.
- **Tap a tile or row.** Opens the recipe.
- **Tap a bookmark.** Opens the filing sheet for that recipe.
- **Drag a tile or row onto a folder tile.** Files it there. While dragging,
  every folder tile's border turns dashed `UniColor.terracotta` and the drag
  hint appears. Dropping clears both.
- **Tap a folder tile.** Opens that folder.
- **Tap "All folders".** Opens the Folders screen.
- **Tap "New".** Opens the new-folder sheet.
- **Tap the search field.** Opens Search (stage 4).

### States

- **Loading (2.1).** Header, switch and search field show. The folder strip and
  Recipes header do not. Six skeleton rows in list shape whatever the layout:
  a 56pt `UniColor.surfaceWarm2` square at `UniRadius.md`, and two bars at
  `UniRadius.xs`, one 13pt tall at 40 to 70% width and one 10pt tall at 38%.
  They pulse in opacity from 50% to 100% over 1.4s, each 120ms behind the one
  above. No spinner.
- **Empty (1.9).** No folder strip and no Recipes header. A 168pt placeholder
  panel, radius `UniRadius.lg`, `UniColor.hairline` border, diagonal stripes of
  `UniColor.surfaceWarm` and `UniColor.surfaceWarm2`, marked "empty shelf
  illustration" in the design. It stands in for art that does not exist yet.
  Below it, "Nothing here yet" in `UniFont.title1`, then two full-width 52pt
  buttons at `UniRadius.md`: "Write a recipe" filled with `UniGradient.cta`
  in white 16pt semibold, and "Import a link" with a
  `UniColor.hairlineStrong` border.
- **Error (2.6).** A lucide `cloud-off` in `UniColor.gray`, "Couldn't load your
  recipes" in `UniFont.title2`, and a "Try again" pill, 44pt tall,
  `UniColor.hairlineStrong` border. No error detail is shown.
- **Offline (2.7).** Recipes still show. A strip sits under the header, radius
  `UniRadius.md`, fill `UniColor.surfaceWarm2`, with a lucide `wifi-off` in
  `UniColor.ink3` and one line of text at 13pt medium in `UniColor.ink2`.
  Fades in over 180ms. See open questions: this contradicts the limitations
  doc.
- **Dragging.** A banner above the recipes, radius `UniRadius.md`, fill
  `UniColor.terracottaWash`, text in `UniColor.terracottaInk`. Every folder
  tile gets a dashed `UniColor.terracotta` border.
- **Large library (2.4).** Same layout at 212 recipes. The count reads "212
  recipes".
- **Filtered to empty (2.5).** Drawn for the old folder chip row, which Kitchen
  no longer has. See open questions.
- **Compact density.** The prototype has a comfortable and compact switch that
  changes list row size only. Nothing in the app sets it.

### Copy

| Where | String |
|---|---|
| Title | Kitchen |
| Count | 6 recipes (1 recipe for one, by the app's current rule) |
| Search placeholder | Titles, ingredients, tags |
| Folder section | Folders |
| Link to folder screen | All folders |
| New folder tile | New |
| Recipe section | Recipes |
| Switch labels (accessibility) | Gallery, List |
| Bookmark label (accessibility) | Add to folder |
| Meta, imported | smittenkitchen.com |
| Meta, filed | Weeknights |
| Meta, neither | Unfiled |
| Meta, draft | Draft · 2 days ago, or Draft |
| Empty title | Nothing here yet |
| Empty buttons | Write a recipe, Import a link |
| Error title | Couldn't load your recipes |
| Error button | Try again |
| Offline strip | Offline — showing saved copies. |
| Drag hint | Drop on a folder above |
| Untitled recipe | Untitled draft |

### Open questions

- **Bento or even grid.** The design's gallery is a bento: every fifth tile
  full-width at 184pt, the rest paired at 144pt, radius 14pt.
  `02-stage-01-gallery-list.md` asks for two even columns with covers at 4:3
  and radius `UniRadius.md`. Pick one.
- **Titles clip to one line in the design.** Tile and row titles truncate at
  one line. The stage doc names one-line clipping as the likely failure for
  checkpoint 1.2. They cannot both hold.
- **One view setting or one per screen.** Flow 2 says the switch "persists
  across Library, Folders and folder contents", which reads as one shared
  setting. The stage doc says per screen, keyed by screen, and checkpoint 1.3
  tests that. The design does not show two screens in different modes.
- **What the meta line shows.** The design samples imply source domain if
  imported, else the first folder, else "Unfiled", and "Draft" for drafts,
  sometimes with a relative age. The rule is never stated. Which wins for an
  imported recipe that is also filed? Is the age from `updated_at`? The
  shipped row shows a "Draft"/"Published" capsule in orange or green and a row
  of folder chips instead.
- **How a draft is marked.** Design: 62% opacity, regular-weight title, "Draft"
  in the meta line, no colour. Shipped: an orange "Draft" capsule, and a green
  "Published" one for finished recipes. The stage doc asks for a draft to be
  "marked on the tile". Opacity alone may not satisfy that for a cook scanning
  covers.
- **Bookmarks on tiles and rows.** The design puts a bookmark on every tile and
  row that opens the filing sheet. The shipped app has none, and files only by
  drag or from the recipe screen. The stage doc does not mention a bookmark.
  Is it in scope?
- **Glass on a card.** The tile bookmark uses frosted glass. `UniColor.floatGlass`
  says it is for floating chrome only and "never on cards". The bookmark sits
  on a card.
- **Folder tile size.** Design: 96 by 66pt, no count, dashed terracotta border
  on every tile while a drag is live. Shipped: 108pt square with a count line,
  and only the tile under the finger highlights (2pt solid terracotta, scaled
  to 104%).
- **Offline contradicts the limitations doc.** The design's strip reads
  "Offline — showing saved copies." `archive/19-LIMITATIONS.md` says there is
  no offline mode and no caching, so there are no saved copies to show. The
  shipped screen replaces the list with "You're offline" and "Check your
  connection and try again." The design string also uses an em dash. Flow 10's
  prose quotes a different line ("nothing here is current") from the one drawn.
- **Filtered to empty is stale.** Card 2.5 ("Weeknights is empty", "Drag a
  recipe onto a folder, or tap its bookmark.", "All recipes") was drawn for
  the folder chip filter. Turn 2 removed that row from Kitchen. Nothing in the
  current design reaches this state.
- **Empty state differs.** Design: "Nothing here yet", illustration
  placeholder, "Write a recipe" and "Import a link", no folder strip. Shipped:
  "No recipes yet", "Create a recipe to start your kitchen.", one "New recipe"
  button, and the folder strip still showing above it. The illustration is not
  drawn; the design project has no asset for it.
- **Loading differs.** Design: skeleton rows. Shipped: a spinner labelled
  "Loading recipes".
- **Error differs.** Design: "Couldn't load your recipes", no detail. Shipped:
  "Couldn't load recipes" with the error's own description.
- **Density switch.** The prototype has comfortable and compact. No setting in
  the app or the profile design picks between them.
- **Token gaps.** No token for the 14pt tile radius, the 16pt medium row
  title, the 15pt placeholder or the 13pt medium labels. The cover placeholder
  in the design is a CSS stripe standing in for a photo, not an asset.

---

## Folder contents

### On the screen

1. **Header row.** Back chevron (44pt hit area, `UniColor.ink1`), folder name
   ("Weeknights") in `UniFont.title1`, count under it in `UniFont.meta`
   ("4 recipes"), then the view switch at 34 by 32pt, then a ••• button.
   Stage 2 covers the ••• button and the two buttons under this row.
2. **The recipes**, as a gallery or a list, with a `UniSpace.s5` gutter.

**Gallery.** The same bento as Kitchen: every fifth tile full-width at 184pt,
the rest at 144pt, radius 14pt. Each tile is the cover and the title only, 16pt
medium, one line. No bookmark and no meta line.

**List.** 56pt thumbnail at `UniRadius.md`, title at 16pt medium, meta in
`UniFont.meta`, `UniColor.hairline` rule under each row. No bookmark.

### What the cook can do

- **Tap the gallery or list button.** Switches layout.
- **Tap a tile or row.** Opens the recipe.
- **Tap back.** Returns to where the folder was opened from.

### States

- **Empty (6.8).** A lucide `folder-open` in `UniColor.gray`, "Empty folder" in
  `UniFont.title2`, and a line in `UniFont.bodySmall`, `UniColor.ink3`. The
  count under the header reads "Empty".
- **Loading, error.** Not drawn for this screen.

### Copy

| Where | String |
|---|---|
| Count | 4 recipes, or Empty |
| Back (accessibility) | Back |
| Empty title | Empty folder |
| Empty body | Drag recipes here from your library. |

### Open questions

- **Empty copy differs.** Design: "Empty folder", "Drag recipes here from your
  library." Shipped: "Nothing filed here yet", "Drag a recipe onto this folder
  in Kitchen to file it." Once stage 2 ships Add recipes, both lines undersell
  it.
- **Drafts in a folder.** The folder gallery draws no draft treatment, even
  though drafts can be filed. The stage doc wants drafts marked in both
  screens.
- **No drag and no bookmark here.** The folder tiles carry neither. The stage
  doc says "both modes keep recipes draggable onto folder tiles", but a folder
  screen has no folder tiles to drop on. Confirm this applies to Kitchen only.
- **Loading and error** are not drawn for this screen.

---

## Filing sheet

### On the screen

A bottom sheet, top corners 20pt (no token), fill `UniColor.canvas`, over a
40% dark scrim. It rises over 240ms (`UniMotion.sheet`).

1. **Handle.** 36 by 4pt, `UniColor.hairlineStrong`.
2. **Title.** "Add to folders", `UniFont.title2`.
3. **One row per folder.** A 22pt checkbox, radius 6pt (no token), 1.5pt
   border. Checked: fill and border `UniColor.teal` with a white check.
   Unchecked: `UniColor.hairlineStrong` border, no fill. The name at 16pt
   medium in `UniColor.ink1`. A `UniColor.hairline` rule under each row.
4. **New folder.** A 48pt dashed button, `UniColor.hairlineStrong` border,
   radius `UniRadius.md`, plus and label in `UniColor.ink3`.
5. **Done.** A 50pt button, fill `UniColor.ink1`, label in `UniColor.canvas`.

The dock is hidden while the sheet is up.

### What the cook can do

- **Tap a row.** Toggles that folder for this recipe.
- **Tap New folder.** Opens the new-folder sheet.
- **Tap Done, or the scrim.** Closes the sheet. Flow 6 says the recipe's
  bookmark turns teal at once, with no toast.

### Copy

| Where | String |
|---|---|
| Title | Add to folders |
| Button | New folder |
| Button | Done |

### Open questions

- **Writes on tap or on Done.** The design does not say whether each checkbox
  writes when tapped or all of them write on Done. The shipped
  `FolderAssignmentView` is a separate screen titled "Folders".
- **No folders yet.** Not drawn. Shipped says "Create a folder from the Folders
  tab first.", which names a tab that no longer exists.
