# Phase 4: Google sign-in

**Goal:** native Google sign-in working in the app.

**Prerequisites:** carry-forward from phase 3: working magic link and bundle ID.

---

## What you build

One Google button in `AuthView` and the ID-token handoff to Supabase:

```swift
try await supabase.auth.signInWithIdToken(
  credentials: .init(
    provider: .google,
    idToken: idToken,
    accessToken: accessToken,
    nonce: nonce
  )
)
```

Use `GoogleSignIn-iOS` to obtain the ID and access tokens. Route incoming
Google callback URLs through `GIDSignIn` before handling magic-link URLs.
Generate a nonce for each attempt. Pass its lowercase-hex SHA-256 hash to
Google, then pass the original value to Supabase.
Full guide: https://supabase.com/docs/guides/auth/social-login/auth-google

This phase is suitable for development, but not release by itself. App Review requires Sign in with Apple when Google sign-in is offered. Apple is phase 11, and both providers must ship together.

---

## 🛑 STOP: Google configuration

Walk me through https://supabase.com/docs/guides/auth/social-login/auth-google:

1. Create a Google Cloud project and configure the OAuth consent screen.
2. Create an **iOS** client ID for bundle ID `com.eatmoreuni.uni.Uni` and a **web** client ID.
3. Add the Supabase callback URL from the dashboard's Google provider page to the web client's Authorized redirect URIs.
4. Paste both client IDs and the web client secret into the dashboard's Google provider page. **Put the web client ID first in the client ID list.**
5. In Xcode, add `https://github.com/google/GoogleSignIn-iOS` through File → Add Package Dependencies. Add the `GoogleSignIn` product to the Uni target.
6. Add the reversed iOS client ID as another URL scheme on the Uni target.

Ask me back for:

- iOS client ID
- Web client ID
- Confirmation the Google provider is enabled
- Confirmation the package resolved without errors

---

## ✅ CHECKPOINT 4

*What I do:*

1. Sign in with Google. It completes and lands in the app.
2. Sign out, then sign in with Google again. It completes and lands in the app.
3. Dashboard → **Authentication → Users** shows the account with Google listed as its provider.

*Pass:* all three on the simulator. Repeat on a physical device before release.

*Likely failure:* Google succeeds natively but Supabase rejects the token. The web client ID is probably not first in the dashboard's client ID list.

---

## Carry-forward block

```
GOOGLE_IOS_CLIENT_ID=1016292720215-13aqhhb4hbha9f007pl4krgg0hgvlue5.apps.googleusercontent.com
GOOGLE_WEB_CLIENT_ID=1016292720215-ooboo52ocpv6e8bd9qbdte18i927d8i7.apps.googleusercontent.com
GOOGLE_SIGNIN=pass
TEST_DEVICE=simulator
COMMIT=b94edf3
```
