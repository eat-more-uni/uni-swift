# Internal Feed and Import prototype

Audience: Anlon, testing the installed iPhone build. This reversible spike uses Uni's existing Feed tab and design system. It does not implement the shared-feed privacy model or change the production recipe import, share extension, or databases.

- **Feed:** choose a test meal photo, add an optional caption, and add it to a private, newest-first feed. Photo and caption stay in this app session; relaunch clears them. No sharing, publishing, or uploads.
- **Import:** load a sample or paste recipe text with `Ingredients` and `Instructions` headings. Preview and edit the title, ingredients, and steps, explicitly keep a session draft, then reopen it. Incomplete input stays editable rather than inventing content. Ordinary Link/Text import remains where it is in Kitchen. This is not a live social platform extractor, OCR, video or audio transcription.
- **Risk and rollback:** off by default for normal builds. Use an explicit internal build setting (see below). No external access, schema changes, new dependencies, or shared/persistent data. Remove the flag at next build to return the tab to its existing placeholder.

| ID | On an enabled iPhone build | Host proof |
| --- | --- | --- |
| P1 | Add two distinct test photos; newest is first, captions match, and both stay in the tab during navigation. The view says they are session-only. | Chronology, capacity, and caption tests for the session model. |
| P2 | Load sample or paste structured text, change the title and one step, keep a draft, reopen and see those edits. Nothing is sent, and relaunch resets the prototype. | Parser tests, no invented fields, round-trip edited draft and no state before explicit action. |
| P3 | Ordinary release still shows the old Coming soon screen. Existing Kitchen import remains untouched. | Inspect flag defaults, Info.plist and diff; verify enabled/disabled native builds separately. |

## Direction contract

**THESIS:** Start with an actual cooked-meal photo or a recipe in text; end with something visibly useful in the tab, not a simulated social network.

**OWN-WORLD:** Operate mode; use UniScreen, Uni palette and typography, native picker and form, with all emphasis on the photo instead of chrome.

**STORY:** Anlon can tell this is private, add a meal, or jump straight into trying an import. After an explicit action he can see what he added.

**FIRST VIEWPORT:** Feed title, short session-only line, two clearly named actions, then the newest meal photo or an empty state. Cooked-meal photos are tall enough to read but bounded on tablets.

**FORM:** seed: none (unavailable). Existing Feed tab, single newest-first stream; use operational actions from the existing Uni design system rather than redesigning tabs.

**FINISH:** "unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance". This scoped extension adds no bundled raster and preserves the existing design document.

## Internal build handoff

Enable only in an owner-approved internal build from this PR's exact head. `UNI_INTERNAL_PROTOTYPE=YES` is an Xcode user-defined setting read by the app's generated Info.plist value; omit it (ordinary default) for normal builds. For a local development smoke check, add `UNI_INTERNAL_PROTOTYPE = YES` to the existing untracked `Uni/Local.xcconfig` on the Mac or pass `UNI_INTERNAL_PROTOTYPE=YES` to `xcodebuild`. Check the archived app's `Info.plist` for the expanded `YES` before uploading any internal build. Do not add a public distribution group or alter an existing cloud workflow as part of this change. Use test photos only.

On a signed-in Mac with the project's usual Release configuration and signing, archive the exact candidate from the repository root. These are handoff commands, not evidence of an archive:

```sh
archive="$HOME/Library/Developer/Xcode/Archives/Uni-internal-prototype.xcarchive"
xcodebuild -project Uni/Uni.xcodeproj -scheme 'Uni TestFlight' -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" UNI_INTERNAL_PROTOTYPE=YES archive
/usr/libexec/PlistBuddy -c 'Print :UNI_INTERNAL_PROTOTYPE' \
  "$archive/Products/Applications/Uni.app/Info.plist"
```

On a verified internal TestFlight build, run P1/P2 on a phone, include VoiceOver and large text, and check that reopening the app after a deliberate force-quit returns to an empty prototype. Try an unusable photo, empty import, ingredients without steps, and Cancel without saving. Record the build number in the TestFlight Kanban checklist; a GitHub commit or an archive alone is not a tester build.

## Fast local proof

From the repository root with Swift 6.2 or newer on PATH:

```sh
out=$(mktemp -d "${TMPDIR:-/tmp}/uni-prototype-proof.XXXXXX")
swiftc -swift-version 5 -default-isolation MainActor \
  Uni/Uni/Features/Feed/InternalPrototypeSession.swift tests/internal_prototype_harness.swift \
  -o "$out/prototype-check"
"$out/prototype-check"
```

This runs the production parser and session state, not the SwiftUI or PhotosPicker integration.
