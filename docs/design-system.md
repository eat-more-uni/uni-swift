# Uni design system

This file is the design system. The code in `Uni/Uni/Features/Shared/` is its
implementation, and the two change together. The `_ds/` folder in the Claude
design project is older than both; when it disagrees with this file, this
file wins.

Every screen is built from the tokens and components below. If a screen needs
a value or a control that isn't here, add it here first, then build it.

## Principles

- **Photos carry the page.** Chrome stays flat and quiet so recipe covers do
  the work. Glass appears only on floating chrome: the docks and controls over photos.
- **Name the role, not the value.** Views ask for `UniColor.selected` or
  `UniFont.cardTitle`, never a hex code or a point size.
- **One way to do each thing.** One press style per kind of control, one sheet
  primitive, one empty state. Variation is a parameter, not a copy.
- **One surface per group.** Do not nest rounded cards or stack fills to show
  hierarchy. Use spacing, a divider, or one filled header within an outlined
  card.
- **Motion answers a touch.** Every animation starts from something the cook
  did, and none of them loop or decorate.
- **One primary action per decision.** Extra actions live in a menu, not beside it.
- **Visible only by choice.** The Kitchen, imports, copies and drafts start private. Anything shared shows a plain preview of who sees what first, and nothing publishes without a previewed choice.
- **Reuse before inventing.** Existing screens, shared components and copy rules come first. No global redesign inside a feature.
- **Mobile first.** Thumb reach, interruptions, Dynamic Type and Reduce Motion are part of done.

### Not Uni

- Engagement mechanics in the social beta: ratings, streaks, likes, comments, follower graphs, push nudges. Revisit only by owner decision.
- Stacked cards, many badges, loud gradients, decorative motion, emoji copy.
- Web patterns: hover affordances, modal piles, dense toolbars.

### Taste feedback

The gallery follows Pinterest's photo-led masonry with Uni's own warm canvas, terracotta and teal roles. Anlon owns taste: record his feedback here, in the matching section, so the next card inherits it.

## Color

Use role tokens in views. The palette below them exists so the roles have
something to point at; reach for it directly only inside `Shared/`.

| Role | Token | Light | Dark | Use for |
|---|---|---|---|---|
| Action | `UniColor.action` | ink1 `#1C1A17` | ink1 `#F7F5F1` | Neutral actions: "+", the edit checkmark, back and close |
| Active | `UniColor.active` | terracotta `#D96B3C` | terracotta | Brand and "you are here": the selected profile ring, the drafts badge |
| Selected | `UniColor.selected` | teal `#0F6E56` | teal | Picked items: selection checks and borders, Select All |
| Selected text | `UniColor.selectedInk` | `#0C5A47` | `#5FBFA3` | Teal used as text or icons |
| Destructive | `UniColor.destructive` | `#C8432F` | `#F0705C` | Text and outlines for deleting. Never a filled button |
| Secondary text | `UniColor.ink3` | `#6B6A63` | `#B3AFA6` | Supporting lines under a title |
| Meta | `UniColor.gray` | `#888780` | `#918D85` | Source sites, counts, captions |
| Ingredient chip | `UniColor.ingredientChip`, `ingredientChipText` | `#E5E2DA`, ink1 | `#34322F`, ink1 | Step text linked to an ingredient |
| Timer chip | `UniColor.timerChip`, `timerChipText` | terracotta wash, `#B4521F` | terracotta wash, `#E8A06B` | Step text that starts a timer, with a timer icon |

Surfaces: `canvas` is the page; `surfaceWarm` and `surfaceWarm2` fill empty
cover cells and placeholders; `hairline` and `hairlineStrong` draw dividers
and outlines. `canvasInverse` is for section headings, which read as the
opposite of the page.

Terracotta and teal never share a control. Red appears only on destructive
text and outlines.

## Type

| Token | Size / weight | Use for |
|---|---|---|
| `section` | 26 bold | Page and section headings: Folders, Recipes, a folder's name, a recipe's title on its page |
| `title1` | 21 semibold | Reserved; prefer `section` or `title2` |
| `title2` | 17 semibold | Headings inside a page: Ingredients, Instructions, Notes; empty state titles |
| `sheetTitle` | 17 semibold | The title line of a panel |
| `body` | 16 regular | Reading text: ingredients, steps, notes |
| `bodySmall` | 14 regular | The supporting line in a panel |
| `label` | 14 medium | Folder names, tags |
| `rowTitle` | 15 medium | Recipe titles in a list row |
| `cardTitle` | 13 medium | Recipe titles under a gallery cover |
| `cardMeta` | 10 medium, gray | The source site under a gallery cover |
| `meta` | 12 medium, gray | Counts and captions |
| `button` | 15 semibold | Panel buttons |
| `buttonSmall` | 14 semibold | Pill buttons in a top bar |
| `buttonPlain` | 16 semibold | Plain text buttons, like Save and Paste |
| `tag` | 13 medium | Filter tags in Kitchen's tag bar |
| `dockLabel` | 10 medium | Labels under action dock icons |
| `badge` | 13 semibold rounded | Counts on folder covers and the drafts preview |
| `overline` | 11 semibold, tracked, uppercase | Small labels above a group |

Sentence case everywhere. Headings use `section`; nothing else is bold.

### Editable fields

Heading edits keep their display typography and use a single underline. Other
text and value inputs use an unfilled rounded outline. A compound input uses
one outline; spacing or a hairline may separate its values. Management
controls sit inside reserved edge padding, so showing them does not resize the
field. A field never combines an underline and an outline. Label outlined
fields when their value is not clear from context.

## Space, radius and geometry

- **Spacing** is a 4pt scale: `UniSpace.s1` (4) through `s12` (48). Use the
  scale, not literals.
- **Radius** grows with the surface: `xs` 6, `sm` 12, `md` 16, and `lg` 20.
  Reserve `pill` for capsules.
- **Gallery:** an 8pt margin to the screen edge (`GalleryLayoutMetrics.bezel`),
  12pt between columns, 16pt between rows. Columns target 180pt, with at
  least two.
- **Folder covers** are rectangles at 90% of the golden ratio
  (`FolderTileShape.edgeRatio`), upright in Kitchen and on their side in all
  folders. Inside, the first photo takes the golden share of the long side
  and two more split the rest, with 1pt canvas-colored gaps between them.
- **Top bar** is 52pt tall. Headings sit 16pt above the content they head.

## Surfaces and glass

- Page content sits on `canvas` with no glass.
- Floating chrome is frosted: the docks (`uniDockGlass`, frosted at 73%) and
  the rounded squares over a photo (`uniGlass`, with a float shadow).
- Colors inside glass are resolved from the color scheme directly, because a
  dynamic color inside glass keeps its old value until the view redraws.

## Motion

| Token | What moves |
|---|---|
| `standard` (0.12s) | Presses and small state changes |
| `liquid` (spring) | Toggles, edit mode bars and docks swapping |
| `glide` (0.32s) | Switching dock tabs |
| `scatter` (spring 0.42s) | Folder cover photos flying to their places |
| `contract` / `expand` | A folder cover's pulse before it opens |
| `drop` / `lift` | A top panel arriving and leaving |

Named moves, built once and reused:

- **Recipe zoom.** A gallery cover grows into the recipe page's cover, with
  the title, source and folders on a card under it, and the card's bottom
  edge follows a beat behind until it fills the screen. The gallery zooms in
  around the cover like a camera moving in, with a light dim, and the dock
  drops away. Back, a swipe from the left edge, or a pull down from the top
  reverses it; a recipe scrolled past its cover slides away instead. It runs
  on springs in `CoverZoomTransition.swift`, moving pictures of the gallery
  and a still copy of the recipe page, never the live screens. Reduce Motion
  fades instead.
- **Folder open.** The tapped cover contracts to 93%, springs to 103%, and
  zooms. The page opens with the cover's mosaic in place, and its three photos
  scatter to their spots in the grid while the zoom finishes.
- **Bar swap.** Edit mode slides the old top bar up and out and the new one
  down in; the dock swaps the same way from the bottom.
- **Tab slide.** A swipe between dock tabs slides the new tab in from the
  side it sits on in the dock.

Folder zooms, and recipe zooms outside Kitchen's stack, need iOS 18.
Earlier systems push without them. The recipe zoom in Kitchen works on
iOS 17.

### Press feedback

There are two press styles, and components choose them. Feature code never
sets a button style.

| Kind of control | Feedback | Components |
|---|---|---|
| Glassless controls: icons, text, pills, chips | Grow to 108% | `UniIconButton`, `UniTextButton`, `UniWideButton`, `UniTagChip`, `UniSegmentedPicker` |
| Cards, tiles and floating buttons | Shrink to 98% | `UniTileButton`, `UniTileLink`, `UniFloatingButton` |

### Haptics

A light impact for actions, a selection tick for toggles and picking items.
Components play them; screens don't.

## Components

All live in `Uni/Uni/Features/Shared/` and appear in the component catalog
(Profile, debug builds).

### Buttons

- **`UniIconButton`** shows an SF Symbol with no background. Sizes: `compact`
  (13pt), `navigation` (20pt) for back, close and overflow, `regular` (26pt)
  for a screen's main action. Tint defaults to `action`.
- **`UniTextButton`** is a word, `plain` or `filled` in a pill. Give
  `widestTitle` when the title toggles ("Select All" / "Deselect All") so the
  pill keeps its width.
- **`UniWideButton`** is a full-width 40pt pill for panel choices: `filled`
  for the choice being confirmed, `plain` (outlined) for the rest. Destructive
  choices are plain with `destructive` text.
- **`UniIconMenu`** is an icon that opens a menu, drawn like `UniIconButton`.
- **`UniBackButton`** and **`UniCloseButton`** are the back chevron and the
  close cross, both `navigation` size.
- **`UniFloatingButton`** is a frosted rounded square for chrome over a
  photo: a recipe's back, save and options, a draft's trash. It takes an SF
  Symbol or any glyph, like **`UniOptionsGlyph`**, two lines with the lower
  one shorter, which stands for a screen's options. It sits
  `UniFloatingButtonMetrics.inset` into the photo's corner and uses the
  standard `sm` radius. A mode toggle uses the dock-selection gray while
  active.
- **`UniToggleIconButton`** is an outlined symbol that fills in `tint` while
  on, with a bounce and a selection tick as it changes. Save uses it, in
  teal; later row actions such as share will too.
- **`UniTagChip`** is a capsule filter tag, filled when selected.
- **`UniSegmentedPicker`** switches between a few pages of one thing, like a
  recipe's ingredients and instructions: segments in a capsule track, the
  picked one on a raised bubble that slides, with an optional count after
  each title.
- **`UniUnderlinedPicker`** switches between peer sections without enclosing
  them in another shape. Its selected heading has a 4pt underline that moves
  and resizes to the next title. Tapping or scrubbing the headings changes the
  selection.
- **`UniTileButton`** wraps a card or tile so it shrinks on press, and
  **`UniTileLink`** does the same for one that opens another screen.

### Screen

**`UniScreen`** is the frame for every top-level page: a header, the canvas,
and, with `swipesBetweenTabs`, the sideways swipe between dock tabs.
`UniScreen("Folders", showsBack: true) { trailing } content: { ... }` builds
the standard title bar; pages with their own header, like a folder in edit
mode, pass it in.

Give it an `empty` state (a `UniEmptyState`: title, message, symbol, and up to
two actions) and it shows that in place of the content. A region that sits
under other content, like Kitchen's recipes below its folders, uses
`.uniEmptyState(state, when:)` instead. Pages don't build their own empty
states.

### Paged lists

**`KitchenPageFooter`** sits under a list backed by a scoped Kitchen query
(Drafts, a folder, the folder recipe picker). While a page loads it shows a
spinner; when the next page fails it shows "Couldn’t load recipes." with a
`UniTextButton` Retry; when more pages remain it loads the next one as it
scrolls into view. It shows nothing when the list is complete. Settled empty
is the screen's own `UniEmptyState`, never the footer.

### Panels

**`UniPanel`** is the one sheet primitive. It comes from the bottom or drops
from the top, sizes itself to its content up to half the screen, scrolls past
that without a scroll bar, and closes with a grab bar swipe or a tap outside.
Content that fits doesn't scroll. There's no close button.

- **Bottom** panels hold actions on what's selected, and a recipe's details
  and folders. Picking folders for a recipe is a gallery of folder tiles
  that file and unfile it on each tap.
- **Top** panels hold heavier confirmations, like deleting a folder or a
  recipe.
- **`UniPanelActionList`** stacks a panel's actions as plain rows on the
  panel, split by a faint hairline, with destructive text for deleting. A
  recipe's options (Edit recipe, Delete recipe) are a bottom panel of these
  with no title.
- `.uniPanel(isPresented:edge:title:)` holds any content, like the folder
  picker; `.uniPanel(item:title:)` is the bottom version driven by a value.
- `.uniConfirm(isPresented:edge:title:message:choice:)` is a confirmation: a
  question, an optional supporting line, and two `UniWideButton`s side by
  side. A `.confirm` choice is filled and comes first; a `.destructive` choice
  is outlined red text and comes after Cancel. Cancel is always gray.

### Docks

- **`UniDock`** is the navigation dock: Kitchen, Feed and Profile, with solid
  icons and a bubble behind the selected tab. Profile shows the cook's photo
  in a white ring that turns `active` when selected.
- **`UniActionDock`** replaces it during selection mode, with labelled
  actions under their icons.
- **`UniPageDock`** is a text-only dock for a short sequence of editing pages.
  The selected page uses the dock bubble, and the page content may also move
  with a horizontal swipe.
- **`.hidesDock()`** sends whichever dock is showing off the bottom of the
  screen while a page shows, like a recipe or the editor. The dock stays
  away while any page still asks, and the recipe zoom asks the same way.

### Selection mode

Selection mode is how a page lets the cook pick items and act on them. Its
parts live in `SelectionMode.swift`:

- **`SelectionState`** holds whether the page is picking and what's picked:
  `enter()`, `exit()` (which clears), `toggleAll(of:)`, and `keepOnly(_:)` to
  drop picks for items that leave the page.
- **`SelectionHeader`** swaps the page's header for its selection bar.
- **`SelectionBar`** is that bar: close, a title (editable or not), the running
  count, and the page's actions on the right.
- **`SelectAllButton`** is the Select All / Deselect All pill.
- **`.selectionDock(isActive:actions:)`** swaps the navigation dock for an
  action dock while picking, and restores it when picking ends or the page
  goes away.

Picked items get a `selected` check and border. Folder edit mode is built on
these.

### Recipes

- **`RecipeCard`** is a recipe in the gallery: cover, title, and source site
  when there is one. It never shows a folder name as a subtitle.
- **`RecipeCardRow`** is the same recipe as a list row.
- **`RecipeMasonry`** lays cards out in the gallery columns above, and
  **`RecipeRowList`** stacks rows. Both open a recipe on tap (the gallery with
  the recipe zoom), take a `selection` binding for selection mode, and can let
  recipes be dragged onto folders.
- Cards take an `accessory` for anything layered on the cover, such as the
  selection check or the Drafts trash button. There are no card variants.
- **`RecipeMethodSection`** is a recipe's ingredients and instructions,
  switched with a `UniUnderlinedPicker` or a sideways swipe. Ingredients are
  plain rows with the larger name in the left three quarters and muted amount
  text on the right. An instruction keeps its "Step 2" label and annotations
  inside one warm text block. Tapping an ingredient chip opens a
  `UniPopover` over the step with its amount. A timer chip opens the
  duration wheels at its length (a range's longest) with Start timer, which
  opens cook mode at that step with the timer running.
  Until the recipe loads, each page shows a skeleton of its own shape.
- **`RecipeActionRow`** sits just under the cover, above the title: Save on
  the left, Cook on the right. A skeleton pill holds Cook's place while the
  steps load; it reads Resume when the recipe has a cook mode in progress,
  known before the page draws. Save no longer floats over the cover.
- A recipe page opens on its cover and title, with the source's name under
  the title ("Your recipe" when there's none). The caret beside the source
  opens a bottom panel with the link, folders, status and dates.
- The cook picks gallery or list once, in Profile (`RecipeViewMode`).

### Cook mode

**`CookModeView`** covers the screen while the cook follows a recipe. Its
header has Leave (a chevron that keeps the session), the recipe's name, and
an ✕ that ends it, which stops the session after asking if timers are running. "Step 2 of
8" sits as a small label above a thin terracotta progress bar, and the
screen stays awake. Dragging along the bar scrubs through the steps: a
terracotta bubble over the finger names the step, each new step ticks, and
the carousel follows. VoiceOver adjusts it a step at a time. A step taller than the screen scrolls freely; snapping
only happens on crossing into another step. Starting a timer scrolls its
card into view. The steps
form a vertical carousel that snaps one step at a time: the step at the
focus line is lit and full size, the rest dim to 38% and shrink slightly
(no shrinking with Reduce Motion), and each change ticks. Timers started
from a step sit under it as **`CookTimerCard`**s, with a draining ring, the
time left, pause or resume, and stop; a finished one rings until it's
dismissed. A session runs at most 6 timers; at the limit the timer
popover reads "Woah, multitasking too much? Too many timers open." instead
of the wheels. Timers from other steps stay in sight as **`CookTimerTray`**
capsules under the bar, and tapping one goes back to its step. There is one
cook mode at a time (**`CookMode`**): leaving keeps its step and timers, Cook
reads Resume, a terracotta **`UniDockPlayButton`** joins the navigation
dock's glass on the left, behind a divider and outside the scrubbable
destinations, to go back to it. A white ring around its glyph drains with
the soonest timer, pause shows when that timer is paused, and a ringing
bell replaces it when a timer is up; and cooking another recipe asks before
stopping the first one's timers. Steps stop at fixed points: the first at the
top, every later one with the bottom of the one before showing; a swipe
moves one step and lands where a tap would. The last step's Finish opens **`CookFinishedView`**: the cover
as hero, a terracotta seal in a burst of confetti, and Back to recipes. **`UniDurationPicker`** gives the editor
and cook mode the same hour, minute and second wheels; only the editor
shows Range.

### Popover

**`UniPopover`** is a small card floating over content: a rounded rectangle
in `UniColor.popover` with the `pop` shadow and a hairline edge, which is
what lifts it off a dark page. `.uniPopover(item:anchor:content:)` places it
just under the anchor, or above when there isn't room under, and always fully
inside the safe area. Host it on a view that doesn't scroll, like the recipe
page or cook mode, so a scroll view can't clip it; a chip popover closes when
its steps scroll.

### Chip text

**`UniChipText`** is read-only text with chips. Each chip replaces its words
with one attachment character drawn as a pill holding those words in a
slightly smaller semibold face: an ingredient chip is a warm neutral pill; a
timer chip is a terracotta wash with a timer icon in front. A chip is never
wider than the line and truncates its words when it would be. Tapping a chip
calls `chipTapped`; VoiceOver reads the plain sentence and offers each chip
as an action. Copying writes the chips' words as plain text.
**`UniChipTextView`** is the same text view, editable, which the step editor
uses. The caret can't enter a chip, and deleting a chip deletes its words.
`UniChipContent` converts between plain text with spans and chip text.

### Folders

**`FolderTile`** is a folder cover with its name and recipe count, `portrait`
in Kitchen and `landscape` in all folders and folder pickers. It accepts
dropped recipes.

**`ScopedFolderTile`** is a `FolderTile` that loads its own cover recipes and
count through a scoped Kitchen query, for folder pickers and the folder
membership panel. It does not need the whole library loaded.
Until the summary arrives or the page settles it shows no count, so a
loading or failed query never reads as an empty folder. The catalog shows
the no-count state with `FolderTile(showsUnknownCount: false)`, because the
scoped tile needs a live store.

## Copy

- Questions are short and direct: "Delete this folder?", "Remove from this
  folder?".
- The supporting line says what stays or what can't be undone, and nothing
  else: "Recipes will not be deleted."
- Buttons say the action: "Remove", "Delete", "Move to". "Cancel" is the only
  way out of a confirmation.
- Second person, sentence case, no emoji.

## Changing the system

1. Add or change the token or component in `Shared/`.
2. Update this file in the same pull request.
3. Add it to the component catalog.
4. Feature code uses it; it doesn't restyle it.