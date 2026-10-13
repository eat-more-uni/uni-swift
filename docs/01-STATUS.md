# Where the app is

The standing picture. Read it at the start of a stage, don't paste it as one.

## Built

The sixteen phases in `archive/` built accounts, schema and RLS, magic link,
Google and Apple sign-in, the FastAPI service, recipe writes, the library list,
the editor with publish and conflict handling, detail and delete, folders,
cover images, URL import and auth linking.

On top of that, the design translation has shipped:

| What | Where |
|---|---|
| Design tokens: colour, type, spacing, radii, motion, shadow, the three sanctioned gradients | `Uni/Uni/Features/Shared/UniTheme.swift` |
| The dock: four icon-only destinations, a floating create button, drag to scrub between pages, shrink on scroll, glass that adapts to dark | `Features/Shared/UniDock.swift`, `MainTabView.swift` |
| Kitchen: folder tiles above the recipes, drag a recipe onto a tile to file it, folders that open | `Features/Library/LibraryView.swift`, `Features/Folders/` |
| Draft exit: compare edited values against loaded ones, offer Save draft or Discard changes, hold the editor open on a conflict | `Features/Library/Editor/RecipeEditorView.swift` |
| Coming soon: one component for every unbuilt feature | `Features/Shared/ComingSoonView.swift` |

## Two constraints that shape everything left

**Publish is not visibility.** `archive/19-LIMITATIONS.md` is explicit that
`draft` and `published` are completeness states. They must not be overloaded to
mean public. The feed, folder sharing and author bylines all wait on a separate
`visibility` field with its own RLS policies.

**Where a write lives is already decided.** From `archive/01-CONTEXT.md`: more
than one table, or logic deciding whether a write is allowed, goes to FastAPI.
Everything else stays on the client. Tags are part of a recipe write, so they
go through FastAPI. Photo uploads and profile fields stay client-side.

## Two gaps in the design translation

**Inter is not bundled.** The design system specifies Inter, which has no
iOS-loadable face in the repo, so `UniFont` maps the scale onto the system font
at the same sizes, weights and tracking. Bundling Inter and repointing the
tokens is a one-file change.

**Dark mode is our reading.** The design system covers light only. The dark
values in `UniColor` keep the same warm hues and invert lightness. They have
not been reviewed against a design.

## Known rough edges

- Kitchen's recipe rows are hand-built inside a `ScrollView`, because a `List`
  row swallowed the drop onto a folder tile. Their spacing and dividers were
  made to work, not designed. Stage 1 fixes this.
- Nothing unfiles a recipe from Kitchen. Removing one from a folder means
  opening the recipe and using its folder picker. Stage 2 fixes this.
- The shrink-on-scroll dock needs iOS 18, and Liquid Glass needs iOS 26. The
  deployment target is 17.0, which falls back on both.
- XCUITest cannot launch its runner on the current development machine, so
  `UniUITests` has not run for any of the design work. Unit tests do run.

## Blocked, shipping as Coming soon

Three features in the design have no honest partial version. They ship as
`ComingSoonView` screens, which they do today, and become real work when the
blocker clears.

**Social import and pre-import.** Blocked on platform access, not on our
schema. TikTok and Instagram captions need an official API grant or an OS
share-extension path. Pre-import also needs a corpus of recipes to import from.
Until then the New sheet offers scratch and URL.
The proposed release plan is in `social-recipe-import-handoff.md`; none of its
releases are implemented yet.

**Feed.** Blocked on the visibility model: a `visibility` column, a second set
of RLS policies, public author profiles, and an answer on moderation. Folder
sharing rides along on the same work.

**Pantry.** Blocked on ingredient normalisation. "2 tbsp unsalted butter",
"butter, softened" and "Butter" are three strings and one ingredient. It needs
a canonical ingredient table and a matching pass before any count, graph or
suggestion means anything.

## How a Coming soon screen behaves

One component, so an unbuilt feature always reads the same way: the
**Coming soon!** headline, one sentence naming what the page will do for you,
and nothing tappable. No greyed-out controls, no sample data, no sign-up
capture. A screen that says one true sentence beats one that pretends.

Copy follows the design system's voice: sentence case, second person, and no
emoji beyond the single exclamation mark the brief asks for.
