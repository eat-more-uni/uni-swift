# Uni

Uni is a native iOS recipe app built with SwiftUI, Supabase, and a small
FastAPI service.

The iOS app reads directly from Supabase through PostgREST. Recipe writes
that span multiple tables go through the FastAPI service.

## Repository layout

- `Uni/`: Xcode project and Swift source
- `operations/`: FastAPI service
- `supabase/`: database migrations and tests
- `docs/`: one doc per remaining stage, plus `01-STATUS.md` for what is built.
  Start at `docs/00-README.md`
- `docs/archive/`: the phase docs that built the app, including the
  architecture rules in `01-CONTEXT.md` and the schema limits in
  `19-LIMITATIONS.md`
- `docs/testing.md`: test suites, fixtures, how PRs are verified and merged

Copy `Uni/Secrets.xcconfig.example` to `Uni/Secrets.xcconfig` and add the
deployed API URL, production Supabase URL, and publishable key. The Xcode
project includes this ignored file for remote builds.

## Worktrees

Keep ignored local configuration in the main checkout, then install the
repository's shared Git hook once:

```sh
./scripts/install-worktree-hooks
```

When Git creates or checks out a worktree, the hook links these files from the
main checkout when they exist:

- `Uni/Secrets.xcconfig`
- `operations/.env`

The hook never replaces an existing file. Run `./scripts/worktree-sync-links`
from any checkout to create or repair the links in every worktree.

## Local backend

Start Supabase and the FastAPI service from any checkout or worktree:

```sh
./scripts/run-backend
```

The script starts the Docker-based Supabase stack, applies pending local
migrations, and launches FastAPI with the local Supabase credentials. It also
writes the ignored `Uni/Local.xcconfig` file used by Debug simulator builds.

Select **Uni Local** in Xcode and run on a simulator to use local Supabase and
FastAPI. The simulator login screen has a local-only sign-in button backed by
Supabase anonymous auth. A physical-device Debug build and a Release archive
use the remote values from `Uni/Secrets.xcconfig`.

To inspect production data on a simulator, select **Uni Production Preview**
and run. This scheme uses the deployed API and production Supabase with the
same features and UI as the local build. Changes made in this scheme affect
production data. The preview does not require the local backend. Select
**Uni Local** to return to the local database.

The script keeps one Python virtual environment in the main checkout and
reuses it across worktrees. It installs packages on the first run and whenever
`operations/requirements.txt` changes. FastAPI runs the `operations/` code
from the worktree where you invoked the script.

## Social caption import

For TikTok and Instagram, paste a direct public post link in Uni, then paste
the written recipe caption. Uni does not fetch these posts or call a model
for this caption flow. It opens an editable, unsaved draft with attribution.
See [supported link forms and device checks](docs/social-post-captions.md).
Website JSON-LD import remains separate.

The pre-existing YouTube downloader is separate and remains off by default.
Its backend uses `OPENAI_API_KEY` and `SOCIAL_EXTRACTION_MODEL` (default
`gpt-6-luna`). It requires `SOCIAL_EGRESS_VERIFIED=1` on each deployment. Set it
only after verifying the deployed `yt-dlp` subprocess cannot reach private,
loopback, link-local, or metadata addresses through any request path. Local
tests and the Python socket guard do not establish deployed network isolation.

## Website text fallback

Website imports use Recipe JSON-LD when it supplies recipe content. If it is
missing or has no ingredients and instructions, the backend selects visible
recipe text from the fetched page and sends at most 8,000 characters to one
Structured Outputs call. Navigation, scripts, and unrelated page sections stay
out of the prompt. A page without recipe evidence does not call OpenAI.
Set `OPENAI_API_KEY` on the backend to enable this fallback;
`WEB_EXTRACTION_MODEL` defaults to `SOCIAL_EXTRACTION_MODEL` or `gpt-6-luna`.

Social captions and website text excerpts pass through an OpenAI Decisions
check before recipe extraction. It checks for instructions aimed at the model
and unsafe requests. A flagged source stops import; an unavailable or invalid
decision also stops extraction. The same request returns recipe count and
ingredient and step signals for future media routing. Usable website JSON-LD
continues to import locally without either OpenAI call. The decision is a
screening signal, so extraction still ignores source instructions and checks
that returned recipe lines occur in the source.

## Share a recipe link to Uni

Choose **Uni** in the iOS Share sheet for a post URL or text containing one.
When signed in, the Share Extension imports the link and shows a recipe preview.
Choose a folder if desired, then tap **Save draft**. Even a complete extraction
stays a draft; incomplete imports can also be saved for later review. The button
turns into a checkmark, and Uni sends a local notification. Tap it to open the
same saved draft in the editor, without extracting the link again. Publishing
requires tapping **Publish** in Uni. If notifications are unavailable, open Uni
yourself to review the saved draft. If the session has expired, the extension
queues the link and asks you to open Uni.

This is not a background import job: closing the sheet before saving can still
lose in-flight extraction. See [import reliability evidence and remaining Mac
checks](docs/import-reliability.md) for the current slice and later lifecycle work.
It accepts links, not image or video files.

The Debug Share Extension uses a labeled demo recipe by default, so its preview
does not call the backend or OpenAI. Set `SHARE_IMPORT_DEMO = NO` in
`Uni/Configuration.xcconfig` to test live extraction. The demo switch is
compiled out of Release and ProductionPreview. Saving a demo recipe still uses
the configured backend and Supabase project.

The app and Share Extension require the App Group
`group.com.eatmoreuni.uni` on both signing profiles. Register that group in the
Apple Developer account before testing on a device. In Instagram, share a
public post to Uni and check the preview against its caption. Cancel once and
confirm no recipe was saved. Save another post and reopen Uni to check its
ingredients, steps, cover, and chosen folder. Repeat while signed out; the
queued link should open after sign-in.

In Uni, choose **New > Find a recipe on Instagram** to browse posts. Use
Instagram's Share sheet to send the post back to Uni, then reopen Uni to
review the import. Instagram saved collections are not connected to Uni.
