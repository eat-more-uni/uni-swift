# TikTok and Instagram: recipe captions

## What this slice supports

In Uni, paste a direct public post link. Uni opens its existing Text import form for the cook to paste the written recipe portion of the caption. Use `Ingredients` and `Instructions` headings, with one item or step per line; `Method`, `Directions`, and `Steps` also work for instructions. An optional single title line before the first heading and a `Notes` section can be copied. A bullet or numbered step can continue a section after a blank line or tag; unmarked text in that position is left out with a warning. The cook can compare and edit the resulting **unsaved** recipe in the existing editor. An ingredients-only or instructions-only recipe opens with the relevant missing-fields warnings. Blank or unstructured text is not converted into a recipe; edit the caption or create manually.

| Platform | Direct HTTPS links | Source shown in the editor |
| --- | --- | --- |
| TikTok | `tiktok.com/@handle/video/<id>` or `/@handle/photo/<id>`; `www` and `m` also accepted | TikTok and the handle from the link |
| Instagram | `instagram.com/p/<shortcode>/` or `/reel/<shortcode>/`; `www` also accepted | Instagram and the direct link; no guessed creator |

Query parameters and fragments aren't retained with the recipe. Short/redirect links, profiles, stories, and other forms are unsupported. Uni doesn't check whether a post is public, private, removed or accessible; it never opens a social post to obtain data. Without written text the cook can access and paste, there is nothing to import. Starting from the iOS share sheet does not extract a caption; use the paste-link flow in Uni.

## Why this acquisition path

[Meta's Instagram oEmbed documentation](https://developers.facebook.com/documentation/instagram-platform/oembed) restricts content and metadata to rendering embeds, not extraction or persistence. [TikTok's oEmbed documentation](https://developers.tiktok.com/docs/en/embed-videos) describes converting links to embedded player markup; [TikTok's authenticated video surface](https://developers.tiktok.com/docs/en/tiktok-api-v2-video-list) returns videos for an authorized user. Neither establishes a permitted, anonymous recipe-caption import for arbitrary public posts across both services. This replaces the old gated downloader route for these two platforms with explicitly supplied text; there is no platform fetching, scraping, credential use, model call, cover download, or media transcription. Ordinary web import, existing photo-text import and the pre-existing YouTube gate stay separate.

## Review and release checks

- Offline: both synthetic fixtures in `operations/tests/fixtures/social_post_captions.json` should carry exact source, ingredient order/amounts and steps through the authenticated import route. The Swift host harness checks the link-to-text handoff, draft mapping, and cancellation. Neither harness opens real posts.
- Native gate: pair a build with the matching API in a test environment. Paste a direct link for each platform into Uni; add the corresponding synthetic written caption, then edit one line and verify nothing appears in Kitchen before Save. Save draft and reopen it; verify the edit and source link. Check missing caption, partial caption, short and unsupported URLs, cancel/retry, an ordinary website link, and a written recipe photo. Check the form and error states on compact and large iPhones with larger text and VoiceOver. For real usability, use one current publicly visible post per platform and manually compare its visible text; do not upload the media or set up platform credentials. Native build, screenshots and device journey are release gates, not established by host proof.
