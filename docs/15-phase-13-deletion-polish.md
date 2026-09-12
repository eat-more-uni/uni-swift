# Phase 13 — Account deletion and polish

**Goal:** a user can leave completely, and the app is usable by people who don't see or tap like I do.

**Prerequisites:** carry-forward from phase 12 — everything else working.

---

## What you build

`app/account.py` and the profile screen.

### `DELETE /v1/account`

Authenticated with the caller's bearer token. This is the **only** place the service-role key is used in the entire project.

1. Verify the token, get the user ID.
2. Remove every object under the `<user_id>/` prefix in `recipe-covers`.
3. `auth.admin.delete_user(user_id)` with the service-role key. The `on delete cascade` chains clear recipes, children, folders, and memberships.
4. Client signs out and returns to `AuthView`.

Order matters: storage first, because once the auth user is gone I have no authenticated path back to those objects.

### Polish

- VoiceOver labels on every icon-only button.
- Dynamic Type at the largest setting must not clip the editor.
- Dark mode legible throughout.
- Every empty state has a call to action, not just text.

---

## ✅ CHECKPOINT 13

*What I do — use a throwaway account with real data in it, not my main one:*

1. Create a recipe with a cover and a folder on the test account.
2. Profile → delete account → confirm → the app returns to sign-in.
3. Dashboard → **Authentication → Users**: the account is gone.
4. Table Editor: no rows for that user in `recipes`, `recipe_ingredients`, `recipe_instructions`, `folders`, or `recipe_folders`.
5. Storage: the `<user_id>/` folder is gone.
6. Sign in fresh with the same email → an empty library, not the old data.

*Pass:* all six. Step 6 matters because a soft-delete that leaves rows behind looks identical to a hard delete until someone signs up again with the same address.

*Then, accessibility:* turn on VoiceOver and navigate the library list and editor. Set Dynamic Type to the largest size and open the editor. Switch to dark mode.

*Pass:* VoiceOver announces something meaningful for every control, nothing is clipped at the largest text size, and dark mode is readable.

---

## Carry-forward block

```
ACCOUNT_DELETION=pass/fail
DATA_FULLY_REMOVED=pass/fail
VOICEOVER=pass/fail
DYNAMIC_TYPE=pass/fail
DARK_MODE=pass/fail
COMMIT=
```

---

## Done

Every checkpoint from phase 0 to here passes on a physical device against the production Supabase project and a deployed FastAPI service. Nothing is publicly readable. Every stale write is rejected with a recoverable conflict, never an overwrite.
