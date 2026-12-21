# Existing-account email sign-in verification

The visible **Sign in with email** action opens a sheet for an existing Supabase Auth email/password account. It calls the app's existing `supabase.auth.signIn(email:password:)`; `AppView` continues to route on normal Auth events. There is no sign-up, reviewer role, credential fixture in the app, admin key, or permission change. Hosted demo-account provisioning is a separate owner-authorized task.

## Offline form tests

With Swift 6 / Observation available:

```sh
scripts/test-email-sign-in
```

This dependency-free temporary Swift package compiles the actual app model and `UniTests/EmailSignInTests.swift`, using synthetic injected success/failure closures. It covers blank fields, email whitespace trimming, exact password preservation, success cleanup, generic invalid-credential errors, retry/error reset, loading, and duplicate submission while suspended. It does **not** prove the SDK integration, session persistence, SwiftUI layout, or successful real Auth access. The temporary package path is printed and retained for inspection.

## Exact-revision Mac smoke test (not run on the Linux worker)

Use the full candidate head SHA recorded in the PR handoff, not a moving branch or stale TestFlight branch. On an authorized Mac, in a clean, isolated checkout:

```sh
git fetch origin daedalus/testflight-email-signin
# Set EXPECTED_HEAD to the full head SHA from the PR handoff first.
: "${EXPECTED_HEAD:?Set to the full candidate SHA in the PR handoff}"
git switch --detach "$EXPECTED_HEAD"
test "$(git rev-parse HEAD)" = "$EXPECTED_HEAD"
scripts/test-email-sign-in
```

1. Configure only local Supabase Auth and the local backend using the existing ignored development configuration; do not copy production credentials. Use a fresh simulator with no stored Keychain session (uninstalling alone may retain Keychain state). Provision a confirmed **ordinary synthetic** email/password account only in local Auth through supported Auth admin operations; never raw auth-table SQL. Do not log its password.
2. Open `Uni/Uni.xcodeproj`. Run the `Uni` scheme's focused tests below on an available iOS simulator. `Uni Local` currently has no testables, so do not report an empty run as passing. Substitute the simulator's actual UDID:

   ```sh
   xcodebuild test -project Uni/Uni.xcodeproj -scheme Uni \
     -destination 'platform=iOS Simulator,id=SIMULATOR_UDID' \
     -only-testing:UniTests/EmailSignInTests \
     -only-testing:UniUITests/UniUITests/testEmailSignInEntryAndCancelPreserveProviders \
     -resultBundlePath EmailSignIn.xcresult
   ```

3. Fresh launch: confirm Apple, Google, and email actions remain visible, in light/dark mode and at a large Dynamic Type size. Open email, verify secure password entry/autofill, blank-submit disabled, keyboard Next/Go, and Cancel returning to the unchanged provider surface. Capture matched screenshots with the exact SHA; do not capture entered credentials.
4. Enter the synthetic email and an incorrect password: generic failure stays in the sheet; spinner stops; editing and retry work. Disconnect local networking and retry to verify recovery. Restore it, enter the correct password, then submit once (also try double-tap): show loading without duplicate requests; normal library routing should occur. This is the **real SDK/Auth integration check**, not covered by the closure tests.
5. Import a synthetic recipe fixture through the local backend, save it, reopen and verify its content. Sign out, sign back in with email, and confirm the same account's saved recipe remains. Relaunch and verify normal session restoration. Never use “Continue locally” for this journey: it authenticates anonymously and would not exercise email sign-in.
6. Cancel back to the provider surface and verify Apple/Google buttons still respond normally. Actual third-party OAuth completion requires a separately authorized provider/device test; no hosted account access was performed here.

Record simulator/device, OS/Xcode version, exact SHA, actual test count/result bundle, import/save results, and credential-free screenshots. No upload, TestFlight submission, merge, or deployment is authorized by these instructions.
