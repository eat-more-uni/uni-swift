# Uni Social access (S1)

## Client and policy contract

- `social_access()` uses the signed-in caller and returns `{status, rules_version}`. Only `eligible` grants social reads or writes. `needs_enrollment` can invoke enrollment; `signed_out`, `disabled`, `staged_out`, and `suspended` cannot. Unknown responses and request failures do not grant access. `rules_version` is returned only to eligible users or users allowed to enroll.
- `enroll_social_member(requested_handle, requested_name, rules_version, requested_avatar_path?)` returns the member ID. Submit the exact version the cook accepted. Handles are lowercase ASCII, 3–30 letters, digits or underscores after normalization. A handle collision returns `23505`. Replaying the accepted version returns the same ID and retains identity, photo and preferences. Existing profiles keep their handles and names when accepting rules. A legacy invite alone is not acceptance.
- The optional avatar is an existing, actor-owned JPEG object in `social-avatars`, named `<random UUID>.jpg`. It is not a URL or a Kitchen cover. S1 does not open a client upload path; P1 owns optional photo staging in onboarding. A referenced avatar becomes readable to eligible members only.
- `my_social_profile` is the eligible caller's projection, including current recipe and meal defaults. `set_social_audience_defaults(recipe_default, meal_default)` changes those settings only: recipe `private`/`public`, meal `friends`/`public`. First enrollment is `public`/`public`. Neither RPC creates a post or changes any existing recipe or meal.
- F1 and later policy migrations compose `uni_social_private.viewer_is_eligible()` and `uni_social_private.eligible_profile(profile_id)` with relationship, audience and content-moderation rules. The latter excludes accounts that are suspended or otherwise ineligible; it does not replace content moderation. The rollout and allowlist are not reachable through the Data API.
- Authenticated meal and avatar downloads require the same visibility as the row. Listing and new signed social URLs are not allowed. Previously issued signed URLs are outside this policy until they expire; confirm none are outstanding before rollout. Do not issue them using the service role.
- The current publish/preview RPC signatures are unchanged. Both recheck the actor in the database even when called by the service. Only eligible linked recipes can be used for a new publication. The Operations service checks access before using its secret key. An in-flight upload can leave a staged photo if access closes before publication; it has no readable meal row.
- iOS checks the decision on foreground and every 30 seconds while active, when the existing build gate permits it. Account transitions, leaving the active scene, and a denied or failed check remove the prior social view state. Kitchen access does not depend on this decision. P1 owns the onboarding screen; Z1 owns retiring the build gates.

## Rollout default and rollback

- Migration `20261225000000_open_social_rollout.sql` sets `uni_social_private.rollout` to `open` with `rules_version = 1`. A fresh or migrated database therefore returns `needs_enrollment` to every signed-in, non-anonymous account, and enrollment makes it eligible. The app flag `UNI_SOCIAL_FEED` only hides the UI; it does not control this.
- To roll back, run `update uni_social_private.rollout set mode = 'disabled' where singleton;` (or `allowlist` with allowlisted user IDs). Access stops on the next request and Kitchen is unaffected. Existing profiles and enrollments are kept.
- Before rollout, confirm no signed URLs are outstanding and the report, block and account-deletion work is in place.

## Try it locally

Use only a dedicated local Supabase project and a dedicated simulator and build directory. If another project uses the repository defaults, assign a distinct `project_id` and unused local ports in your disposable worktree before running either script. Do not use a hosted project or a shared database.

```sh
scripts/integration
UNI_SOCIAL_MEAL_PUBLISH=YES scripts/run-backend --port 8000
```

On the local test database only, set `uni_social_private.rollout` to `allowlist` with `rules_version = 1`, and add a synthetic cook's Auth ID to `uni_social_private.allowlist`. Under that user's local access token, call `enroll_social_member` with test handle/name and `rules_version: 1`. Leave a second cook off the allowlist. Seed a recipe and an explicitly published meal with a prepared JPEG using the local publisher, not a real account or photo. The pgTAP fixtures show the exact database shapes and status transitions.

In another terminal, point the build override to an untracked xcconfig containing `UNI_SOCIAL_FEED = YES` and `UNI_SOCIAL_MEAL_PUBLISH = YES`. Then run:

```sh
XCODE_XCCONFIG_FILE=/absolute/path/to/local-s1.xcconfig \
  UNI_SIMULATOR_ID="$S1_SIMULATOR_UDID" \
  UNI_DERIVED_DATA="$PWD/.build/social-s1" scripts/run-simulator
```

1. Sign in as the eligible cook. Open Feed, Profile → Meals, and Kitchen → Saved. Open a meal and its recipe. Confirm that the attached photo loads; pending uploads do not.
2. With the same cook and Feed open, set the local rollout to `disabled`. Direct reads and writes should stop immediately on the next request. Background and foreground the app (or wait for the next status check): Feed and Saved must no longer show prior content, and Kitchen still works. Restore `allowlist` for the next step.
3. Sign out and sign in as the staged-out second cook. Their own Kitchen should load; the first cook's gallery, photo and Saved state must not reappear. Repeat the direct Storage HTTP download and signed-URL checks with both synthetic accounts; SQL alone does not exercise Storage's HTTP operation routing.
4. To compare observable UI against baseline, run the same simulator command in the base worktree with its own isolated database, seeded in the comparable pre-change state. Record matched screenshots or a clip at the same screen and state.
