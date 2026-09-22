# Stage 2 — Inside a folder

**Goal:** a folder is a place you manage, not just a list you look at. Add
several recipes in one pass, take one out, rename the folder.

**Prerequisites:** carry-forward from stage 1, gallery and list working.
`flows/stage-02-folder-screen.md` read.

**Design assets:** none beyond `UniTheme`.

---

## What you build

`Features/Folders/FolderDetailView.swift` grows a header and a selection mode.

- **Add recipes** and **Share folder** under the header, and a menu for
  add-from-unfiled, edit-what's-in-here, and rename.
- Selection is a full-screen mode with a counted call to action: "Add 3
  recipes". It loops over `setFolder` per pick.
- Edit-what's-in-here is the same mode over current members, and removing is
  `setFolder(assigned: false)`. This is the first way to unfile a recipe
  without opening it.
- Rename reuses `renameFolder`, including the duplicate name error it already
  returns.

**These writes stay on the client.** Several single-table writes are still
single-table writes. Routing a loop through FastAPI would be ceremony. See the
split rule in `archive/01-CONTEXT.md`.

**Share folder opens a Coming soon sheet.** Sharing needs the visibility model,
and a link that does not resolve is worse than saying not yet.

---

## ✅ CHECKPOINT 2.1 — add in one pass

*What I do:*

1. Open a folder, tap **Add recipes**. The picker shows recipes not already in
   it.
2. Select three. The button reads "Add 3 recipes".
3. Confirm. All three are in the folder, and the tile in Kitchen shows the new
   count.
4. Pull to refresh. They are still there.

*Pass:* all four. Step 4 is what separates a real write from optimistic state.

*Likely failure:* the picker lists recipes already in the folder, so adding one
twice hits the primary key on `recipe_folders`.

---

## ✅ CHECKPOINT 2.2 — take one out

*What I do:*

1. In the folder, choose edit-what's-in-here and remove one recipe.
2. It leaves the folder, and it still exists in Kitchen.
3. Its row in Kitchen no longer shows that folder's chip.
4. Pull to refresh. Still out.

*Pass:* all four. Step 2 is the important one.

*Likely failure:* removing the membership deletes the recipe, or the local
state drops it from Kitchen until a reload.

---

## ✅ CHECKPOINT 2.3 — rename, share, delete

*What I do:*

1. Rename the folder. The new name shows in the header and on the Kitchen tile.
2. Rename it to a name you already use. A readable error, not a crash or a
   silent no-op.
3. Tap **Share folder**. A Coming soon sheet, with nothing tappable but
   dismiss.
4. Delete the folder from the folder screen. **The recipes survive**, as
   `archive/12-phase-10-folders.md` requires.

*Pass:* all four. Check step 4 in the Table Editor too: `recipes` unchanged,
`recipe_folders` rows gone.

*Likely failure:* after deleting the folder you are left on a screen for a
folder that no longer exists.

---

## Carry-forward block

```
FOLDER_DETAIL_PATH=Uni/Uni/Features/Folders/FolderDetailView.swift
BULK_ADD=pass/fail
REMOVE_FROM_FOLDER=pass/fail
RENAME_DUPLICATE_HANDLED=pass/fail
DELETE_KEEPS_RECIPES=pass/fail
SHARE_IS_COMING_SOON=pass/fail
COMMIT=
```
