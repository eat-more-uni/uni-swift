# Recipe photo import: phone checklist

This change imports **written recipe text** in screenshots and cookbook photos. Uni reads the text on the phone, sends only that text to the existing recipe-import endpoint, and opens the same editable draft as link import. No original image is uploaded or saved. This does not identify a recipe from a picture of a finished meal or import audio, video, or social-platform media.

## Once a build containing this change is available

1. Open Kitchen → Import Recipe → Choose photo. Pick a screenshot with a title, ingredients and instructions. Verify the existing recipe editor opens, the ingredients and steps are editable, and nothing is added to Kitchen until you save. The editor should not show the OCR transcript.
2. Repeat with a rotated photo and an iCloud-only cookbook photo. Check a large photo without a crash or stuck loading state. Try VoiceOver on the picker, progress card and error screen.
3. Try a photo without recipe text, then choose the same photo again or continue manually. With airplane mode on, a readable photo should fail cleanly at the extraction step; retry after reconnecting.
4. Cancel while loading a photo, then start a different import. The old photo must not overwrite it or reopen a dismissed editor. Recheck a normal link import.

## Local proof

Run `python3 scripts/test-import-model --swiftc /path/to/swiftc --revision HEAD` to check photo-to-draft handoff, failures and cancellation with controlled dependencies. This does not compile the native target or run Vision, Photos, or the network endpoint. A native build and the device checks above are still required before release.
