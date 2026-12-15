# Uni PR Verification

The shared `Uni PR Verification` scheme runs the default `Uni PR Verification`
test plan in Debug. Choose an iOS simulator and run **Product → Test** in Xcode,
or use `xcodebuild test` below. No backend, credentials, custom environment
variables, or generated xcconfig are needed. `Uni` still selects its ordinary
suite; the three fixture journeys are selected separately by the new plan.

## What the tests verify

- `testEnterDismissReopenHasOneImportRoute`: go through + → New recipe, pull the
  bottom sheet down by its header, check for zero imports and an unchanged
  seeded library, then reopen and check for one empty link/paste route.
- `testCancelImportLeavesSeededLibraryUnchanged`: submit a link through the
  same panel, close the in-flight import, and check that the task observed
  cancellation, no editor remains, and the library snapshot is unchanged.
- `testSuccessOpensExactlyOneEditableUnpublishedDraft`: submit one link, wait
  for one editor, verify its draft status, edit the title, and verify the
  library is unchanged. The test never taps Save or Publish.

XCTest sets `XCUIApplication.launchArguments` for each fresh app process. The
fixture enters the normal tab/navigation UI with the store's in-memory loader
and a synthetic URL import; it does not run the auth startup or shared inbox.
No cover URLs are supplied, no offline cache or prefetch is initialized, and
accidental API or Supabase access fails before making a request. Normal launches
without the argument still use `AppView` and their normal configuration. Fixture
code is compiled only for Debug simulators. These tests do not cover live
extraction, the share extension, auth, persistence, or the launch animation.

## Xcode Cloud — owner-only manual check

1. Verify included compute capacity before starting; stop at limits, without
   paid fallback. Use the saved **test** workflow only. Verify there are no
   automatic branch/PR starts, no other actions, and no distribution/post-action.
   No workflow or triggers have been changed in App Store Connect by this PR.
2. After the revised head is published, remove the old `UNI_PR_FIXTURE` setting
   **only from the test workflow**. Leave its custom environment empty; do not
   copy any service config, tokens, signing credentials or production data.
   Leave Main TestFlight and its configuration untouched.
3. Choose project `Uni/Uni.xcodeproj`, **Test**, iOS, shared scheme
   **Uni PR Verification**, **Use Scheme Settings** (the default
   **Uni PR Verification** plan), and **one supported iPhone simulator**. Do
   not add Build, Archive, or distribution. Avoid retries for this diagnostic.
4. Start one manual run on `wt/t_3974834c` and confirm the source SHA is the
   exact candidate in draft #137. If the scheme/plan isn't offered or the
   selected head differs, stop instead of falling back to another scheme.
5. In Xcode's Report navigator → Cloud (or App Store Connect → Xcode Cloud),
   open that build's Test action. Require **3 executed, 0 failed, 0 skipped**
   with the named cases above. Return the build URL, full SHA, Xcode version,
   simulator model/OS and `.xcresult`. Include its relevant screenshots if
   captured (`cancel-library-unchanged`, `single-editable-unpublished-draft`).

### Why Cloud no longer configures app test mode

[Apple's actions reference][actions] documents Test as source-side
`build-for-testing` followed by `test-without-building` against the built
products. [Custom scripts][scripts] distinguishes post-clone from
pre-xcodebuild; [the environment reference][env] documents the five values
of `CI_XCODEBUILD_ACTION` for the upcoming invocation. There is no post-clone
gate. At pre-xcodebuild the two recognized Test commands don't write or replace
app configuration and reject inherited app-service values without printing
them. `build-for-testing` also refuses preexisting `Secrets.xcconfig` or
`Local.xcconfig`, so an optional include cannot embed service configuration in
the test products. `test-without-building` does not require the source checkout.
`archive` (including Main TestFlight), `build`, and `analyze` still require the
three existing service values and produce the same `Secrets.xcconfig` format.
If action metadata is absent, empty, or unknown, the hook fails closed rather
than masquerading as Test. Workflow name, scheme metadata and start condition
do not control the hook. Local XCTest does not run Cloud hooks; [XCTest launch
arguments][args] select the same fixture in both.

## Native dependency and simulator checks

Build 27 reported both a missing fixture variable and an out-of-date SwiftPM
resolved file under locked resolution; its diagnostic named the added
`swift-issue-reporting` dependency. A subsequent attempt failed at the old
scheme guard before XCTest. Both script errors reproduce on the old head with
synthetic inputs. The later catalog error has not been attributed to the
lockfile, to an asset catalog or to the new scheme. First distinguish package
resolution from the first failing native build operation; if a catalog error
persists after resolution, capture its actual command, path and first diagnostic.
No dependency pin, project package setting or catalog was changed on Linux.

Use an authorized Mac and a clean checkout without `Uni/Secrets.xcconfig` or
`Uni/Local.xcconfig`. Check out the exact full SHA shown in #137 (not just the
branch), select the same Xcode version as Cloud, and run from repo root:

```sh
xcodebuild -version
xcrun simctl list devices available
xcodebuild -resolvePackageDependencies -project Uni/Uni.xcodeproj \
  -scheme 'Uni PR Verification' -disableAutomaticPackageResolution
```

If and only if the strict step reports a stale lockfile, run explicit native
resolution as a separate maintenance step in that disposable checkout, keeping
the existing lockfile as input:

```sh
xcodebuild -resolvePackageDependencies -project Uni/Uni.xcodeproj \
  -scheme 'Uni PR Verification'
git diff -- Uni/Uni.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
xcodebuild -resolvePackageDependencies -project Uni/Uni.xcodeproj \
  -scheme 'Uni PR Verification' -disableAutomaticPackageResolution
```

Do not delete the file, edit pins by hand, broadly update packages, or disable
Cloud's lockfile enforcement. Review the smallest native-produced diff and
report it; a lockfile commit creates a **new candidate SHA** requiring native
checks and a Cloud run on that SHA. [Apple's Cloud dependency reference][deps]
explains why committing the verified lockfile matters.

After strict resolution succeeds, replace the destination placeholder with
one listed iPhone simulator UDID. Keep a fresh result-bundle path:

```sh
xcodebuild -project Uni/Uni.xcodeproj -scheme 'Uni PR Verification' \
  -disableAutomaticPackageResolution -showTestPlans
xcodebuild -project Uni/Uni.xcodeproj -scheme 'Uni PR Verification' \
  -disableAutomaticPackageResolution -configuration Debug \
  -destination 'platform=iOS Simulator,id=<SIMULATOR-UDID>' \
  -parallel-testing-enabled NO -resultBundlePath Uni-PR-Verification.xcresult test
xcrun xcresulttool get test-results summary --path Uni-PR-Verification.xcresult
```

Linux checks exercise the hook using synthetic inputs and inspect scheme/plan
selection statically; they do not resolve Xcode packages, compile Swift or run
XCTest:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Uni/ci_scripts/tests -v
sh -n Uni/ci_scripts/ci_pre_xcodebuild.sh
git diff c46396a5322fbef0787f95c2d3c774f4120ad4e2...HEAD --check
```

This PR stacks on #124 (`bugbash/import-navigation`) because it exercises that
route. It does not replace the exact-head native acceptance for #124 on
`t_27241cb9`.

[actions]: https://developer.apple.com/documentation/xcode/configuring-your-xcode-cloud-workflow-s-actions
[scripts]: https://developer.apple.com/documentation/xcode/writing-custom-build-scripts
[env]: https://developer.apple.com/documentation/xcode/environment-variable-reference
[args]: https://developer.apple.com/documentation/xcuiautomation/xcuiapplication/launcharguments
[deps]: https://developer.apple.com/documentation/xcode/making-dependencies-available-to-xcode-cloud
