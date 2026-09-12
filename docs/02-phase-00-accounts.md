# Phase 0 — Accounts and tooling

**Goal:** a provisioned Supabase project and a working toolchain. No code this phase.

**Prerequisites:** none. This is the first session.

---

## What happens here

You collect the values the rest of the build depends on, and confirm my toolchain can actually do the work. Nothing else. Do not scaffold the repo, do not write migrations, do not draft Swift.

---

## 🛑 STOP — before you write anything

Tell me to do these, then wait:

1. Create a Supabase project at https://supabase.com/dashboard/new/_ and wait for provisioning to finish. Pick a region near me.
2. Open **Project Settings → API keys** and copy the **Project URL**, the **publishable (anon) key**, and the **service-role key**. Background on the key types: https://supabase.com/docs/guides/getting-started/api-keys
3. Install the Supabase CLI: https://supabase.com/docs/guides/local-development/cli/getting-started
4. Confirm Xcode 16 or later is installed.
5. Check my Apple Developer account status. Paid membership or not — this decides whether Sign in with Apple and physical-device testing are possible at all, and it changes what phase 4 looks like.

Ask me to paste back:

- Project URL
- Publishable key
- Project ref (the subdomain in the project URL)
- Output of `supabase --version`
- Output of `xcodebuild -version`
- Apple Developer: paid / free / unsure

**Do not ask me to paste the service-role key into chat.** It goes into the FastAPI `.env` in phase 5, and I'll add it myself.

---

## ✅ CHECKPOINT 0

*What I do:* open my Supabase project dashboard and the Table Editor.

*Pass:* the project is green/healthy, the Table Editor loads and is empty, and both CLI and Xcode print versions.

*Likely failure:* the project is still provisioning — it can take a couple of minutes. If `supabase --version` isn't found, the CLI install didn't land on my PATH.

---

## Carry-forward block

Print this for me to save:

```
PROJECT_URL=
PUBLISHABLE_KEY=
PROJECT_REF=
SUPABASE_CLI_VERSION=
XCODE_VERSION=
APPLE_DEVELOPER=paid|free
```
