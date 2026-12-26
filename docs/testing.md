# Testing and verification

Every PR is verified without a person installing the build. Three automatic
suites run on each PR, and one runs daily on `main`.

| Suite | What runs | Data | Where | When |
|---|---|---|---|---|
| **Uni Tests** (fast) | Every Swift unit test and a short list of UI journeys; every journey when the PR changes journeys, fixtures or the project | Fixtures and stubs; no network, no database, no credentials | GitHub Actions (macOS) | Each PR update |
| **Nightly journeys** | Every Swift unit test and every UI journey | As above | GitHub Actions (macOS) | Daily on `main`, or by hand |
| **Checks** | Backend pytest, Xcode Cloud script tests, share-extension JS tests | Fakes (`operations/tests/fake_supabase.py`) and saved pages | GitHub Actions (Linux) | Each PR update and push to `main` |
| **Integration** | SQL tests (RLS, constraints) against a database rebuilt from `supabase/migrations` | Local Supabase (`supabase start`) | GitHub Actions (Linux, Docker) | Each PR update and push to `main` |

Production is never a test target. The hosted Supabase Pro project is
production and is live; local Supabase is the development and test database.
A second hosted project on the free plan is unused; it may be used by hand
locally, but no automatic suite targets it.

## When a test uses a database

Most tests don't. Use the cheapest layer that can fail for the bug:

- **Logic, decoding, view models**: unit tests in `Uni/UniTests` with values,
  in-memory stores or a `URLProtocol` stub.
- **What a person sees and taps**: UI journeys in `Uni/UniUITests`, against the
  fixture dataset. They don't prove anything was saved.
- **API handlers**: pytest in `operations/tests` with the fake Supabase client.
- **Migrations, RLS, constraints, triggers**: SQL tests in `supabase/tests`
  against local Supabase. Only these, the backend-on-Postgres tests and the few
  end-to-end journeys use a database.

## UI journeys

- The test passes a launch argument; `UniApp` composes the normal app with
  fixture services (see `Uni/Uni/PRImportFixture.swift`). Views never check for
  test mode. Fixture code compiles only for Debug simulator builds.
- Drive real controls by accessibility identifier and assert what is visible.
  Don't add test-only views, overlays or counters to product code.
- Fixture responses go through the real `APIClient` and decoders, shaped like
  production responses. Any request the fixture doesn't answer fails, so a
  journey can't reach a real service.
- There is one default dataset. Add data only for a journey that needs it,
  with a comment naming that journey.
- Attach a named screenshot (`attachScreenshot(app, name:)`) at the end of each
  journey. PRs that change UI can use those images as evidence (below).
- A PR that changes a screen no journey reaches adds a journey for it.

### Which journeys run when

`.github/pr-journeys.json` lists the journeys every app PR runs and the paths
that make a PR run all of them. The rest run once a day on `main`, so a break
they catch can already be merged. A failed nightly run opens or comments on the
issue "Nightly journeys failed on main" and keeps its result bundle for 7 days;
fix it before merging more app changes in that area. Start one by hand with
`gh workflow run nightly-journeys.yml`.

## What a PR brings

**Before and after.** A PR that changes anything a person sees shows it: a
screenshot or recording of the same screen and state on `main` (Before) and on
the branch (After). Use a recording for motion, transitions or timing. For a
new screen, Before is the screen it's reached from. Drag files into the PR
description, or run `scripts/pr_evidence.py publish`, which commits downscaled copies to the
`pr-evidence` branch and keeps one comment on the PR. Fixture data only: no real accounts, emails or
credentials on screen. This is a review convention, not a merge gate.

**Try it yourself.** Every PR says, under *Try it locally*, the exact commands
to see the change in a simulator from a fresh worktree of the branch, and what
to tap. If the change needs setup the repo can't already do (seed data, a
fixture mode, a flag), the PR adds a script for it under `scripts/`. Start
from:

```sh
scripts/run-simulator --fixture success   # fixture kitchen, no backend needed
scripts/run-simulator                     # local backend (scripts/run-backend first)
xcrun simctl io booted screenshot after.png
xcrun simctl io booted recordVideo after.mov   # Ctrl-C to stop
```

Run the same commands in a worktree at `origin/main` for Before.

## Run locally

```sh
scripts/verify-ios                     # every unit test and journey, as the nightly run does
scripts/verify-ios -only-testing:UniUITests/PRImportJourneyTests
python3 -m unittest discover -s Uni/ci_scripts/tests
(cd operations && python3 -m pytest -q)
node --test tests/*.test.js
```

`scripts/verify-ios` picks an available iPhone simulator (or
`UNI_SIMULATOR_ID`) and leaves the result bundle and screenshots in
`.build/verify-ios`. It refuses to run unless the active Xcode matches
`.xcode-version`, so a local pass means what a CI pass means.
`UNI_ALLOW_XCODE_MISMATCH=1` runs it anyway, but that result isn't PR evidence.

For targeted UI evidence, see the [Uni verification skill](../.agents/skills/verify-uni/SKILL.md).
Its CLI checks the simulator and pinned Xcode, runs a mapped journey, then records
the tested commit and artifacts as JSON. It does not replace the full fast suite.

## Xcode version

`.xcode-version` pins one Xcode for local runs and every Xcode Cloud workflow.
Set each workflow's Environment to that exact version, never "Latest
Release": Apple moves it without a commit, and a newer Xcode can resolve
packages differently and fail on `Package.resolved` before any test runs.
`scripts/verify-ios` enforces the pin locally; in Cloud, the workflow setting
is the pin.

To upgrade, do it in its own PR: install the new Xcode, change
`.xcode-version`, resolve packages and commit `Package.resolved`, run
`scripts/verify-ios`, then set every workflow's Environment to the new version
before merging.

## Integration

`scripts/integration` refuses any non-local Supabase, rebuilds the local
database from `supabase/migrations` (`supabase db reset`) and runs the SQL tests
in `supabase/tests`. The **Integration** workflow runs it on every PR. To run it
yourself, use any machine with Docker and the Supabase CLI.

## Which checks a PR needs

`.github/check-rules.json` maps each required check to the paths that need it,
plus paths that need none (docs and Markdown). `scripts/check_rules.py` applies
it to a PR's changed files:

- Docs-only PRs need no check.
- App Swift changes (including tests) need only **Uni Tests**; backend, script,
  project, test-plan, UI-test-map and share-extension changes need **Checks**;
  migrations need **Checks** and **Integration**; other SQL needs only
  **Integration**.
- A file the rules don't mention needs every check.

The two GitHub Actions workflows run the script first and skip their work when
the PR doesn't need them; the job still reports success so the check name never
goes missing. The merge job (Daedalus's `uni_auto_merge.py`, kept outside this
repo) reads the rules from `main`, not from the PR, and treats a check the rules
don't require as satisfied (green, skipped or absent). The workflows themselves
run the PR's own copy of the script, so a PR that edits the script or a workflow
can skip its own Actions checks; independent review is the backstop and is
always required. Xcode Cloud can't read the rules; to avoid its builds on
docs-only PRs, add a files-and-folders start condition to the workflow.

## Merging

A PR may merge without Anlon when all of these hold:

- **Uni Tests**, **Checks** and **Integration** are green on the current head.
  A missing check is not a pass unless the rules below don't require it.
- An independent review of that exact head found nothing unresolved.
- It does not carry the `needs-human-review` label. Apply the label when the PR
  needs a manual step: a dashboard change, a new secret, an Xcode Cloud setting,
  or a product decision still open. A Supabase migration is not a manual step:
  it deploys on merge, so label the PR `supabase-change` instead. That label
  records the change and does not block the merge.
- If it is stacked, it is a native GitHub stack (`gh stack link <bottom> ...
  <top>`) and every PR below it meets this list too. Merging a PR in the stack
  merges the PRs below it atomically and GitHub retargets the next PR to
  `main`. A rebase that leaves the PR diff identical keeps the earlier review;
  checks must still pass on the new head. Any other change needs a fresh review.
- The independent review is a native GitHub review by the `uni-code-reviewer`
  app, bound to the exact head. `scripts/uni_auto_merge.py` (Daedalus) posts it
  and merges when the list holds.

Screenshots or clips of visible changes are a review convention, not a merge
gate. UI PRs merge on green checks; Anlon checks them afterwards in TestFlight.
When Xcode Cloud compute runs out, PRs that change no app code can still merge
on **Checks** and **Integration** plus review; app changes wait for compute to
come back.

## Migrations

Merging to `main` deploys `supabase/migrations` to the hosted project through the
Supabase GitHub integration, so a migration is live as soon as its PR merges.

- **Checks** runs `scripts/check_migrations.py` on every PR. It rejects editing
  or renaming a migration already on `main`, a version older than the latest on
  `main`, and destructive statements: dropping a table, column, schema or
  function, truncating, changing a column type, adding NOT NULL, UNIQUE or
  PRIMARY KEY to an existing column, and UPDATE or DELETE without WHERE. A
  destructive migration that is intended carries a `-- allow-destructive:
  <reason>` line and the `needs-human-review` label.
- A PR that adds a migration carries the `supabase-change` label.
- **Migration deploy watch** runs after a push to `main` that changes
  migrations. It waits up to 15 minutes for the Supabase check on that commit
  and opens an issue if it did not succeed. Stop merging migrations until the
  issue is resolved.
- Keep changes additive. Old app builds stay installed, so remove an old column
  or function only in a later PR, after no shipped build uses it.

## Uni Tests runner

The **Uni Tests** workflow runs `scripts/verify-ios` on a GitHub-hosted
`macos-26` runner with the Xcode in `.xcode-version`. Standard runners are free
while the repository is public. If it becomes private again, move the job to a
self-hosted Mac first, or it draws on paid minutes. Screenshots are attached to
the run as the `uni-tests-attachments` artifact for 3 days.

## Xcode Cloud

Xcode Cloud only builds TestFlight. The notes below about its test actions apply
if a Cloud test workflow is turned on again.

The PR workflow runs the `Uni Tests` scheme's Test action with no custom
environment variables. [Apple runs Test][actions] as `build-for-testing`
followed by `test-without-building`. For those two actions
`Uni/ci_scripts/ci_pre_xcodebuild.sh` rejects any service URL or key and
refuses an existing `Secrets.xcconfig` or `Local.xcconfig`, so no credentials
reach the test products. `archive`, `build` and `analyze` (TestFlight) still
require and write the service configuration. Unknown actions fail closed.
`Uni/ci_scripts/tests` checks all of this, plus that `Uni Tests` is the only
scheme that runs tests.

Failed tests are not retried: neither the test plan, the scheme nor the
`Uni Tests` workflow sets a retry. A test that fails once is a failure; a flaky
one gets a card and is fixed or quarantined with a reason.

If Xcode Cloud reports a stale `Package.resolved`, first check that the
workflow uses the pinned Xcode. Then resolve packages on a Mac with that Xcode
(`xcodebuild -resolvePackageDependencies`) and commit only that file's diff. Don't edit pins by hand or turn off [Cloud's lockfile check][deps].

[actions]: https://developer.apple.com/documentation/xcode/configuring-your-xcode-cloud-workflow-s-actions
[deps]: https://developer.apple.com/documentation/xcode/making-dependencies-available-to-xcode-cloud