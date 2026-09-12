# Phase 1 — Xcode project and the Supabase client

**Goal:** the app builds, talks to my Supabase project, and displays real rows from it.

**Prerequisites:** carry-forward from phase 0 — project URL, publishable key.

---

## What you build

- The repo skeleton (`Uni/`, `operations/`, `supabase/`, `.gitignore`, `README.md`).
- `Uni/Uni/Supabase.swift` and a `Secrets.xcconfig` template.

You cannot create the Xcode project or add a package dependency. I do those.

Follow the quickstart: https://supabase.com/docs/guides/getting-started/quickstarts/ios-swiftui

```swift
// Supabase.swift
import Supabase

let supabase = SupabaseClient(
  supabaseURL: URL(string: Secrets.supabaseURL)!,
  supabaseKey: Secrets.supabasePublishableKey
)
```

Both values come from the `.xcconfig` so they aren't committed. The publishable key is safe on-device because RLS is the real boundary.

---

## 🛑 STOP — Xcode work

Tell me to:

1. Xcode → New Project → iOS → App, SwiftUI, name `Uni`, place it at `Uni/`.
2. File → Add Package Dependencies → `https://github.com/supabase/supabase-swift`. Add the **Supabase** product to the app target. Instructions: https://developer.apple.com/documentation/xcode/adding-package-dependencies-to-your-app
3. Add the `Secrets.xcconfig` you generated and set it on the target's build configurations.
4. Confirm `Secrets.xcconfig` is in `.gitignore`.

Ask me back for:

- The bundle identifier
- Confirmation the package resolved without errors

---

## ✅ CHECKPOINT 1

Build the smallest possible proof that the client is wired up — this is the quickstart's `instruments` example with a different name.

Give me:

1. A throwaway SQL snippet for the SQL Editor creating a two-row `ping` table with a policy allowing anonymous read.
2. A `ContentView` that fetches it with `.task` and shows it in a `List`.

*Pass:* the simulator shows two rows.

*Likely failures:*
- Empty list, no error → RLS is blocking. The policy didn't apply or the grant is missing.
- Network/decode error → the URL or key in the xcconfig is wrong, or the xcconfig isn't attached to the build configuration.

Then tell me to drop the `ping` table. It exists only to prove the wiring.

---

## Carry-forward block

```
BUNDLE_ID=
SUPABASE_SWIFT_VERSION=
XCCONFIG_PATH=
COMMIT=
```
