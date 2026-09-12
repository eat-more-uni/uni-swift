# Phase 4 — Apple and Google sign-in

**Goal:** both native providers working on a physical device.

**Prerequisites:** carry-forward from phase 3 — working magic link, bundle ID, Apple Developer status.

This phase is mostly console configuration. Expect several STOPs. Apple requires a **paid** Developer membership; if I said free or unsure in phase 0, raise that now before we start.

---

## What you build

Two buttons in `AuthView` and the token handoff for each. Both providers end at the same Supabase call:

```swift
try await supabase.auth.signInWithIdToken(
  credentials: .init(provider: .apple, idToken: idToken, nonce: nonce)
)
```

**Apple** — `SignInWithAppleButton`. Generate a raw nonce, SHA-256 it into `ASAuthorizationAppleIDRequest.nonce`, pass the **raw** value to Supabase. Apple returns the user's full name **only on the very first sign-in** for a given Apple ID — capture it into user metadata then or never. Full guide: https://supabase.com/docs/guides/auth/social-login/auth-apple

**Google** — `GoogleSignIn-iOS` for an ID token, then the same call with `provider: .google`. Full guide: https://supabase.com/docs/guides/auth/social-login/auth-google

App Review requires Sign in with Apple once Google is offered, so both ship together or neither does.

---

## 🛑 STOP — Apple configuration

Walk me through https://supabase.com/docs/guides/auth/social-login/auth-apple :

1. Enable the **Sign in with Apple** capability on the target in Xcode.
2. Register the App ID and enable the capability in the Apple Developer console.
3. Create a **Key** in the Keys section and download the `.p8`. It downloads **once, ever** — if I lose it I have to revoke and start over.
4. Use the secret-key generator on that doc page, then paste the result plus the Service ID into the dashboard's Apple provider page.

Ask me back for:

- Team ID
- Service ID
- Confirmation the Apple provider is enabled in the dashboard

---

## 🛑 STOP — Google configuration

Walk me through https://supabase.com/docs/guides/auth/social-login/auth-google :

1. Create a Google Cloud project and configure the OAuth consent screen.
2. Create an **iOS** client ID and a **web** client ID.
3. Add the Supabase callback URL to Authorized redirect URIs.
4. Paste the client IDs into the dashboard's Google provider page. **If there are several, the web client ID goes first in the list** — this trips people up.
5. Add `GoogleSignIn-iOS` via SPM, and add the reversed client ID as a URL scheme on the target.

Ask me back for:

- iOS client ID
- Web client ID
- Confirmation the Google provider is enabled

---

## ✅ CHECKPOINT 4

**Physical device, not the simulator.**

*What I do:*

1. Sign in with Apple → completes, lands in the app.
2. Sign out. Sign in with Google → completes, lands in the app.
3. Dashboard → **Authentication → Users** shows both accounts with the correct provider listed for each.

*Pass:* all three.

*Likely failures:*
- Apple returns an error about an invalid client → the Service ID or secret key in the dashboard doesn't match the App ID.
- Google succeeds natively but Supabase rejects the token → client ID ordering in the dashboard field.

*Note for me:* to re-test Apple's first-sign-in path (the only time a full name is returned), revoke the app under iPhone Settings → Apple ID → Sign in with Apple.

---

## Carry-forward block

```
APPLE_TEAM_ID=
APPLE_SERVICE_ID=
GOOGLE_IOS_CLIENT_ID=
GOOGLE_WEB_CLIENT_ID=
APPLE_SIGNIN=pass/fail
GOOGLE_SIGNIN=pass/fail
TEST_DEVICE=
COMMIT=
```
