# Phase 12 — Cover images

**Goal:** one private cover per recipe, replaceable, with no orphaned objects.

**Prerequisites:** carry-forward from phase 11 — Apple sign-in working. Folders work and the bucket exists from phase 2.

---

## What you build

`Features/Covers/`, plus the cover slot on detail and the thumbnail on the list.

The `AvatarImage` + `PhotosPicker` pattern in the Swift tutorial is the model to copy: https://supabase.com/docs/guides/getting-started/tutorials/with-swift

Flow: `PhotosPicker` → downscale to max 2048px and JPEG-encode at ~0.8 → upload.

```swift
try await supabase.storage
  .from("recipe-covers")
  .upload(path, data: data, options: .init(contentType: "image/jpeg", upsert: true))
```

- Path is always `<user_id>/<recipe_id>/cover.jpg`. Never a user-supplied filename. The storage policy from phase 2 enforces the first path segment.
- `upsert: true` makes replacement a single call — that's why there's never a second object.
- Removing a cover deletes the object **and** nulls `cover_path`. Both, in that order.
- Reject non-images and anything over 10 MB **before** the upload starts, with a specific message.
- Reads use `createSignedURL(path:expiresIn: 3600)`. There are no public cover URLs.

Reference: https://supabase.com/docs/guides/storage

---

## 🛑 STOP — device required

Photo picking needs a real device with a real photo library, including at least one very large image. Tell me to get on device and confirm before you hand me the checkpoint.

---

## ✅ CHECKPOINT 11

*What I do, on device:*

1. Pick a photo → progress indicator → the cover shows on detail and as a thumbnail in the list.
2. Replace it with a different photo → the new image shows. In dashboard Storage, I see **one** object at `<user_id>/<recipe_id>/cover.jpg`, not two.
3. Remove it → placeholder returns, and the object is gone from Storage.
4. Try a very large file → rejected with a specific message, before any upload progress appears.
5. Sign in as my second test account → no covers, recipes, or folders from the first account are visible anywhere.

*Pass:* all five.

*Likely failures:*
- Step 2 showing two objects means `upsert` isn't set, or the path includes a timestamp/UUID that changes per upload.
- Step 3 leaving the object behind means only `cover_path` was nulled. That object is now unreachable and un-deletable from the app.
- Step 5 is the two-user check again, at the storage layer this time. If a cover from account one appears, the storage policy's `foldername` check isn't matching.

---

## Carry-forward block

```
COVERS_PATH=Uni/Uni/Features/Covers/
STORAGE_PATH_PATTERN=<user_id>/<recipe_id>/cover.jpg
UPLOAD_REPLACE_REMOVE=pass/fail
NO_ORPHANS=pass/fail
TWO_USER_STORAGE_ISOLATION=pass/fail
COMMIT=
```
