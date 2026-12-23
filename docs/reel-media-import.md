# Reel import from phone-fetched media

Sharing an Instagram reel to Uni fetches the caption, audio and evenly spaced frames (up to 60) on the phone (`ReelFetcher`). The video is never uploaded. The Share Extension sends them to `POST /v1/import/reel` on the backend.

## Server flow

1. Rate limit (4 per 10 minutes per user), body cap (24 MB), audio cap (4 MB and at most 180 s declared), at most 60 JPEG frames of at most 300 KB each. Violations return 413 or 422.
2. A caption that already yields ingredients and steps finishes without transcription or frames.
3. Otherwise audio and frames are both required (quantities may only be on screen, the method only in speech). Audio is transcribed with `gpt-transcribe`; the caption, transcript and frames go through the existing screening and route selection (`extract_media_recipe`) to a strict schema (title, servings, ingredient components, steps) that prefers on-screen quantities. Model: `REEL_EXTRACTION_MODEL`, default `gpt-6-luna`.
4. Audio and frames live in request memory only; nothing is written to disk or the database. Logs carry no media or text.
5. The result carries the Instagram `source_url`, so the app saves it as a social import and the private-only rule applies.

## Settings

- `REEL_MEDIA_IMPORT_ENABLED=0` turns phone media import off: the endpoint returns 503 `reel_media_disabled`. The Share Extension then falls back to the caption-only `/v1/import` path, and manual import is unaffected. The extension also falls back on any other failure of the media path.
- Debug builds with `SHARE_IMPORT_DEMO = YES` return a demo recipe for shared links. Set it to `NO` to exercise the real flow.

## Disclosure

There is no in-app consent prompt (owner decision, 2026-12-23). Imported reel captions, audio and frames are sent to a third-party AI provider (OpenAI) for transcription and extraction. State this in the App Review notes:

> When a user shares an Instagram reel to Uni, the app sends that reel's caption, audio and sampled frames to our server, which forwards them to a third-party AI provider (OpenAI) to transcribe speech and extract a recipe. The video file is not uploaded. Our server does not store the audio or frames after the request completes.

Also reflect this in the privacy policy and App Privacy answers before release.
