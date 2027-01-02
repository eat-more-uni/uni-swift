# Uni feature map

Run `python3 scripts/verify_uni.py run <journey>` after `doctor`, with a dedicated simulator. `list` shows the exact case and screenshot names. `all` selects all mapped fixture cases, not every product path.

| CLI journey | Observable behavior | Not proved by this journey |
|---|---|---|
| [`recipe-import`](recipe-import.md) | Enter, dismiss, and reopen the URL import route; cancel an in-flight import; open one editable unpublished draft; go from a no-recipe failure to the text entry. | Real URL extraction, importing from pasted text, photos, share sheet, other import errors. |
| `recipe-read-search` | A nonsensical query shows no matches; ingredient search finds a seeded recipe; read its ingredients and instructions. | Title, combined tag and text search, source links, reading from offline cache. |
| `recipe-tags` | Select a Kitchen tag and see only the matching recipe; clear it and see both recipes. | Creating, removing, and persisting recipe tags; multiple filter chips. |
| `recipe-edit-publish` | Open a seeded draft, edit title and ingredient, save, reopen, and publish it; read the updated recipe from Kitchen. | Manual creation, discarded edits, conflicts, undo/redo, annotations, cover upload, persistence across launches. |
| `folder-membership` | File a published recipe in a seeded folder, see it in the folder, unfile it, and see it remain in Kitchen. | Folder creation, rename, deletion, moving or filing multiple recipes, drag and drop, permissions. |
| `recipe-delete` | Cancel a published recipe deletion, then confirm it and see only that recipe disappear. | Draft deletion, failure recovery, cascades, server authorization. |
| `draft-delete` | Cancel a draft deletion, confirm it, and see both published recipes remain in Kitchen. | Failure recovery and server authorization. |
| `draft-late-page` | Drafts page two fails, shows the retry footer, and loads on retry. | Scroll-driven paging, offline relaunch, more than two pages. |
| `folder-late-page` | In the folder picker, a recipe on a late page fails to load, then loads on retry and can be filed into the folder. | Folder counts while offline, scroll-driven paging, the meal composer picker. |
| `draft-tags` | Remove the original tag, add a new one, save, and verify both changes on reopen. | Live storage and editing tags on published recipes. |
| `cook-mode` | Open a multi-step recipe in Cook mode, advance to the final step, and finish. | Timer chips, clock/expiry, progress restoration, interruptions, or actual notification delivery. |

## Other surfaces and checks

These are not exercised by `run all`. Use narrower existing tests where available or add the missing journey before calling the surface verified.

| Surface | Current route for proof / coverage gap |
|---|---|
| Recipe and folder write persistence, permissions, child rows and cascades | `scripts/integration` and the SQL tests for row-level security and recipe children. The simulator uses an in-memory fixture, not Supabase. |
| Feed, social copy/save, and meal composer | Local SQL/backend tests cover parts of social authorization and meal writes. Add fixture UI journeys for browsing, copying to Kitchen, and composing/posting a meal. |
| Account, sign-in and sign-out, sign-in recovery, account deletion | Email sign-in and backend account tests cover logic, not full sign-in/account UI. Use a separately approved test environment for real auth and deletion. |
| Sharing and import entry points | Share-page JavaScript tests cover parsing; add a manual simulator/device checklist for Safari share extension, clipboard, photo picker/OCR, and deep-link handoff. |
| Offline, refresh, error and empty states | Drafts and folder-picker page failure and retry are covered by `draft-late-page` and `folder-late-page`. Test cold launch after current data is cached, opening offline, recovery, and retry behavior separately. |
| Settings and accessibility | Add targeted checks when changing preferences, Dynamic Type, VoiceOver, or small-screen layout; a single simulator run is not accessibility coverage. |

When adding a mapping, choose a real UI assertion and name a relevant attachment in the test and CLI registry. Run it on the Mac, then rerun `all` if fixture composition or the evidence parser changed. Record fixture and integration evidence separately.
