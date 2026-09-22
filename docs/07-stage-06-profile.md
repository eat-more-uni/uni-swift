# Stage 6 — Profile

**Goal:** Profile has a photo, a name, stats and settings, the dock icon is
your avatar, and an account can be deleted for real.

**Prerequisites:** carry-forward from stage 5. `flows/stage-06-profile.md`
read. Read `archive/16-phase-14-deletion-polish.md`, which specifies the
deletion endpoint this stage finally builds.

**Design assets:** the default avatar. Pull it from the design project through
the design MCP rather than drawing one.

---

## What you build

Profile is one Sign out row today. It becomes a screen, and account deletion
gets built to the spec that was written and never implemented.

- **Migration.** `profiles(user_id primary key, display_name, handle,
  avatar_path, units, appearance)`, one row per user, owner-only RLS.
- **An `avatars` bucket, public-read.** Avatars must stay readable once the
  feed arrives, which is the one place this differs from covers.
- `Features/Profile/`, taking the code out of `MainTabView.swift`.
- The dock's Profile icon becomes the avatar.
- **Account deletion:** `DELETE /v1/account` in a new
  `operations/app/account.py`, to the spec in
  `archive/16-phase-14-deletion-polish.md`.

**Profile fields stay client-side.** One row, one table. Deletion does not: it
spans every table and both buckets, and it decides whether the request is
allowed. That is FastAPI's, by the split rule.

**Stats come from data already loaded:** recipes, imported
(`sourceURL != nil`), folders.

**Cooked has nothing behind it.** Either drop the tile or add a `cooked_at`
log. That is a product call, not a technical one. Ask before building either.

**Connected accounts renders but routes to Coming soon.**

---

## ✅ CHECKPOINT 6.1 — the profile row

*What I do:*

1. Run the migration. Sign in as a new user and a `profiles` row exists.
2. Set a display name. It saves.
3. Read another user's profile row. Nothing comes back.
4. Force-quit and reopen. The name is still there.

*Pass:* all four.

*Likely failure:* the row is created on first write rather than at sign-up, so
a fresh account has a profile screen with nothing to write into.

---

## ✅ CHECKPOINT 6.2 — the avatar

*What I do:*

1. Set a photo. It appears on Profile.
2. The dock's Profile icon becomes that photo.
3. Force-quit and reopen. Both survive.
4. Open the avatar URL signed out. It loads, because the bucket is public-read.

*Pass:* all four. Step 4 is deliberate and is the one difference from covers.

*Likely failure:* the avatar is uploaded to a private bucket, which works today
and blocks the feed later.

---

## ✅ CHECKPOINT 6.3 — stats and settings

*What I do:*

1. The recipe count matches what Kitchen shows. So do imported and folders.
2. Create a recipe. The count moves.
3. Tap Connected accounts. A Coming soon screen.
4. Change units, force-quit, reopen. The setting held.

*Pass:* all four.

*Likely failure:* stats are counted from a separate query that disagrees with
the store after an optimistic write.

---

## ✅ CHECKPOINT 6.4 — deleting an account

*What I do:*

1. On a throwaway account with recipes, folders, covers and step photos, delete
   the account.
2. You land back at sign-in.
3. In the dashboard: every row for that user is gone, in every table.
4. In the storage browser: every object for that user is gone, in every bucket.
5. Sign in again with the same email. A new, empty account.

*Pass:* all five. Steps 3 and 4 are checked in the dashboard, not in the app.
This is the checkpoint `archive/16-phase-14-deletion-polish.md` already
defines.

*Likely failure:* rows cascade and objects do not, so storage keeps the food
photos of a deleted account.

---

## Carry-forward block

```
PROFILES_TABLE=profiles
AVATARS_BUCKET=avatars
PROFILE_PATH=Uni/Uni/Features/Profile/
COOKED_TILE=dropped|cooked_at-log
ACCOUNT_ENDPOINT=operations/app/account.py
AVATAR_IN_DOCK=pass/fail
STATS_MATCH_KITCHEN=pass/fail
DELETE_REMOVES_ROWS=pass/fail
DELETE_REMOVES_OBJECTS=pass/fail
COMMIT=
```
