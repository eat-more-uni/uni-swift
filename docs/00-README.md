# Uni build docs — how to use this set

The app is built. What is left is the five-tab design, in six stages. Each
stage is one document, one working session, and several checkpoints you verify
with your own eyes before the agent goes on.

`archive/` holds the sixteen phase docs that built the app. Two of them are
still binding and are not history:

- `archive/01-CONTEXT.md` — the architecture, and the rule about where a write
  lives.
- `archive/19-LIMITATIONS.md` — what the schema deliberately does not do.

## The rule

**Paste `archive/01-CONTEXT.md` first in every new session. Then `01-STATUS.md`.
Then exactly one stage doc. Nothing else.**

Giving an agent three stages at once is how you get a half-finished stage 1
buried under a broken stage 4.

## Stop at every checkpoint

Each stage is cut into steps, and every step ends in a checkpoint. A checkpoint
is a full stop. The agent states what it changed, you run the steps yourself,
and you say pass or fail before anything else is written. An agent that reports
three checkpoints at once has not tested them.

Checkpoints are numbered by stage, so `CHECKPOINT 3.2` is the second in stage 3.

## Carrying state between sessions

Each stage ends with a carry-forward block: the values, commits and decisions
the next stage needs. Save it. Paste it after `01-STATUS.md` when you start the
next stage.

## Order

| Doc | Stage | You'll see |
|---|---|---|
| `02-stage-01-gallery-list.md` | Gallery and list | Covers two across, and rows that were designed |
| `03-stage-02-folder-screen.md` | Inside a folder | Add several recipes in one pass, remove one |
| `04-stage-03-tags.md` | Tags | Three tags that survive a force-quit |
| `05-stage-04-search.md` | Search | An ingredient match, labelled as one |
| `06-stage-05-step-photos.md` | Ingredient and step photos | Photos that travel with reordered steps |
| `07-stage-06-profile.md` | Profile | An avatar in the dock, and an account that deletes |

`01-STATUS.md` is the standing picture: what is built, the two constraints, and
the three features that stay behind a Coming soon screen. Read it, don't paste
it as a stage.

`social-recipe-import-handoff.md` is a separate, release-by-release plan for
replacing the social-import Coming soon path. It is not one of the six design
stages. Start it only when that work is requested.

## Design system

`design-system.md` is the design system: tokens, components, motion and copy
rules. It is the source of truth. Where the Claude design project's `_ds/`
folder disagrees with it, the repo wins. `planned_work.md` lists decided but
unstarted work.

## Design assets

The design lives in a Claude design project. These docs do not depend on it.
Everything a stage needs to be built correctly is written here, in words.

The design project is still where the pictures are, and a stage doc says so
where a screen's look matters. A stage may pull assets from it through the
design MCP: the wordmark, icons, and the token values already transcribed into
`Uni/Uni/Features/Shared/UniTheme.swift`. Run `/design-login` once per session
before an agent reaches for it.

Flows are different. Screens in a design tool drift from what shipped, and an
agent reading a stale flow will build the wrong thing confidently. So flows get
pulled once, into `flows/`, as plain reference files you can read and correct.

### One-time setup: build the flow files

Run this once, before stage 1. It needs `/design-login` first.

> Read the Uni design project at
> `claude.ai/design/p/17e3fd75-7909-446d-9a7b-e9ee4868df3e` through the design
> MCP, using `Uni - all flows.dc.html` and
> `Uni - handoff for coming soon features.dc.html`.
>
> Write one Markdown file per stage into `docs/flows/`, named for the stage:
> `stage-01-gallery-list.md` through `stage-06-profile.md`.
>
> Each file covers only the screens that stage touches, and holds:
>
> 1. **Screens.** One heading per screen, with its purpose in a sentence.
> 2. **On the screen.** Every element, top to bottom: what it is, what it
>    shows, and which `UniTheme` token sets its colour, size or radius. Name
>    the token, not a hex value.
> 3. **What the cook can do.** Each action, what it changes, and where it
>    leads.
> 4. **States.** Empty, loading, error, and any selection or edit mode.
> 5. **Copy.** Every string, exactly as it should ship. Sentence case, second
>    person, no emoji.
> 6. **Open questions.** Anything the design shows that the schema cannot back
>    yet, or that contradicts `docs/archive/19-LIMITATIONS.md`.
>
> Describe what is on the screen, not how to build it in SwiftUI. Where the
> design and the shipped app disagree, write down both and flag it under open
> questions rather than picking one.
>
> Do not copy images. Reference an asset by the design project path where a
> screen needs one.

Read the files it produces before you trust them, and fix anything that reads
as invented. They are reference material for every stage after this, so an
error here is one you will pay for six times.

### Then delete the handoff docs

Once `flows/` is written and you have read it, delete
`Uni - handoff for coming soon features.dc.html` and
`Uni - implementation plan.dc.html` from the design project. Their contents now
live in `01-STATUS.md` and in these stage docs. Leaving them in place gives you
two plans that will disagree within a month, and the one in the design tool is
the one nobody updates.

Keep `Uni - all flows.dc.html`, `UniScreen.dc.html` and the `_ds/` design
system. Those are the pictures and the tokens, which this repo does not hold.
