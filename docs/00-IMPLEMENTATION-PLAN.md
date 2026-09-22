# Uni — implementation plan

The first sixteen phases built the app: accounts, schema, both sign-in
providers, the FastAPI service, recipes, folders, cover images and URL import.
Those phase docs are in `archive/`. They are history now, with two exceptions
that still bind:

- `archive/01-CONTEXT.md` — the architecture and the rule about where a write
  lives. Read it before touching the service.
- `archive/19-LIMITATIONS.md` — what the schema deliberately does not do.

## Where the design lives

The five-tab design and the original staging live in a Claude design project,
not in this repo:

- Project: `claude.ai/design/p/17e3fd75-7909-446d-9a7b-e9ee4868df3e`
- `Uni - implementation plan.dc.html` — the staging this document continues
- `Uni - all flows.dc.html` — every screen
- `Uni - handoff for coming soon features.dc.html` — the three blocked features
- `_ds/uni-design-system-…/` — colours, type, spacing, motion

The design system is transcribed into `Uni/Uni/Features/Shared/UniTheme.swift`.
Screens read tokens from there. Two gaps to know about: the design specifies
Inter, which has no iOS-loadable face in the repo, so the type scale maps onto
the system font at the same sizes and weights; and the design covers light mode
only, so the dark values in `UniTheme` are this app's reading of it.

## Done

| Stage | What shipped | PR |
|---|---|---|
| Design tokens and the dock | `UniTheme`, four icon-only destinations, a floating create button, drag to scrub, shrink on scroll, glass that adapts to dark | #24 |
| Kitchen | Folder tiles above the recipes, drag a recipe onto one to file it, folders that open, the adaptive palette | #25 |
| Draft exit | Compare edited values against loaded ones, offer Save draft or Discard changes, keep the editor open on a conflict | `anlon-draft-confirm` |

URL import was built separately, on `main`, in #22. It covers what the old
phase 13 doc specified: blocked address ranges, extraction into the same
`RecipeInput` shape, and review before save.

## Two constraints that shape everything below

**Publish is not visibility.** `archive/19-LIMITATIONS.md` is explicit that
`draft` and `published` are completeness states. They must not be overloaded to
mean public. The feed, folder sharing and author bylines all wait on a separate
`visibility` field with its own RLS policies.

**Where a write lives is already decided.** From `archive/01-CONTEXT.md`: more
than one table, or logic deciding whether a write is allowed, goes to FastAPI.
Everything else stays on the client. Tags are part of a recipe write, so they
go through FastAPI. Photo uploads and profile fields stay client-side.

## The stages

Stages 1 and 2 need no schema change. Stage 3 is the first migration.

### Stage 1 · Gallery and list

No schema change · `Features/Library/LibraryView.swift`,
`Features/Folders/FolderDetailView.swift`, new
`Features/Shared/RecipeGallery.swift`

Kitchen and the folder screen both show recipes as rows. The design offers a
toggle between rows and a photo gallery, and the gallery is the one that suits
a cook scanning for something they recognise. Cover images already exist and
`RecipeCoverImage` already signs URLs, so this is layout work.

Build one grid that both screens use: two columns, 4:3 covers at `--r-md`,
title and metadata in a tight strip beneath. Keep the toggle in the header, and
keep the choice per screen rather than global, since a folder of twelve
desserts wants the gallery and a kitchen of three hundred recipes may not.
Recipes stay draggable in both.

Take the rewrite as a chance to finish what Stage 2 left rough. Kitchen's rows
are hand-built inside a `ScrollView`, because a `List` row swallowed the drop
onto a folder tile. The row spacing and dividers have not been designed, only
made to work.

**Checkpoint.** Switch Kitchen to gallery and the covers fill the screen two
across, with drafts still marked. Switch back and the rows return. Open a
folder, switch it to gallery, go back to Kitchen: Kitchen is still in the mode
you left it. Drag a recipe onto a folder tile from either mode.

### Stage 2 · Inside a folder

No schema change · `Features/Folders/*`

Stage 2 of the old plan gave a folder a screen that lists its recipes. The rest
of it is still missing: **Add recipes** and **Share folder** under the header,
and a menu for add-from-unfiled, edit-what's-in-here, and rename.

Selection is a full-screen mode with a counted CTA, looping over `setFolder`
per pick. Those are several single-table writes, so they stay on the client
under the split rule. Rename reuses `renameFolder`, including the duplicate
name error it already returns.

Nothing unfiles a recipe from Kitchen yet. Removing one from a folder means
opening the recipe and using its folder picker. Edit-what's-in-here is where
that belongs.

**Share folder** opens a Coming soon sheet. Sharing needs the visibility model,
and a link that does not resolve is worse than saying not yet.

**Checkpoint.** Open a folder, add two unfiled recipes in one pass, remove one,
rename the folder, then delete the folder from the folder screen. The recipes
survive, as `archive/12-phase-10-folders.md` requires.

### Stage 3 · Tags

Migration · `operations/app/{validation,recipes}.py` · `Models.swift`, editor,
detail

Tags are free text. Cuisines, flavours, occasions, whatever the cook would
search for, so there is no controlled vocabulary to model. Add
`recipe_tags(recipe_id, user_id, name)` with `primary key (recipe_id, name)`, a
check on trimmed length 1 to 40, an index on `(user_id, name)`, and the same
owner-only RLS policy the other five tables use. Store names as typed and
compare them case-insensitively.

A recipe write already replaces two child tables in `_replace_children`. Tags
become the third, with `tags: list[str]` on `RecipeInput` and de-duplication in
validation. Tags are deliberately not part of `missing_for_publish`. A recipe
with no tags is finished.

In the UI: square 4px chips under the title on detail, and a free-text field in
the editor between notes and ingredients that suggests from the cook's existing
tag names. Chips look different from folder pills on purpose. A tag describes,
a folder files.

**Checkpoint.** Add three tags, save, force-quit, reopen: all three are there.
Add the same tag twice and one is stored. A second account cannot read them,
which means extending `supabase/tests/rls.test.sql`.

### Stage 4 · Search

No schema change · `RecipeStore.load()`, new `Features/Search/SearchView.swift`

The blocker is small and specific. `fetchLibrary()` selects
`"*, recipe_folders(folder_id)"`, so the list holds no ingredient text to match
against. The single-recipe query next to it already embeds children, which is
the shape to copy. Extend the embed to `ingredients:recipe_ingredients(text),
tags:recipe_tags(name)` and search in memory across title, ingredient text and
tag name. One query, no new endpoint, and a result can say why it matched,
because the match site is known locally.

The Folders scope matches the same string against folder names and counts
matching members. Keep it a hard toggle rather than one merged list. A folder
hit answers "where did I put it"; a recipe hit answers "which recipe".

Feed search is not in this stage. Searching other people's recipes belongs to
the feed and stays behind the Coming soon screen. The field on Kitchen searches
your kitchen and says so in its placeholder.

**Checkpoint.** Search an ingredient you know is inside one recipe but not in
its title. It comes back, labelled as an ingredient match. Switch to Folders
and the same string returns folders. A nonsense string gives the empty state,
not a blank screen.

**Revisit when** a kitchen passes roughly 500 recipes, or the embed makes the
list query slow. Postgres full-text search over a generated `tsvector` is a
migration plus one query change, and it keeps this UI.

### Stage 5 · Ingredient and step photos

Storage and policy migration · reuses the `Features/Covers/*` pattern

This is the additive change `archive/19-LIMITATIONS.md` reserved. `image_path`
exists on both child tables and is always NULL. Add a `recipe-steps` private
bucket with the same `(storage.foldername(name))[1] = auth.uid()` policy as
covers, a path of `<user_id>/<recipe_id>/<child_id>.jpg`, and reuse
`CoverUpload` and `RecipeCoverImage` nearly unchanged.

One ordering hazard, and it is the one place this stage can leave orphaned
objects. `_replace_children` deletes and re-inserts child rows on every save,
so child ids are not stable across writes. Either key the storage path on
position, or make the replace an upsert on `(recipe_id, position)`. Decide
before writing the upload path, not after.

**Checkpoint.** Add a photo to ingredient 3 and step 1, save, reopen: both are
there. Reorder the steps and the photos travel with their text. Delete the
recipe and the bucket holds nothing.

### Stage 6 · Profile

Migration (`profiles`) and an avatar bucket · `MainTabView.swift` to
`Features/Profile/`

Profile is one Sign out row. It grows into photo, display name, stats and
settings. Add `profiles(user_id primary key, display_name, handle, avatar_path,
units, appearance)` with owner-only RLS, and a public-read `avatars` bucket,
because avatars must stay readable once the feed arrives. The dock's Profile
icon becomes the avatar.

Stats come from data already loaded: recipes, imported (`sourceURL != nil`),
folders. **Cooked** has nothing behind it. Either drop the tile or add a
`cooked_at` log. That is a product call, not a technical one.

Connected accounts renders but routes to Coming soon. Account deletion is not
built: `archive/16-phase-14-deletion-polish.md` specifies `DELETE /v1/account`
and there is no `account.py`, so building it to that spec is part of this
stage, under Settings.

**Checkpoint.** Set a photo and a name. The dock icon changes and both survive
a relaunch. Counts match what Kitchen shows. Deleting the account returns to
sign-in with every row and object gone, the checkpoint
`archive/16-phase-14-deletion-polish.md` already defines.

## Blocked, shipping as Coming soon

Three features in the design have no honest partial version. They ship as
`ComingSoonView` screens, which they do today, and become real work when their
blocker clears. Each has a handoff doc in the design project stating the goal,
the blocker, the data it needs, and how we would know it worked.

**Social import and pre-import.** Blocked on platform access, not on our
schema. TikTok and Instagram captions need an official API grant or an OS
share-extension path. Pre-import also needs a corpus of recipes to import from.
Until then the New sheet offers scratch and URL.

**Feed.** Blocked on the visibility model: a `visibility` column, a second set
of RLS policies, public author profiles, and an answer on moderation. Folder
sharing rides along on the same work.

**Pantry.** Blocked on ingredient normalisation. "2 tbsp unsalted butter",
"butter, softened" and "Butter" are three strings and one ingredient. It needs
a canonical ingredient table and a matching pass before any count, graph or
suggestion means anything.

## How a Coming soon screen behaves

One component, `ComingSoonView`, so an unbuilt feature always reads the same
way: the **Coming soon!** headline, one sentence naming what the page will do
for you, and nothing tappable. No greyed-out controls, no sample data, no
sign-up capture. A screen that says one true sentence beats one that pretends.

Copy follows the design system's voice: sentence case, second person, and no
emoji beyond the single exclamation mark the brief asks for.
