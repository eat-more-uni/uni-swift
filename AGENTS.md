# Working on Uni

Uni is a native iOS recipe app: SwiftUI in `Uni/`, a FastAPI service in `operations/`, and Supabase migrations and SQL tests in `supabase/`. Read `README.md` for layout and local setup, `CONTEXT.md` for the domain words, and `docs/testing.md` before changing tests or a PR's evidence.

## Rules
- Use the words in `CONTEXT.md`. Do not add feature flags or build-time render variables.
- Put logic where it can be tested on a host: view models, decoders and pure functions in `Uni/UniTests`, API handlers in `operations/tests`, schema and RLS in `supabase/tests`. Use the cheapest layer that can fail for the bug.
- For a bug, add the failing test first, then fix it.
- A migration in `supabase/migrations/` must have a version newer than the latest on `origin/main` (`scripts/check_migrations.py`). It deploys through the `Supabase Preview` check. The hosted Supabase Pro project is production with one real user, so never point a test or script at it.
- Never read, print or commit `Uni/Secrets.xcconfig`, `operations/.env` or any key. The worktree hook links them from the main checkout.
- Name things clearly instead of adding comments or docstrings.

## Checks
Run the ones that apply before you push. See `docs/testing.md` for commands.

| Change | Run |
|---|---|
| Backend | pytest in `operations/tests` |
| Scripts and rules | `python3 scripts/check_rules.py`, `python3 scripts/check_migrations.py`, tests in `scripts/tests` |
| SQL or migrations | `scripts/integration` (needs Docker and local Supabase) |
| Swift or UI | Needs Xcode on a Mac. The VPS cannot build Swift, so say in the PR that it was not compiled |

Merge gates are `Checks` and `Integration`. `Uni Tests` (Swift unit and UI journeys on a hosted macOS runner) is not a gate for now, and Swift tests are skipped until the owner turns them back on.

## Pull requests
- Open PRs as drafts from a branch. Use a worktree, not the main checkout.
- The description gives Before and After, the checks you ran, and what you did not run. A change a person can see brings matching before and after screenshots or a clip, and exact commands under *Try it locally* (`scripts/run-simulator`, `scripts/open-xcode`).
- Use the `blocked` label when a PR cannot go on, and `needs-you` when the owner must decide or look. Either one holds a PR.
- A stack of dependent PRs is linked with `gh stack link <bottom PR> <next PR>`.
- Do not merge unless you have been told to, and never without the gates above on the PR's exact head.
