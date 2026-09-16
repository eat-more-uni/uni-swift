# Uni build docs — how to use this set

This is a recipe app built in 16 phases. Each phase is one document, one working session, one thing you can see with your own eyes at the end.

## The rule

**Paste `01-CONTEXT.md` first in every new session. Then paste exactly one phase doc. Nothing else.**

The context doc is short on purpose — it's the architecture and the rules, and it stays true for the whole build. The phase doc is the work. Giving an agent five phases at once is how you get a half-finished phase 3 buried under a broken phase 7.

## Carrying state between sessions

Each phase ends with the agent printing a **carry-forward block**: the values, commits, and decisions the next phase needs. Save it. Paste it after `01-CONTEXT.md` when you start the next phase.

If you lose one, the next phase doc lists what it needs under **Prerequisites**, and you can reconstruct it from the dashboard.

## Order

| Doc | Phase | You'll see |
|---|---|---|
| `02-phase-00-accounts.md` | Accounts and tooling | An empty project dashboard |
| `03-phase-01-xcode.md` | Xcode project and client | Two rows in the simulator |
| `04-phase-02-schema.md` | Schema, RLS, storage | Five tables, two-user isolation |
| `05-phase-03-auth-magic-link.md` | Magic link sign-in | A full sign-in loop |
| `06-phase-04-auth-google.md` | Google sign-in | Google authentication in the app |
| `07-phase-05-fastapi.md` | FastAPI skeleton | `200` with your user ID |
| `08-phase-06-recipe-writes.md` | Write endpoints | Six `curl` calls, correct versions |
| `09-phase-07-library-list.md` | Models, store, list | Your recipe in the app |
| `10-phase-08-editor.md` | Editor, publish, conflict | Typed text survives a conflict |
| `11-phase-09-detail-delete.md` | Detail and delete | Cascade confirmed |
| `12-phase-10-folders.md` | Folders | Delete a folder, keep recipes |
| `13-phase-11-auth-apple.md` | Apple sign-in | Both providers on device |
| `14-phase-12-covers.md` | Cover images | One object, not two |
| `15-phase-13-import.md` | URL import | Blocked addresses, real import |
| `16-phase-14-deletion-polish.md` | Account deletion, polish | Everything gone |
| `17-phase-15-auth-linking.md` | Linking a second sign-in method | One user, two providers |

`18-TESTING.md`, `19-LIMITATIONS.md`, and `20-RENDER.md` are appendices. Read
them; don't paste them as phases.

## If a checkpoint fails

Say so and stop. Don't move to the next doc. The checkpoints are ordered so a failure is cheap to fix now and expensive to fix later — a broken RLS policy found in phase 2 is a five-minute fix, and the same policy found in phase 12 means re-testing every screen.
