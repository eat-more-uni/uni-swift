# Phase 15 — Linking a second sign-in method

**Goal:** a signed-in user can attach the other provider to the account they already have, and the Profile screen shows which providers work.

**Prerequisites:** carry-forward from phase 14. Apple and Google sign-in both working on a device, and a Profile screen to put this on.

---

## The case that already works, and the one that doesn't

Supabase links identities automatically when they share a verified email address. Apple and Google on the same address are already one user, and nothing in this phase changes that.

Apple's Hide My Email breaks the match. The relay address never equals the Google address, so the same person signing in both ways gets two users, two libraries, and no way across.

This phase fixes that going forward: attach the second provider to the account you are already signed into, before a second account exists.

It does not merge two accounts that already exist. That needs a service-role endpoint that reassigns five tables plus every object under `recipe-covers/<user_id>/`, resolves the `unique (user_id, name)` collision on `folders`, and deletes the losing auth user in an order that does not trip the `on delete cascade`. Roughly four times the code in this phase, and worth building only if real users turn out to be split. Add it to `19-LIMITATIONS.md` as an accepted gap, not a TODO.

---

## What you build

### Manual linking, enabled

`linkIdentityWithIdToken` returns 422 until manual linking is on. Set `enable_manual_linking = true` under `[auth]` in `supabase/config.toml`, and see the STOP block for the dashboard.

### One reusable path to a credential

`AuthView` currently runs each provider's native flow and finishes with `signInWithIdToken`. Linking needs the same flow to finish with a different call, so split the flow from the call: a function per provider that returns `OpenIDConnectCredentials`, and two callers.

`appleCredentials` and `googleCredentials` are already the right shape. Keep them. No protocol, no provider enum with a switch, no manager object. Two functions and two call sites.

```swift
try await supabase.auth.linkIdentityWithIdToken(credentials: credentials)
```

That is `linkIdentityWithIdToken` from supabase-swift 2.55.2, and it takes the ID token you already have. The native Apple sheet and the Google sheet stay exactly as they are. Do not reach for `linkIdentity(provider:)`, which opens a browser and would need redirect handling you don't have.

Apple hands back a full name only on the first authorization for that Apple ID, so a link usually returns nothing. Write `full_name` to user metadata only when Apple actually sends one. Overwriting a good name with an empty one is the bug here.

### Profile: sign-in methods

Call `userIdentities()`. Show each attached provider with the email it carries, and a row for each provider not yet attached.

Removing a method is `unlinkIdentity(_:)`. Offer it only when two or more identities remain attached, because Supabase rejects the removal of the last one and the raw error tells the user nothing.

Call the section **Sign-in methods**. "Linked accounts" promises joining two accounts, which is the thing this cannot do.

---

## The part to get right: telling the truth without a wall of warnings

Linking is one tap and usually works. The failure is narrow and specific: the provider the user picked already has its own Uni account, `linkIdentityWithIdToken` fails with `identity_already_exists`, and there is no merge.

Two bad ways to handle that. One is a scary confirmation sheet in front of every link, which taxes the many to warn the few. The other is dumping the raw error, which reads as a bug and leaves the user stuck.

Put the weight on the failure, keep the happy path light:

- **Before the tap,** one quiet line under the provider rows. "Add another way to sign in to this account." Nothing about merging, because at this point nothing has gone wrong.
- **On `identity_already_exists`,** a full explanation in place of the error text. That Apple ID or Google account has its own Uni library. The two can't be combined. The recipes in it are still there.
- **Give the dead end an exit.** The failure state offers "Sign out and use that account instead," which signs out and returns to `AuthView`. A user who learns their recipes are on the other account should reach them in one tap, not be told to figure it out.
- **After a link succeeds,** say which method was added and that it now opens this same library. A silent success leaves people wondering whether to try again.

The rule underneath: the app explains the constraint at the moment the constraint bites, and never before.

---

## Tests

Two pure functions, in `UniTests`, no device and no network:

- `unlinkIdentity` is offered only when two or more identities are attached.
- The addable-provider list is the supported providers minus the attached ones.

Add both to the Swift section of `18-TESTING.md`. Nothing else here is testable without a human holding a phone, which is what the checkpoint is for.

---

## 🛑 STOP: manual linking in the dashboard

1. Supabase dashboard → **Authentication → Sign In / Providers** → enable **Allow manual linking**.
2. Confirm you have a second Apple ID or Google account to test with, or use Hide My Email on your existing Apple ID against a Google account on a different address.

Ask me back for:

- Confirmation manual linking is enabled
- Confirmation you have two provider accounts on different email addresses

---

## ✅ CHECKPOINT 15

**Physical device. The two provider accounts must use different email addresses, or Supabase has already linked them and there is nothing to see.**

*What I do:*

1. Sign in with Google. Create one recipe so the library is not empty.
2. Profile → Sign-in methods → add Apple. The native Apple sheet appears, and the screen comes back showing both providers.
3. Dashboard → **Authentication → Users**: one user, two identities. Not two users.
4. Sign out. Sign in with Apple. The same recipe is there.
5. Remove Google from Sign-in methods. It disappears, and Apple offers no remove control.
6. On a second, throwaway account: sign in with Google, then try to add an Apple ID that already has its own Uni account. The screen explains that the two can't be combined and offers to sign out and switch.

*Pass:* all six. Step 4 is the one that matters. Step 6 is the one people skip, and it's the only failure path users will actually hit.

*Likely failures:*

- The link returns 422. Manual linking is off in the dashboard, or the config change never reached the project.
- The link succeeds but signing in with the added provider lands on an empty library. A second user was created, which means the credential went to `signInWithIdToken` instead of `linkIdentityWithIdToken`.
- The Apple row shows no email. Hide My Email is doing its job. Show the relay address rather than a blank.

To retest Apple's first-authorization path, revoke Uni under iPhone Settings → Apple ID → Sign in with Apple.

---

## Carry-forward block

```
MANUAL_LINKING_ENABLED=pass/fail
LINK_APPLE_TO_GOOGLE=pass/fail
SIGN_IN_WITH_LINKED_PROVIDER=pass/fail
UNLINK_GUARD=pass/fail
ALREADY_CLAIMED_EXPLANATION=pass/fail
COMMIT=
```
