# Stage 5 — Ingredient and step photos

**Goal:** a photo on an ingredient or a step, which survives a save, travels
with a reordered step, and leaves nothing behind when the recipe is deleted.

**Prerequisites:** carry-forward from stage 4. `flows/stage-05-step-photos.md`
read. Read `archive/14-phase-12-covers.md`, because this reuses its pattern,
and `archive/19-LIMITATIONS.md`, which reserved this change.

**Design assets:** none beyond `UniTheme`.

---

## What you build

The additive change the schema was left room for. `image_path` already exists
on both child tables and is always NULL.

- A `recipe-steps` private bucket with the same
  `(storage.foldername(name))[1] = auth.uid()` policy as covers.
- A path convention under `<user_id>/<recipe_id>/`.
- `CoverUpload` and `RecipeCoverImage` reused nearly unchanged, for upload and
  signed-URL display.

**Photo uploads stay client-side.** One object, one row. See the split rule.

### Decide the path before you write the upload

This is the one place this stage can leave orphaned objects, and it is not
obvious.

`_replace_children` deletes and re-inserts child rows on every save, so child
ids are **not stable across writes**. A path of
`<user_id>/<recipe_id>/<child_id>.jpg` points at a row that will not exist
after the next save.

Two ways out:

1. Key the storage path on position: `<user_id>/<recipe_id>/step-3.jpg`.
   Simple, but reordering steps has to move objects.
2. Make the replace an upsert on `(recipe_id, position)` so ids survive.
   More work in `recipes.py`, and reordering then keeps the photo without
   touching storage.

Pick one, write down which, and say why in the carry-forward block. Do not
start the upload path until this is decided.

---

## ✅ CHECKPOINT 5.1 — the bucket

*What I do:*

1. Create the bucket and the policy. Upload an object as user A.
2. Read it as user B. Refused.
3. Read it as user A through a signed URL. It loads.

*Pass:* all three.

*Likely failure:* the policy is copied from covers but the bucket name is not
changed, so both features write into one bucket.

---

## ✅ CHECKPOINT 5.2 — photos that stay

*What I do:*

1. Add a photo to ingredient 3 and a photo to step 1. Save.
2. Reopen the recipe. Both are there.
3. Edit the title and save again, without touching the photos. Both are still
   there.

*Pass:* all three. Step 3 is the one that catches the unstable-id trap.

*Likely failure:* the second save re-inserts the child rows and the photos
point at ids that no longer exist, so they vanish on the next open.

---

## ✅ CHECKPOINT 5.3 — reorder and delete

*What I do:*

1. Reorder the steps. Each photo travels with its text, not its position.
2. Delete a step that has a photo. The object goes too, or is swept.
3. Delete the recipe. Nothing for it is left in the bucket.

*Pass:* all three. Check step 3 in the storage browser, not in the app.

*Likely failure:* deleting the recipe cascades the rows and leaves every object
behind, which nothing will ever clean up.

---

## Carry-forward block

```
BUCKET=recipe-steps
PATH_STRATEGY=position|stable-id
PATH_CONVENTION=
PHOTOS_SURVIVE_RESAVE=pass/fail
PHOTOS_FOLLOW_REORDER=pass/fail
DELETE_LEAVES_NO_OBJECTS=pass/fail
COMMIT=
```
