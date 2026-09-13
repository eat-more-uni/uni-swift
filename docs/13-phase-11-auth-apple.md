# Phase 11: Apple sign-in

**Goal:** native Sign in with Apple working on a physical device.

**Prerequisites:** carry-forward from phase 10: folders working, bundle ID, and paid Apple Developer membership.

---

## What you build

Add `SignInWithAppleButton` to `AuthView`. Generate a raw nonce, SHA-256 it into `ASAuthorizationAppleIDRequest.nonce`, and pass the raw nonce to Supabase with Apple's ID token:

```swift
try await supabase.auth.signInWithIdToken(
  credentials: .init(provider: .apple, idToken: idToken, nonce: nonce)
)
```

Apple returns the user's full name only on the first sign-in for that Apple ID. Capture it from the native credential and save it to user metadata immediately. Full guide: https://supabase.com/docs/guides/auth/social-login/auth-apple

Google sign-in was development-only until this phase. Apple and Google can ship together after this checkpoint passes.

---

## 🛑 STOP: Apple configuration

Walk me through https://supabase.com/docs/guides/auth/social-login/auth-apple:

1. Enable the **Sign in with Apple** capability on the Uni target in Xcode.
2. Register the App ID and enable Sign in with Apple in the Apple Developer console.
3. Create a Services ID and associate it with the App ID.
4. Create a key in the Keys section and download the `.p8` file. It downloads once. Store it securely; losing it requires revoking the key and starting again.
5. Use the secret-key generator on the Supabase guide page. Paste the generated secret and the Services ID into the dashboard's Apple provider page.

Ask me back for:

- Team ID
- Service ID
- Confirmation the Apple provider is enabled in the dashboard

---

## ✅ CHECKPOINT 11

**Physical device, not the simulator.**

*What I do:*

1. Sign in with Apple. It completes and lands in the app.
2. Sign out. Sign in with Google. It completes and lands in the app.
3. Dashboard → **Authentication → Users** shows both accounts with the correct provider listed for each.

*Pass:* all three.

*Likely failures:*

- Apple returns an invalid-client error. The Service ID or secret in the dashboard does not match the App ID.
- The first Apple sign-in succeeds but no name is saved. The native credential's full name was not captured before that first authorization ended.

To retest Apple's first-sign-in path, revoke Uni under iPhone Settings → Apple ID → Sign in with Apple.

---

## Carry-forward block

```
APPLE_TEAM_ID=
APPLE_SERVICE_ID=
APPLE_SIGNIN=pass/fail
GOOGLE_SIGNIN=pass/fail
TEST_DEVICE=
COMMIT=
```
