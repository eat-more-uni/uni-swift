# Phase 3 — Auth, magic link first

**Goal:** a complete sign-in loop with the fewest moving parts. Google comes next; Apple follows folders.

**Prerequisites:** carry-forward from phase 2 — schema applied, bundle ID.

---

## What you build

`AuthView.swift`, `AppView.swift`, and the auth-state listener. Follow the tutorial structure exactly: https://supabase.com/docs/guides/getting-started/tutorials/with-swift

Magic link needs no Apple or Google configuration, which is why it goes first — it proves the whole loop before any provider console is involved.

```swift
// AppView.swift
struct AppView: View {
  @State private var isAuthenticated = false

  var body: some View {
    Group {
      if isAuthenticated { LibraryView() } else { AuthView() }
    }
    .task {
      for await state in supabase.auth.authStateChanges {
        if [.initialSession, .signedIn, .signedOut].contains(state.event) {
          isAuthenticated = state.session != nil
        }
      }
    }
  }
}
```

That listener is the entire session management story. No identity module, no token storage, no refresh logic, no keychain code. If you find yourself writing any of those, stop and ask.

`AuthView` uses `signInWithOTP(email:redirectTo:)` plus `.onOpenURL { try await supabase.auth.session(from: $0) }`, exactly as the tutorial shows.

`LibraryView` this phase is a placeholder with a sign-out button. The real one is phase 7.

---

## 🛑 STOP — deep link setup

Tell me to:

1. In Xcode, add a custom URL scheme to the app target under **Info → URL Types**. Suggest `uni`.
2. In the dashboard under **Authentication → URL Configuration**, add `uni://login-callback` to Redirect URLs.

Guide: https://supabase.com/docs/guides/auth/native-mobile-deep-linking?platform=swift

Ask me back for:

- The URL scheme I actually used
- Confirmation the redirect URL is saved in the dashboard

---

## ✅ CHECKPOINT 3

*What I do, on the simulator:*

1. Enter my email, tap sign in → "Check your inbox."
2. Open the email on the same machine, tap the link.
3. The app opens and lands on the Library placeholder.
4. Force-quit and relaunch → still signed in.
5. Sign out → back to `AuthView`.

*Pass:* all five. Step 4 is the one that proves session persistence is Supabase's job and not something you need to write.

*Likely failure:* the link opens Safari and shows a Supabase page instead of returning to the app. That's a scheme mismatch — the Info.plist scheme, the `redirectTo` string, and the dashboard Redirect URL must all agree exactly.

Also confirm: dashboard → **Authentication → Users** now shows my account.

---

## Carry-forward block

```
URL_SCHEME=
REDIRECT_URL=
MY_USER_ID=
MAGIC_LINK=pass/fail
COMMIT=
```
