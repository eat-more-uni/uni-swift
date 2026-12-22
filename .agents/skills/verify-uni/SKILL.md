---
name: verify-uni
description: Use when verifying Uni iOS changes. Run mapped journeys.
---

# Verify Uni

Use the exact-head Xcode Cloud `Uni Tests` check as the default automated evidence. It runs the unit and fixture XCUITest suites without automatic retries and does not require the Mac to be online. Use this skill for targeted troubleshooting, checks missing from CI, or matching screenshots for UI changes. A green CI result does not replace independent review or prove behavior the suite does not cover.

Use the repository's CLI on a Mac with the Xcode version pinned in `.xcode-version`, Python 3.9 or later, and an available iPhone simulator. Use a clean checkout at the exact commit under review, without service environment variables, `Uni/Secrets.xcconfig`, or `Uni/Local.xcconfig`. If your worktree hook links service configuration, use a separate fresh clone. Pick a dedicated simulator from `xcrun simctl list devices available`; do not drive a device someone else is using. If the Mac is unavailable, report the local journey as blocked rather than substituting a build or inferring a pass from CI.

## Doctor and launch

```sh
python3 scripts/verify_uni.py doctor --simulator "$UNI_SIMULATOR_ID"
```

Set `UNI_SIMULATOR_ID` to the chosen simulator UUID first. `doctor` reports Xcode, simulator, commit, and checkout cleanliness without booting the simulator. A clean checkout is required to run. `run` uses `scripts/verify-ios` to build, launch, and drive the fixture app through XCUITest. No backend or app sign-in is needed.

## Drive

Pick the affected user path from the [feature map](features/README.md). `python3 scripts/verify_uni.py list` shows the selectable journeys and expected attachments without requiring a simulator. Run `python3 scripts/verify_uni.py run <journey>` with the simulator set above; use `run all` to collect all mapped fixture journeys in one invocation. `all` means the CLI map, not every product path. Use the coverage gaps in the map to pick separate checks. Do not bypass the UI with state setters or production data. Keep the full fast suite in Xcode Cloud and use `scripts/integration` separately when the change needs real local database evidence.

## Evidence and cleanup

A run emits JSON on stdout and writes `evidence.json` in a fresh directory under `.build/verification`. `passed` requires every mapped test to pass on its first attempt and the required screenshots to exist. `blocked` is nonzero; inspect `run.log` and the `.xcresult` if present. Share the tested commit, outcomes, and relevant fixture screenshots with the reviewer, not raw logs or complete result bundles by default. Paths in `evidence.json` are relative to its containing directory. For a UI change, run the same journey at base and head on the same device and compare the matched screenshots; never label head-only artifacts as before and after. If a base cannot run the same journey, say so and capture equivalent baseline evidence separately.

## Publishing screenshots to a PR

GitHub has no supported upload API, so evidence lives on the `pr-evidence` branch. After a passing run at the PR head, run `python3 scripts/pr_evidence.py publish <pr> <head evidence.json> [--before <base evidence.json>]` on the Mac. It downscales each screenshot to a JPEG of at most 1000 px with `sips`, rejects any image over 250 KB, pushes to `pr-<n>/<commit>/{before,after}/`, and creates or updates the single PR comment that starts with `<!-- uni-pr-evidence -->`. It refuses evidence whose commit differs from the PR head unless `--allow-outdated` is passed, which labels the comment Outdated. Embedded links use the branch name, so they survive pruning of other PRs.

Run `python3 scripts/pr_evidence.py prune` to see what would be removed; add `--apply` to delete it. Evidence is removed when its PR was closed or merged more than 14 days ago (`--days` changes this), and only the two newest commits per open PR are kept. Applying squashes the branch to one commit with `--force-with-lease`, so removed images leave the branch history; images in comments on pruned PRs stop rendering. Pruning is manual; do not schedule it.

Use an isolated checkout and do not edit it during a run. The revision check verifies that the checkout starts and ends clean at the same commit; it is not a build attestation. The CLI serializes its own runs per simulator. It installs and drives the fixture app, and restores the original boot state, not installed apps or data. Keep the evidence directory after teardown.

## Maintain on demand

After a journey, fixture, or harness changes, compare the mapped recipe with source and then drive it on the Mac. Re-check the runner after unexpected failures. Fix stale instructions or harness gaps and rerun any changed journey. Report product regressions rather than weakening assertions. Report `clean`, `changed`, or `blocked`, with coverage and the exact evidence gap. Do not schedule this audit.

Adapted from P-Stack's [create](https://github.com/cursor/plugins/tree/main/pstack/skills/create-verification-skill) and [maintain](https://github.com/cursor/plugins/tree/main/pstack/skills/maintain-verification-skill) verification skills.
