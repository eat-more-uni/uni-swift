# Internal Feed and Import prototype

Audience: Anlon, testing the installed iPhone build. This reversible spike uses Uni's existing Feed tab and design system. It does not implement the shared-feed privacy model or change the production recipe import, share extension, or databases.

- **Feed:** choose a test meal photo, add an optional caption, and add it to a private, newest-first feed. Photo and caption stay in this app session; relaunch clears them. No sharing, publishing, or uploads.
- **Import:** pick a photo of a recipe from Photos, select a spoken recording or clip from Files, or paste recipe text. Photo OCR fills reliably labeled fields and keeps the raw text visible. On compatible iOS 26 devices, speech analysis transcribes the selected audio or the video's audio track. The user edits the draft and explicitly keeps it. Ordinary Link/Text import in Kitchen is unchanged.
- **Limits:** Speech uses the device's supported language and may need an Apple language asset download. The prototype accepts media files under 100 MB, up to two minutes; there is no remote speech fallback. Video frames and silent videos are not interpreted, and there is no social-link extraction. For a video in Photos, save it to Files first. Source files never enter the recipe store. Video conversion may make a private temporary audio copy for that request, removed on normal completion, error, or cancellation.
- **Risk and rollback:** shown only when the social Feed is off (`UNI_SOCIAL_FEED=NO`) and `UNI_INTERNAL_PROTOTYPE=YES`. Social Feed now defaults to on, so ordinary builds show it instead. No media uploads, schema changes, new third-party dependencies, or shared recipe data.

| ID | On an enabled iPhone build | Host proof |
| --- | --- | --- |
| P1 | Add two distinct test photos; newest is first, captions match, and both stay in the tab during navigation. The view says they are session-only. | Chronology, capacity, and caption tests for the session model. |
| P2 | Pick a readable screenshot, edit the prefilled fields against the visible source, keep a draft and reopen. Try a blank photo, an image without headings, Cancel and retry. Paste/sample remains available. | Labeled and unstructured evidence, provenance, blank input, and draft preservation. Vision and PhotosPicker require a phone. |
| P3 | An ordinary release shows the social Feed to eligible accounts, not the prototype. Existing Kitchen import remains untouched. | Inspect flag defaults, Info.plist and diff; verify enabled/disabled native builds separately. |
| P4 | On supported iOS 26, select a short spoken `.m4a` and `.mov` from Files. Check correct labels and transcript; **Use transcript as instructions**, edit a quantity, keep and reopen. Try a silent clip, a clip above the limit, cancel while processing, and retry. Try missing/unsupported language assets and confirm paste is still available. | Test transcript handoff and explicit edits with text fixtures. Speech, file access, clip conversion, locale/asset behavior, and actual accuracy require Xcode and a phone. |

## Direction contract

**THESIS:** Start with an actual cooked-meal photo or a recipe in text; end with something visibly useful in the tab, not a simulated social network.

**OWN-WORLD:** Operate mode; use UniScreen, Uni palette and typography, native picker and form, with all emphasis on the photo instead of chrome.

**STORY:** Anlon can tell this is private, add a meal, or jump straight into trying an import. After an explicit action he can see what he added.

**FIRST VIEWPORT:** Feed title, short session-only line, two clearly named actions, then the newest meal photo or an empty state. Cooked-meal photos are tall enough to read but bounded on tablets.

**FORM:** seed: none (unavailable). Existing Feed tab, single newest-first stream; use operational actions from the existing Uni design system rather than redesigning tabs.

**Implementation split:** The native pickers select sources. Vision and Speech adapters emit text; the isolated session model owns provenance, preview and explicit keep. We chose on-device frameworks over a server upload/extraction path to avoid sending clips, introducing service cost, or holding recipe data on a backend. Older devices retain text and photo import; adding cloud extraction or requiring a newer OS across the whole app is separate scope. No bundled raster assets are introduced.

## Internal build handoff

Enable only in an owner-approved internal build from this PR's exact head. `UNI_INTERNAL_PROTOTYPE=YES` together with `UNI_SOCIAL_FEED=NO` is needed; the prototype never appears while the social Feed is on. `UNI_INTERNAL_PROTOTYPE` is an Xcode user-defined setting read by the app's generated Info.plist value; omit it for normal builds. For a local development smoke check, add `UNI_INTERNAL_PROTOTYPE = YES` to the existing untracked `Uni/Local.xcconfig` on the Mac or pass `UNI_INTERNAL_PROTOTYPE=YES` to `xcodebuild`. Check the archived app's `Info.plist` for the expanded `YES` before uploading any internal build. Do not add a public distribution group or alter an existing cloud workflow as part of this change. Use test photos only.

On a signed-in Mac with the project's usual Release configuration and signing, archive the exact candidate from the repository root. These are handoff commands, not evidence of an archive:

```sh
archive="$HOME/Library/Developer/Xcode/Archives/Uni-internal-prototype.xcarchive"
xcodebuild -project Uni/Uni.xcodeproj -scheme 'Uni TestFlight' -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" UNI_SOCIAL_FEED=NO UNI_INTERNAL_PROTOTYPE=YES archive
/usr/libexec/PlistBuddy -c 'Print :UNI_INTERNAL_PROTOTYPE' \
  "$archive/Products/Applications/Uni.app/Info.plist"
```

Run P3 in an ordinary build and P1/P2/P4 in the enabled build. On a supported phone, use synthetic recipe media, include VoiceOver and large text, and confirm deliberate force-quit resets the prototype. Check the temporary directory after successful and cancelled video imports. Record the build number in the TestFlight Kanban checklist; a GitHub commit or an archive alone is not a tester build.

## Fast local proof

From the repository root with Swift 6.2 or newer on PATH:

```sh
out=$(mktemp -d "${TMPDIR:-/tmp}/uni-prototype-proof.XXXXXX")
swiftc -swift-version 5 -default-isolation MainActor \
  Uni/Uni/Features/Feed/InternalPrototypeSession.swift tests/internal_prototype_harness.swift \
  -o "$out/prototype-check"
"$out/prototype-check"
```

This runs the production parser and session state, not SwiftUI, Vision, PhotosPicker, Speech, or AVFoundation.
