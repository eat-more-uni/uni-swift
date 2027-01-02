# TikTok and Instagram: recipe captions

## Share to Uni

From an accessible public post in Instagram or TikTok, open the iOS share sheet and select **Uni**. You can also paste a post link in the app. If the written caption contains recipe details, Uni shows a preview. No headings are required for automatic import. **Save draft** in the share sheet is explicit and does not publish, even for a complete recipe. An ingredients-only or instructions-only caption can still form a draft. Canceling the preview does not save a recipe.

| Platform | Direct HTTPS link | Recognized share links |
| --- | --- | --- |
| Instagram | `/p/<id>/`, `/reel/<id>/` | `/share/<token>/`, `/share/p/<token>/`, `/share/reel/<token>/` |
| TikTok | `/@handle/video/<id>`, `/@handle/photo/<id>` | `vm.tiktok.com/<token>/`, `vt.tiktok.com/<token>/`, `/t/<token>/` |

Share links must redirect to a supported post on the same platform. The pinned metadata extractor may not support every post type; URL recognition is not proof of extraction. Uni keeps the canonical post URL after successful extraction and drops tracking queries and fragments. If the post is unavailable, the caption lacks recipe details, or fetching is off, save the link for later from the share sheet and paste the recipe into the standalone **Import text** screen in Uni. Errors that find no recipe point there; temporary errors can be retried. Profiles and stories aren't supported.

## Acquisition decision and guardrails

[PR #102](https://github.com/eat-more-uni/uni-swift/pull/102) introduced public-post metadata fetching. [PR #147](https://github.com/eat-more-uni/uni-swift/pull/147) made Instagram and TikTok paste-only because a documented anonymous recipe-caption interface had not been established. The product decision now is to try the bounded `yt-dlp` worker for public caption metadata rather than require a documented platform caption API. Do not add cookies, credentials, login workarounds, or media downloads. The server downloads no photo, audio, or video. When the caption route cannot be reached or returns `no_recipe_found`, `post_unavailable`, `extraction_failed` or `social_unavailable` for an Instagram reel in the share sheet, the phone fetches the reel media on device and sends it to `POST /v1/import/reel`, which screens it with Decisions again before extraction. Any other failure, including a safety refusal, an unavailable safety check, exhausted quota or a rate limit, is final. For every fetched nonempty caption, the automatic route requires `OPENAI_API_KEY` and sends only the caption text to the existing Decisions gate before model extraction. There is no heading-based fast path and no local caption parser. Text pasted into Import text goes through the same screening and extraction as any pasted recipe. If screening rejects the caption or is unavailable, extraction does not run. Model results must be backed by verbatim snippets in the caption. The existing gated YouTube model path and ordinary website import are separate.

`SOCIAL_EGRESS_VERIFIED=1` is required for automatic fetching. Keep it off until network isolation is verified for the target environment; the Python socket guard alone is not deployment isolation. Share redirects use pinned public addresses and only follow recognized links on the same platform.

## Verify locally

- Run `cd operations && python -m pytest -q` in the operations environment. Synthetic authenticated route tests cover both post formats, redirect resolution, Import text pointers, partial results, and Decisions-before-extraction with stubbed clients and no DB writes.
- On the pinned Xcode version, run `scripts/verify-ios -only-testing:UniUITests/PRImportJourneyTests` from the repo root for the containing app's fixture journey; it does not open the third-party share sheet.
- With a disposable environment using verified egress isolation and a matching iPhone build, share one public post with written ingredients and steps from each native app. Check preview, attribution, cancel without saving, **Save draft**, and reopen in Uni. Try a captionless or unavailable post, Import text, and an ordinary website URL as a control. Simulator fixtures and raw caption-fetch probes do not prove this device journey.
