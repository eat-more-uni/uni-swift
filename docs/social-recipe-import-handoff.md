# Social recipe import handoff

Build one release at a time. Each release must leave website import working and
must return an editable, unsaved recipe draft. After a release, report its code
changes and automated checks, then give the cook the checkpoint steps below.
Stop for the cook's pass or fail and record the result before starting the next
release.

## Read first

1. `CONTEXT.md`, `docs/archive/01-CONTEXT.md`, `docs/archive/19-LIMITATIONS.md`,
   and `docs/01-STATUS.md`.
2. `docs/archive/15-phase-13-import.md` for the existing import contract.
3. `operations/app/imports.py`, `operations/app/extract.py`,
   `operations/app/fetch.py`, and `operations/app/ingredient_parser.py`.
4. `Uni/Uni/APIClient.swift`, `Uni/Uni/RecipeStore.swift`, and
   `Uni/Uni/Features/Import/RecipeImportView.swift`.

The older context document excluded background jobs from the original app.
Release 2 below adds them specifically for long-running social media work. Its
other rules still apply: business logic stays in Python, single-table reads go
directly to Supabase under RLS, and importing never saves a recipe.

## Product contract

- Support public social post URLs first. The app keeps the source URL and opens
  the existing editor before Save or Publish. A failed or canceled import
  creates no recipe.
- Preserve the source's ingredient order and wording. Do not invent amounts,
  units, ingredients, steps, or a dish photo. Missing information becomes a
  warning or an explicit failure.
- `draft` and `published` remain completeness states, never visibility states.
- A private, removed, or blocked post gets an honest error. Do not request or
  store the user's social account cookies.
- Public URL retrieval is an experiment, not guaranteed platform access. If a
  target platform blocks metadata retrieval or downloader network isolation
  cannot be enforced, do not claim URL support for it. Bring the shared-file
  path from Release 4 forward as the first usable path for that platform.
- Keep API keys on the server. Log stages, durations, model usage, and error
  codes without logging full captions, transcripts, or access tokens.
- Unsupported posts remain usable through Create manually. A shared media
  fallback arrives in Release 4.

## Planned releases

| Release | User-visible capability | New paid AI work |
| --- | --- | --- |
| 1. Caption import | Public post with a usable caption opens an editable draft | One Responses Structured Outputs extraction |
| 1.5. Website text fallback | A recipe page without usable Recipe JSON-LD can open an editable draft | One Responses extraction only when local text selection finds recipe evidence |
| 1.6. Decision gate | Caption and website text imports screen source instructions and unsafe requests before extraction | One Decisions request per attempted text extraction |
| 2. Spoken recipes | A post whose recipe is spoken can import | Decisions routing, audio transcription, then extraction |
| 3. Visible recipes | On-screen text and image posts can supply missing details | Vision extraction only when local text reading is inadequate |
| 4. Direct sharing | Share from another app or upload media when URL retrieval fails | Reuse the existing extraction path |

```mermaid
flowchart TD
    A[Post URL or shared media] --> B{Source}
    B -->|Website| W[Recipe JSON-LD import]
    B -->|Social URL| M[Metadata and caption]
    B -->|Shared file| F[Bounded media processing]
    M --> D{Caption enough?}
    D -->|Yes| G[Decisions safety and routing]
    D -->|No, video| T[Transcribe audio]
    D -->|No, images| F
    T --> E{Text enough?}
    E -->|Yes| G
    E -->|No| F
    F --> O[Read visible text]
    O --> G
    G -->|Allowed| R[Responses structured extraction]
    G -->|Blocked or unavailable| Z[Stop import]
    R --> V[Validate against source evidence]
    V --> U[Existing unsaved Uni editor]
    W -->|Usable| U
    W -->|Missing or empty recipe| X[Select bounded visible recipe text]
    X --> G
    U --> S[User edits and saves]
```

The current Decisions call screens text before Responses extraction and returns
recipe-count, ingredient, and step signals. Release 2 can use those signals at
the `Caption enough?` and `Text enough?` gates after testing them on real posts.

## Release 1: caption-based MVP

**Scope.** Public TikTok, Instagram, and YouTube post URLs for which the
acquired caption explicitly contains usable recipe content. This is a
caption-based feature; the release does not claim to hear speech or read video.

### Build

1. Add a narrow social-host router to `operations/app/imports.py`. Keep the
   existing `POST /v1/import` request and response shape and the website
   JSON-LD path. Validate exact hostnames and permitted URL forms on the server.
   Gate each platform separately so a failing extractor can be disabled.
2. Add `operations/app/social_import.py` with one public operation,
   `import_social_caption(url, openai_client) -> dict`. Hide the metadata fetch,
   extraction, and mapping inside it. Use `yt-dlp` for metadata only; do not
   download video. Bound acquisition time, caption length, and response size.
   Accept only public posts. Run the downloader with egress controls that block
   private, loopback, link-local, and metadata addresses, including its
   secondary requests. The initial URL checks in `fetch.py` do not cover
   requests made inside `yt-dlp`. Do not enable the social route until the
   deployed downloader has this isolation.
3. Add a small Pydantic `CaptionRecipeExtraction` contract. Request verbatim
   ingredient and instruction snippets, a recipe count, and a title when
   supported by the caption. Call `client.responses.parse(...,
   text_format=CaptionRecipeExtraction)` once. Map verbatim ingredient lines
   through `parse_ingredient`. Take creator and source URL from metadata, not
   the model. Validate that returned snippets and every numeric quantity have
   support in the caption. A schema-shaped answer is not proof of accuracy.
4. Return the existing `ImportedRecipe` fields. If a post has some verified
   recipe content but lacks steps or ingredients, return a partial draft with
   the existing missing-field warnings. If it has no verified recipe content,
   return `no_recipe_found`. If it contains several distinct recipes, return
   `multiple_recipes` and offer manual entry; selection comes later if real
   examples justify it. Add these error codes and clear copy to `APIClient.swift`
   and `RecipeImportView.swift` without changing the editor save path.
5. Pin a tested OpenAI Python SDK version in `operations/requirements.txt`.
   Keep `OPENAI_API_KEY` server-side. Use a configurable extraction model that
   supports Responses Structured Outputs; start evaluation with `gpt-6-luna`.
6. Add fixture tests in `operations/tests/test_social_import.py` for the host
   router, metadata failure, a complete caption, a partial caption, a
   non-recipe, multiple recipes, unsupported quantities, and API refusal.
   Mock acquisition and OpenAI. Add one regression test for website JSON-LD.

**Model calls after Release 1.6.** One Decisions request, then one Responses
Structured Outputs call per social post that reaches extraction. No audio,
frame, or dish-photo call.

**Shipping gate.** Before claiming support for a platform, verify at least
one current public post from that platform in the deployed environment. If
`yt-dlp` cannot reliably access it, leave that platform disabled. Record the
URL, date, outcome, and failure reason; public posts can disappear later.

### Human checkpoint 1

1. In Uni, paste a public caption-rich post that you have read in its source
   app. Compare every imported ingredient amount and step with the caption.
   Edit one line and Save draft. Reopen it from Drafts.
2. Paste a post with an ingredients-only caption. It may open a partial draft,
   but it must show Missing instructions and contain no invented step.
3. Paste a non-recipe post and a private or removed post. Neither creates a
   draft; each offers Create manually with an understandable reason.
4. Paste a normal recipe website URL. It still opens the same editable draft.
5. Start an import and tap Cancel. Check Drafts: no new recipe appears.

**Pass:** all five checks, with the edited line surviving Save. **Likely
failure:** a plausible-looking amount or step that is absent from the caption
means the evidence check is too weak. Do not move to Release 2 until fixed.

**Record:** tested URLs and dates, which platforms passed, backend test result,
median and slowest observed import time, and OpenAI usage per test import.

## Release 1.5: website text fallback

**Scope.** Web pages whose Recipe JSON-LD is absent or has no ingredients and
instructions. A usable JSON-LD recipe keeps the existing no-model path.

### Build

1. Reuse the bounded, public-address HTML fetch. Parse the fetched HTML locally;
   discard scripts, hidden elements, navigation, footers, and forms. Select the
   page title and recipe ingredient and instruction blocks, including a recipe
   card outside the main article. Cap each block and the full model excerpt.
2. Skip the model when local selection finds no recipe lines. Otherwise make one
   Structured Outputs extraction call with the selected text, never the HTML.
   Accept only ingredient, step, and title snippets that occur verbatim in that
   text. Return the existing partial draft warnings for missing fields.
3. Preserve a title-only JSON-LD result if the text fallback cannot complete.
   Keep the key server-side and log usage and stage duration without page text.
   Add fixtures for JSON-LD bypass, page chrome, a recipe card outside the
   article, long sections, unsupported model quantities, and irrelevant pages.

**Model calls after Release 1.6.** Zero for usable JSON-LD or a page without
recipe evidence; one Decisions request and one Responses call otherwise. The
selected excerpt is capped at 8,000 characters.

### Human checkpoint 1.5

1. Import a recipe web page without usable Recipe JSON-LD. Compare each amount
   and step with the visible page, edit one line, save, and reopen the recipe.
2. Import a standard JSON-LD recipe page. It should still succeed without an
   OpenAI call.
3. Import a non-recipe page. It should report no recipe without an OpenAI call.

**Pass:** the first draft matches the page, the other two paths avoid model
work, and website import still opens an editable unsaved draft.

**Record:** URLs and dates, selected excerpt length, input and output tokens,
incorrect fields, and observed latency.

## Release 1.6: decision gate before text extraction

Use one `OpenAIImportGateway` for caption and website text extraction. It sends
the bounded source text to Decisions first. Two predicate questions check for
instructions aimed at the model and unsafe requests. A high-probability flag
blocks the import; a missing, refused, or malformed answer stops extraction.
The request also asks for recipe count and whether the source contains explicit
ingredients and steps. Keep those values for Release 2 routing. Do not use them
yet to reject a sparse caption or skip extraction.

The first screening threshold is 0.90. Test it against labeled real recipe
pages, captions, harmless quoted instructions, and attack examples before
treating it as a reliable safety boundary. Keep the extraction prompt's
untrusted-source instruction and verbatim evidence check. A Decisions result
does not prove that source text is safe or that a recipe is accurate.

**Human checkpoint 1.6.** Import one normal caption and one website text
recipe. Confirm one Decisions request precedes each Responses request. Try a
page with a direct prompt-injection instruction, and confirm extraction does
not run when Decisions flags it. If Decisions is unavailable, import should
fail without running extraction. Standard Recipe JSON-LD should still require
no model calls.

## Release 2: spoken recipes and durable work

**Scope.** Public videos whose captions omit details spoken in the audio.
Caption-only posts should remain fast and should not download media.

### Build

1. Add an `import_jobs` migration with `id`, `user_id`, normalized source URL,
   state, stage, bounded result and evidence JSON, error code, timestamps, and
   lease fields. Use owner-only RLS and test that one user cannot read another
   user's job. Retain results and transcripts for a defined short period, then
   delete them. Keep job state separate from recipe tables. Only the server
   worker may use the Supabase secret key to claim and update jobs.
2. Add `POST /v1/import/jobs` to start social work and a cancellation action in
   FastAPI. Keep `POST /v1/import` for the existing website contract and older
   clients. Have the app read its own job status directly from Supabase under
   RLS, consistent with the repository's read/write split. Add a single Python
   `ImportJobWorker` that claims work with a conditional update and lease;
   avoid stored procedures and SQL business logic. A restart must not strand
   a job forever. Cache metadata and transcript by job so a model retry does
   not repeat media acquisition.
3. Add `DecisionRouter` after metadata acquisition. Ask independent questions
   in one Decisions request: a `choice` named `recipe_count` with `none`,
   `one`, `multiple`, and `unclear`; a `predicate` for explicit ingredients;
   and a `predicate` for usable steps. If a caption is plainly complete by a
   tested deterministic rule, go straight to extraction. Use uncertain
   answers to gather evidence, not to reject the post. Calibrate any
   high-confidence rejection threshold on labeled Uni examples.
4. If caption evidence is incomplete, download audio only, check that it has
   an audio stream, and use `ffmpeg` to create a bounded transcription file.
   Call `/v1/audio/transcriptions` once. Check the API's current upload limit;
   compress or split longer audio without cutting through a sentence. Call
   Responses Structured Outputs once on caption plus transcript. Use source
   tags so a quantity heard in speech is distinguishable from one in caption.
5. Update `APIClient.swift`, `RecipeStore.swift`, and `RecipeImportViewModel` for
   start, progress, polling, cancellation, and result. A completed result still
   opens the existing unsaved editor. The UI names the current stage without
   promising a percentage. Add worker tests for lease recovery, cancellation,
   no-audio videos, per-user limits, and the rule that a job never saves a
   recipe before the user's explicit Save or Publish action.

**Model calls.** One Decisions request only when its result can skip audio or
avoid a wasted extraction. One transcription call if audio is needed. One
Responses extraction after all required text is gathered. Log usage and
duration for each stage; if Decisions does not prevent material work on the
test corpus, remove that gate.

### Human checkpoint 2

1. Paste a current public video with a sparse caption and spoken amounts or
   steps. Compare the draft against what you hear. Save it, then reopen it.
2. Paste a caption-rich video. It should finish without an audio stage.
3. Import a silent video with a sparse caption. It must not invent spoken
   details; it should return a partial draft or a specific incomplete result.
4. Start a spoken-recipe import, leave the screen, return, and confirm the job
   reaches a result. Repeat with Cancel; no draft should be saved.
5. Restart the worker during a test job. The job should resume or fail with a
   recoverable error, not remain in progress indefinitely.

**Pass:** spoken evidence appears accurately, caption-rich posts avoid audio,
and work survives interruption. **Likely failure:** the app spins forever
because a claimed job was never released after a worker exit.

**Record:** tested URLs, job stage timings, transcription accuracy notes,
percentage of posts that skipped audio, cost per completed draft, and worker
restart result.

## Release 3: on-screen text and image posts

**Scope.** Silent or sparse-caption videos with visible recipe text, plus
public image carousels. Only inspect images when caption and audio evidence
leave a gap.

### Build

1. Add `VisualEvidenceExtractor` to the worker. Use bounded `ffmpeg` frame
   sampling for videos and an image-post source such as `gallery-dl` where
   metadata-only acquisition cannot retrieve the images. Cap frames, pixels,
   file bytes, and processing time. Treat every media URL as untrusted.
2. Try local text reading on selected images if the deployment can support it.
   If text is unclear, send only selected frames to a vision-capable Responses
   model with a strict visible-text schema. Record the frame and timestamp for
   each recovered line. Do not make a separate dish-photo selection call in
   this release.
3. Merge caption, transcript, and visible text as labeled evidence. The final
   Responses extraction must flag conflicting quantities instead of silently
   choosing one. Extend the draft warnings and editor summary so the cook can
   compare the conflicting source values. Never add quantities for repeated
   food names merely because the names match.
4. Add fixtures for a silent video, a carousel, small overlaid text, text that
   is not part of the recipe, and conflicts between speech and screen. Include
   a cost regression test proving caption-complete posts do not enter the
   visual stage.

**Model calls.** A vision Responses call only when bounded local text reading
cannot recover needed lines. Final structured extraction uses the combined
evidence. Try a Decisions predicate or score on candidate frames only after
measuring that it avoids enough vision work to justify the extra request.

### Human checkpoint 3

1. Import a silent video with an amount shown only on screen. Compare the
   imported amount and unit with a paused source frame.
2. Import an image carousel containing an ingredient list and method. Confirm
   the draft follows the images in order.
3. Import a video that says one amount but displays another. The editor must
   show a conflict warning and leave the choice to you.
4. Repeat a caption-rich Release 1 post. It should still avoid media work.

**Pass:** the first two drafts reflect visible evidence, the conflict is
visible, and the last post remains cheap. **Likely failure:** the model treats
a decorative overlay or unrelated comment as an instruction.

**Record:** URLs or retained test assets, frames inspected per post, vision
calls per import, observed cost, and every incorrect or unsupported field.

## Release 4: direct sharing and blocked-post fallback

**Scope.** Import from the iOS share sheet and from files the user explicitly
provides when server-side retrieval is blocked.

### Build

1. Add a Share Extension accepting URLs, images, and video. Plan the
   authenticated handoff with the app's existing Supabase session before
   adding a new target. Do not put a long-lived backend or OpenAI key in the
   extension. Test the handoff on a physical device.
2. Add an authenticated, bounded media-upload endpoint and short-lived worker
   storage. Check file type from content, not only the filename. Enforce size,
   duration, and per-user limits. Reuse the Release 2 and 3 evidence pipeline;
   do not create a second recipe extraction implementation.
3. Keep URL and file imports in one editor review flow. Add specific errors for
   inaccessible posts, unsupported media, oversized files, and expired
   sessions. Make user-provided files removable on cancellation and account
   deletion.
4. Review platform success rates and real user corrections. Consider a
   multiple-recipe selection flow only if tested examples warrant it. Do not
   use a Decisions score as an automatic quality guarantee; compare it with
   actual corrections first.

**Model calls.** Reuse the same routing, transcription, vision, and final
Structured Outputs calls. A shared URL with a complete caption should still
take the caption path.

### Human checkpoint 4

1. From Instagram or TikTok, share a public post to Uni. Confirm Uni opens
   the resulting editable draft and preserves its source attribution.
2. Share or upload a screenshot or video file from Photos. Compare imported
   content with the file. Save, reopen, and check the edit survives.
3. Share a post whose server URL is blocked. The app should offer the supported
   file path without claiming it fetched the post.
4. Cancel an upload; confirm no draft or orphaned media remains. Sign out and
   repeat; the app must require a valid session.

**Pass:** all four, including one physical-device share action. **Likely
failure:** the extension receives a URL while the app expects a file, or the
authentication handoff expires before upload.

**Record:** device/iOS version, originating app, shared content type, source
URL, upload size, result, and any remaining platform-specific failure.

## Engineering checks for every release

- Run the relevant fast Python tests without live social sites or OpenAI.
  Keep one fixture for each newly supported source and failure mode. Run one
  relevant validation command per implementation session unless a required
  gate or concrete risk calls for more. Follow `AGENTS.md` for simulator and
  Xcode test restrictions.
- Have the cook verify the checkpoint with current posts. Tests made from
  recorded metadata cannot prove a platform still allows retrieval today.
- Report the changed files, what ran, what the cook still needs to check, the
  expected result, and any unsupported platform. Keep a carry-forward note
  with tested URLs and dates, measured cost and latency, failed cases, the
  chosen model and SDK versions, and any thresholds learned from labels.
- Do not create a branch or rewrite history without asking. The repository is
  currently on `main`; do not initialize a PR stack there. If the cook later
  authorizes feature-branch work with several reviewable concerns, read the
  `gh-stack` skill and initialize the stack before editing.

## Source code and API references

- [Mealie Forager pipeline](https://github.com/davisschenk/mealie-forager#pipeline):
  metadata-first acquisition, audio conversion, persistent stages and retries.
  It is Rust and returns Mealie recipes, so adapt the behavior to Uni.
- [Pick-a-Recipe downloader](https://github.com/pickeld/pick-a-recipe/blob/main/video_downloader.py),
  [transcriber](https://github.com/pickeld/pick-a-recipe/blob/main/transcriber.py),
  [schema](https://github.com/pickeld/pick-a-recipe/blob/main/recipe_schema.py),
  and [pipeline](https://github.com/pickeld/pick-a-recipe/blob/main/pipeline.py):
  useful Python examples. Its pipeline eagerly downloads and processes video;
  Uni should gate those stages. Its README claims MIT but the referenced
  LICENSE file was absent when this plan was written. Confirm the license
  before copying any source verbatim.
- [OpenAI Decisions](https://developers.openai.com/api/docs/guides/decisions):
  `predicate`, `choice`, and `score` route work; independent questions can
  share a request. Calibrate thresholds on labeled examples.
- [OpenAI Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs?api-mode=responses):
  use Responses with a strict Pydantic schema for recipe fields.
- [OpenAI file transcription](https://developers.openai.com/api/docs/guides/speech-to-text):
  check the current recommended model and upload limit before Release 2.

These API and platform details were checked on 2026-10-12. Recheck them when
implementing a later release; social sites and SDKs change.
