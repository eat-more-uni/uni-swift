# Stage 1 — Gallery and list

**Goal:** Kitchen and a folder each show their recipes as rows or as a photo
gallery, your choice, and the rows finally look designed.

**Prerequisites:** the dock and Kitchen's folder strip are in. `flows/stage-01-gallery-list.md`
exists and you have read it.

**Design assets:** none beyond `UniTheme`. If a cover placeholder is needed,
pull it from the design project through the design MCP rather than drawing one.

---

## What you build

One grid, shared by both screens, and a toggle that remembers itself per
screen.

- `Features/Shared/RecipeGrid.swift`: two columns, covers at 4:3, radius
  `UniRadius.md`, title and metadata in a tight strip beneath. The design calls
  this the magazine effect: airy photo, dense caption.
- `Features/Shared/RecipeRows.swift`: the row list, lifted out of
  `LibraryView` and given the spacing, hairlines and hit targets it never got.
- A segmented toggle in the header of Kitchen and of a folder.
- Both modes keep recipes draggable onto folder tiles.

**The mode is per screen, not global.** A folder of twelve desserts wants the
gallery; a kitchen of three hundred recipes may not. Persist each with
`@AppStorage`, keyed by screen, not by folder.

**Drafts stay legible in the gallery.** A draft is marked on the tile, not only
in the row. A cook scanning covers must still see what is unfinished.

---

## ✅ CHECKPOINT 1.1 — rows, redesigned

*What I do:*

1. Open Kitchen. The rows are evenly spaced, hairlines sit under the text and
   not under the cover, and a whole row is tappable.
2. Tap a row. The recipe detail opens.
3. Drag a row onto a folder tile. The tile highlights and the recipe files.
4. Switch to dark mode. Hairlines and text are legible.

*Pass:* all four, and nothing about the row moved when you scrolled.

*Likely failure:* the tap target shrinks to the text when the row is rebuilt.
Tapping the cover must work too.

---

## ✅ CHECKPOINT 1.2 — the gallery

*What I do:*

1. Switch Kitchen to gallery. Covers fill the screen two across.
2. A recipe with no cover shows a placeholder, not a blank hole, and its title
   is still readable.
3. A draft is marked on its tile.
4. Long-press and drag a tile onto a folder tile. It files.

*Pass:* all four. Step 2 is the one to check with a recipe you have never given
a photo.

*Likely failure:* titles clipped to one line, so two recipes that differ only
after 20 characters look identical.

---

## ✅ CHECKPOINT 1.3 — the toggle remembers

*What I do:*

1. Set Kitchen to gallery. Open a folder; it is in rows.
2. Set the folder to gallery, go back to Kitchen. Kitchen is still in gallery.
3. Set Kitchen back to rows, open the folder. The folder is still in gallery.
4. Force-quit and reopen. Both are as you left them.

*Pass:* all four. Step 3 is the one that catches a single shared setting.

*Likely failure:* one `@AppStorage` key for both screens, so changing either
changes both.

---

## Carry-forward block

```
GRID_PATH=Uni/Uni/Features/Shared/RecipeGrid.swift
ROWS_PATH=Uni/Uni/Features/Shared/RecipeRows.swift
MODE_KEYS=
ROWS_REDESIGNED=pass/fail
GALLERY_WORKS=pass/fail
DRAG_WORKS_IN_BOTH_MODES=pass/fail
MODE_PERSISTS_PER_SCREEN=pass/fail
COMMIT=
```
