# Import reliability and draft completion — PR 1

## Scope and evidence boundary

This branch is based on PR [#124](https://github.com/eat-more-uni/uni-swift/pull/124)
(`bugbash/import-navigation`, inspected head
`c46396a5322fbef0787f95c2d3c774f4120ad4e2`). It does not modify the old stack.

The Safari parser and in-app cancellation fixes already landed independently in
[#138](https://github.com/eat-more-uni/uni-swift/pull/138) and
[#139](https://github.com/eat-more-uni/uni-swift/pull/139). This branch includes
those exact implementations and fixtures from `main` rather than restoring
older versions. Its outstanding change is the draft-only Share save and reopen
handoff. The console evidence below is historical, not current fixture totals.

**The owner-reported crash remains unresolved.** No failing public URL,
symbolicated crash/jetsam report, device reproduction, or Xcode runner was
available. The synthetic failures below demonstrate state/content reliability
bugs, not a native crash cause. `BounceRig.land()` and Rive are unchanged.
No production requests, paid extraction, migrations, deployment, or publishing
were performed. Backend tests use fixtures/mocks and a nonfunctional OpenAI URL.

## Traced paths

| Entry | Extraction and preparation | Completion |
| --- | --- | --- |
| In-app Web / Instagram URL | `RecipeImportView.startImport` → `RecipeImportViewModel.start` → `RecipeStore` → `APIClient` → `POST /v1/import`; optional `POST /v1/import/image` → `CoverUpload.prepareImportedCover` | Build `ImportedRecipe.draft` once, then reveal `RecipeEditorView`. Extraction does not save. Explicit Save keeps a draft; explicit Publish is required to publish. |
| Safari share | `RecipePage.js` collects bounded JSON-LD/visible evidence → `ShareViewController.readPreprocessed` → `ShareImportView.load` → `ShareImportClient.importRecipe` | Preview is reviewable before saving. Explicit **Save draft** posts `status=draft`, optional folder/cover writes, then records the saved ID. |
| Instagram share | `ShareViewController` reads URL/plain text from item providers → the same extension client and `/v1/import` | Same draft-only save and return route. The Debug extension's demo avoids extraction; saving the demo still writes to the configured backend. |
| Saved share result | Notification/deep link (`uni://recipe/<id>`) or foreground `SharedImportInbox.savedRecipe` → `store.recipe(id:)` | Draft opens `RecipeEditorView(recipe:)`; an already-published recipe still opens detail. No second extraction or draft creation. |

The synchronous backend's `operations/app/imports.py` selects social caption
extraction for supported Instagram URLs; web URLs try structured Recipe data,
then bounded shared/visible text fallback. Those backend paths are unchanged.

## Demonstrated failures and fixes

1. **Safari evidence loss.** With structured ingredients but DOM-only steps
   (or the reverse), the old fallback replaced both arrays and produced empty
   shared text. Preserve the structured half and fill only the missing half.
   Partial structured records with an absent field are also eligible for fallback.
2. **Stuck importing state.** Early returns after task/cover cancellation skipped
   cleanup. A request-owned `defer` now clears its state on every exit. An old
   request cannot clear the spinner of a newer request. A task already cancelled
   on entry does not start a new request.
3. **Stale cover contamination.** An older cover success/failure could mutate
   shared cover state before the request-ID guard. Keep cover data/warnings local
   and commit them only with the current result. Reject stale/cancelled downloads
   before cover preparation, and reject cancelled view tasks before editor handoff.
4. **Implicit publishing in Share.** The extension's Save previously sent
   `published` and disabled incomplete imports. The save payload now hardcodes
   `draft` and has no caller-selectable status. Incomplete results can be saved;
   labels/reminders explain review, and saved drafts reopen in the editor.

## Executed checks

Console output is committed in `evidence/` (blank-line trailing spaces removed
from the failing Node output).

| Check | Before | After | What it proves |
| --- | --- | --- | --- |
| `node --test tests/share_recipe_page.test.js` | 4 pass / 2 fail, exit 1 | 6 pass / 0 fail, exit 0 | Executes actual Safari preprocessor in a synthetic DOM context. |
| `python3 scripts/test-import-model --revision c46396a5322fbef0787f95c2d3c774f4120ad4e2` vs working tree | 4 failing assertions, exit 1 | 8 passing assertions, exit 0 | Runs actual model method bodies with deterministic suspended dependency doubles, including late cover success/failure and cancellation. |
| `python3 scripts/test-share-draft` | New contract check | 2 cases pass, exit 0 | Actual `SharedRecipe` and nested `RecipeBody` encode complete/incomplete synthetic Instagram results as drafts and retain content. |
| `PYTHONPATH=<isolated-dependencies> python3 -m pytest -q operations/tests` | Not rerun on base | 232 passed | Existing backend fixture suite; not a live provider or database test. |
| `git diff --check` | — | Clean | Whitespace only, not a compiler or product test. |

The Swift harnesses require Swift 6.2+ and Python 3. They accept
`--swiftc /path/to/swiftc`. Exit 0 = pass, 1 = behavioral/compile failure,
2 = unavailable compiler or timeout (blocked). Build output stays in a scratch
directory; no app configuration or credentials are read.

**Important:** `test-import-model` extracts production methods and omits only
`@Observable`; Store, image types/preparation, and DTOs are dependency doubles.
`test-share-draft` extracts production payload declarations, not the HTTP client.
Neither builds SwiftUI, UIKit, Rive, the extension, URLSession, observation wiring,
real image decoding, signing, or App Group persistence. The runner used a locally
unpacked Swift 6.2.1 Linux toolchain; its Observation library could not link, so
that integration is explicitly excluded rather than reported as tested.
The native `cancelling_only_the_import_task_releases_importing_state` test was
added to `UniTests`, **but has not been run in Xcode**.

## Remaining Mac checks — all pending

Use a disposable local Supabase/backend and synthetic responses. Do not use
**Uni Production Preview**, production credentials/data, or a live paid importer.
Keep OpenAI disabled; mock Instagram/text extraction and image endpoints.
Debug on a **physical device does not automatically use the local backend**:
explicitly point *both* targets to a reachable isolated API/Supabase before
running any save or import there. Stop if that isolation cannot be verified.

1. Fetch this PR, check out its exact handoff SHA, and record `git rev-parse HEAD`,
   macOS/Xcode versions, simulator/device model, and iOS version. Confirm app and
   extension API/Supabase build settings target only the disposable environment.
2. List installed simulator destinations:
   ```sh
   xcodebuild -list -project Uni/Uni.xcodeproj
   xcodebuild -showdestinations -project Uni/Uni.xcodeproj -scheme Uni
   ```
   Choose an installed iPhone simulator UUID, then run:
   ```sh
   xcodebuild -project Uni/Uni.xcodeproj -scheme 'Uni Local' \
     -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
   xcodebuild -project Uni/Uni.xcodeproj -scheme Uni \
     -destination "platform=iOS Simulator,id=$SIMULATOR_UUID" \
     -only-testing:UniTests -resultBundlePath "$EVIDENCE/UniTests.xcresult" test
   ```
   `Uni Local` currently has **no Testables**. Its build is not a test run;
   use the `Uni` scheme for `UniTests`. Verify nonzero tests and inspect the
   `.xcresult`, including the new cancellation test and existing import/save tests.
   Confirm the build log actually compiles/embeds `UniShareExtension`.
3. In app: import one synthetic Web URL and one synthetic Instagram URL. Assert
   extracted title/ingredients/steps/cover appear in the editor, no recipe write
   occurs on extraction, and Publish remains explicit. Save a draft, close and
   reopen it: same recipe ID/content, still draft. Test incomplete result, invalid
   URL, retryable failure → Retry, and Start over → a successful second import.
4. In app: dismiss while extraction is suspended and while cover download is
   suspended; reopen and finish a different import before releasing the old
   response. Old data/warnings must not appear, the spinner must end, and no old
   task may reveal an editor. Repeat rapid close/retry and background/foreground.
   Use both late image success and failure, invalid MIME, and a large valid cover.
   Run reduced motion as well as normal Rive reveal. Watch memory/Main Thread
   Checker and capture a crash or jetsam report if the reported issue reproduces.
5. Safari share: use local fixture pages for JSON-LD-only, visible-only, and each
   mixed-source case from the JavaScript regressions. Confirm shared text reaches
   the isolated import handler and the preview retains both recipe halves.
6. Extension: use the labeled Debug demo to preview, cancel (no save), then Save
   draft to the local backend. Repeat with a mocked incomplete result: saving must
   be enabled. Confirm the request body and persisted row are `draft`, chosen
   folder and cover are retained, repeated taps do not duplicate the save, and
   the main published collection remains unchanged. Separately exercise the
   Instagram app's real item-provider handoff on a suitably isolated device;
   feed the URL to the stub extractor, not a paid provider.
7. Allow notification → tap reminder → editor for the same draft ID. Deny
   notification → foreground Uni → same editor. Repeat cold launch and a second
   open of the same saved ID; no `/v1/import` or extra `POST /v1/recipes` should
   occur. An old deep link for an explicitly published recipe should open detail.
   Test signed-out/expired session queue, wrong-account resume, and returning
   while another sheet or cook screen is open; preserve artifacts for failures.
8. Only after the above, explicitly publish one disposable test draft and verify
   it transitions once. This is a **local test action**, not production approval.

## Lifecycle deliberately left for later slices

This is foreground hardening and draft semantics, **not** the durable job/Live
Activity slice. App extraction/editor state is in memory. Closing the extension
before Save draft may lose extraction; a saved server draft is durable, but the
App Group currently has only one last-saved pointer, not an import-result inbox.
It can be overwritten by another save and is acknowledged after fetching, not
after guaranteed editor presentation. Modal conflicts, process death during
save/cover work and multiple completions still need a durable lifecycle design and device evidence. No exactly-once or
background-execution guarantee is claimed. A Share save whose create outcome is
unknown (transport failure, timeout, 5xx, unreadable response) does not offer a
blind retry, because the server mints the recipe ID and a retry could add a
second draft; the extension tells the user to check Drafts. Only a 4xx
rejection leaves Save draft available.

Retain the settled contract for that next design: accepted work must have an
owner-scoped stable import identity, bounded worker and persisted terminal
result; ready opens the same reviewable draft without re-extraction/re-creation;
only explicit user Publish changes status. Define idempotency, retries,
cancellation, retention, account isolation, and inbox acknowledgement before
replacing the reminder/loader with Live Activities. The current notification and
loader are intentionally retained until that reliable fallback exists. No
ActivityKit/APNs target, capability, background worker, or deployment is added.

## Diff review

Implementer reviewed the complete base-relative diff: no backend/schema,
entitlements, dependencies, or Xcode project edits; no old stack mutation;
request-owned cleanup and guarded cover commits preserve newer requests;
extension draft payload cannot choose published; draft return fetches by recipe
ID and does not extract or create. No independent review or Apple build is
claimed. The draft PR and Kanban card require manual review, with the Mac checks
above outstanding.
