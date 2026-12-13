# Supervised import PR verification (pending native execution)

This is a synthetic **UI journey**, not a backend import integration test. It
uses the real New panel, import view model/cancellation, imported-recipe-to-draft
conversion, animation and editor. The store's import boundary returns synthetic
content; it never fetches the source, signs in, saves, or publishes. It does not
certify network extraction, the share extension, persistence, or launch animation.

## Manual Xcode Cloud setup — owner only

Do not start a build merely because this document exists. Daedalus has not started
one and has not inspected App Store Connect. Workflow saved and 25 included hours
available are owner-reported, not independently verified. No workflow or triggers
are modified by this PR.

Before starting, Anlon should verify the saved workflow has **no automatic branch
or PR triggers** and no distribution/post-action. If it would auto-run on push/PR,
pause and resolve that outside this repo-only slice. Do not alter Main TestFlight.

For the one supervised manual run:

1. Use the existing workflow named exactly `Uni PR Verification Tests`, project
   `Uni/Uni.xcodeproj`, shared scheme exactly `Uni PR Verification`, **Test** action,
   **Debug**, and **one iPhone simulator only**. Disable test parallelization and
   retries for this first diagnostic run. No Build-for-device, Archive, signing
   credential, TestFlight, distribution or publication action. The new scheme has
   no archive action. Select an available simulator/runtime supported by the chosen
   Xcode; record the exact Xcode version, model and OS with the result (Linux cannot
   discover the team's available runtimes).
2. Set the workflow environment variable **`UNI_PR_FIXTURE=1`**. Remove (do not
   copy) all service values from this workflow: `SUPABASE_URL`,
   `SUPABASE_PUBLISHABLE_KEY`, `API_BASE_URL`, `LOCAL_API_BASE_URL`,
   `LOCAL_SUPABASE_URL`, `LOCAL_SUPABASE_PUBLISHABLE_KEY`. Do not supply user data,
   tokens, release signing credentials or other secrets. The post-clone script
   rejects these values without logging them and generates only `.invalid` URLs,
   an unused synthetic key, and the `UNI_PR_FIXTURE` compile condition. It also
   rejects non-manual start conditions (including automatic PR/push starts) and
   any action other than `build-for-testing` or `test-without-building`.
3. Keep the scheme's test environment `UNI_PR_JOURNEY_TESTS=1` and its selected
   `PRImportJourneyTests` class. Do not substitute a launch-only scheme/test. The
   scheme excludes all other classes. The journey tests opt out of ordinary
   schemes; **skipped tests do not count as verification**.
4. Reconfirm included capacity before running; do not enable overages. Manually
   select candidate branch `wt/t_3974834c`, and verify the full head SHA matches the
   draft PR's Quick verification section. Do not select `main` or #124's branch.
   If Cloud does not offer the new scheme until it sees the candidate, stop for
   owner setup; do not fall back to a release scheme or production variables.
5. Start **one** manual build only when satisfied with those settings. A different
   head requires new evidence. Do not merge, deploy or publish from this run.

## Required named tests

Expect **3 executed tests, 0 failures, 0 skipped** in `UniUITests/PRImportJourneyTests`:

- `testEnterDismissReopenHasOneImportRoute`: enter the real panel, swipe it away,
  reopen, and assert one link/paste route, an empty link, zero imports and an
  unchanged seeded library.
- `testCancelImportLeavesSeededLibraryUnchanged`: wait for one in-flight import,
  close it, and compare the complete encoded in-memory library to its baseline;
  no editor/publish control remains.
- `testSuccessOpensExactlyOneEditableUnpublishedDraft`: one import produces one
  visible title field and publish control; the model status is `draft`, the
  library remains byte-for-byte unchanged, and typing changes the draft title.
  **The test never taps Save or Publish.**

Each test launches fresh process-local state containing one published synthetic
`Seeded soup`. The cancel fixture stays in flight until cancelled; the success
fixture returns `Fixture noodles` without images or external requests. API calls
(including accidental writes) and any Supabase access terminate the fixture app.
A missing fixture launch mode or non-synthetic endpoint terminates it too.
`UNI_PR_FIXTURE` fails compilation outside Debug simulator builds. No fixture
state is written to the auth keychain, shared inbox or offline cache.

## Results and artifacts

Open the manual build in **Xcode → Report navigator → Cloud** (or the workflow's
build in App Store Connect → Xcode Cloud), check its source commit, then open the
Test action's results. Verify the three names and counts above rather than only
accepting a green build tile. Download the **test result bundle (`.xcresult`)**
from that build's results/artifacts/download menu; labels can vary by Xcode/Cloud
version. In Xcode, open the bundle and inspect test logs and the kept attachments
`cancel-library-unchanged` and `single-editable-unpublished-draft`.

Return the build URL, exact SHA, Xcode/model/OS, test counts, and result bundle to
the card. Missing, skipped, zero-test or stale-head results leave native
verification **pending**, as does failure to obtain the bundle. No native result
bundle or simulator screenshot has been produced on Linux.

## Feasible Linux checks

From repo root:

```sh
python3 -m unittest discover -s Uni/ci_scripts/tests -v
sh -n Uni/ci_scripts/ci_post_clone.sh
git diff --check
```

The Python checks execute the real shell script in disposable copies using only
synthetic inputs. They cover valid fixture output, missing/wrong opt-in,
wrong workflow/scheme, service-value rejection, ordinary configuration behavior,
and scheme selection. They do **not** compile Swift or execute XCTest.

For a local Mac diagnostic, use a **separate clean disposable checkout** without
`Secrets.xcconfig` or `Local.xcconfig`, generate the same synthetic config using:

```sh
CI_WORKFLOW='Uni PR Verification Tests' \
CI_XCODE_SCHEME='Uni PR Verification' UNI_PR_FIXTURE=1 \
CI_START_CONDITION=manual CI_XCODEBUILD_ACTION=build-for-testing \
sh Uni/ci_scripts/ci_post_clone.sh
xcodebuild -project Uni/Uni.xcodeproj -scheme 'Uni PR Verification' \
  -configuration Debug -destination 'platform=iOS Simulator,id=<SIMULATOR-UDID>' \
  -parallel-testing-enabled NO -resultBundlePath '<NEW-OUTPUT-PATH>.xcresult' test
```

Replace the two placeholders with an available simulator UDID and a new output
path. Do not reuse this generated config for ordinary development or TestFlight.
Normal builds without the flag retain the original app/auth/store behavior;
ordinary simulator configuration still defaults to localhost. Existing shared
schemes, workflow triggers, project signing settings and Main TestFlight are not
changed.

## Dependency and review order

This PR stacks on #124 (`bugbash/import-navigation`) at
`c46396a5322fbef0787f95c2d3c774f4120ad4e2` because it exercises that unmerged
navigation route. It targets that head branch without modifying #124. Review the
parent, then this fixture diff. A cloud run of this child **does not clear**
`t_27241cb9`, which requires separate native evidence for the exact #124 head.
The separate unattended-runner gate remains unchanged.
