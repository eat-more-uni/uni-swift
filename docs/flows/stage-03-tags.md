# Stage 3 flows: tags

Source: `Uni - all flows.dc.html`, flow 11 cards 11.6 and 11.7, and the
recipe cards in flow 5 for the rest of the detail header. Every card is drawn
by `UniScreen.dc.html` (screens `detail` and `editor`).

Token names are from `Uni/Uni/Features/Shared/UniTheme.swift`. "No token" marks
a value `UniTheme` does not have.

The one rule the design states about tags: they are square chips at
`UniRadius.xs` in ink, and folders are teal pills. "A tag is a description and
a folder is a place."

## Screens

### Recipe, tags under the title

The recipe you are reading. This stage adds a row of tag chips between the
folder pills and the notes.

### Editor, tag field

The recipe form. This stage adds a Tags section between notes and ingredients.

---

## Recipe, tags under the title

### On the screen

Top to bottom. Items marked "unchanged" exist today and this stage does not
touch them, but they set where the tags sit.

1. **Header**, unchanged.
   - With a cover: a 300pt photo under `UniGradient.scrim`. At the bottom, 20pt
     in, a status chip (24pt pill, white at 92%, 11pt medium in
     `UniColor.ink1`) and the title at 30pt semibold in white (no token;
     nearest `UniFont.display1`).
   - Without a cover: a `UniColor.surfaceWarm` panel with a `UniColor.hairline`
     rule under it, the chip on `UniColor.surfaceWarm2` in `UniColor.ink3`,
     and the title in `UniColor.ink1`.
2. **Floating buttons** over the header, unchanged: back on the left; bookmark,
   edit and ••• on the right. Each a 44pt circle of `UniColor.floatGlass`.
3. **Source and folders row**, 24pt below the header, `UniSpace.s5` gutter,
   wrapping, 8pt gaps. Unchanged.
   - Source: lucide `link` and the domain, 13pt medium,
     `UniColor.terracottaInk`, a 1pt `UniColor.terracottaWash` underline.
   - Folder pills: 26pt, `UniRadius.pill`, fill `UniColor.tealWash`, text
     `UniColor.tealInk` at 12pt medium.
4. **Tag row**, new. 12pt below the folder row, wrapping, 7pt gaps. Each chip:
   - 26pt tall, radius `UniRadius.xs`.
   - 1pt `UniColor.hairlineStrong` border, fill `UniColor.canvas`.
   - A lucide `tag` icon at 11pt in `UniColor.gray`, then the name at 12pt
     medium in `UniColor.ink2`.
5. **Notes**, unchanged. 15pt regular in `UniColor.ink3` with a 2pt
   `UniColor.hairlineStrong` rule on the left.
6. **Ingredients, method and the closing line**, unchanged.

### What the cook can do

- **Tap a tag.** Opens Search with results for that tag. Search is stage 4;
  until then the chip has nowhere to go.
- Nothing else about the tag row is interactive. Tags are edited in the
  editor.

### States

- **Several tags (11.6).** Four chips: Buttery, Autumn, Make ahead, Vegetarian.
- **Draft (5.5).** One chip, "Make ahead". The draft has no folders and no
  source, so the tag row sits alone under the header.
- **No tags.** Not drawn. The row presumably collapses.

### Copy

| Where | String |
|---|---|
| Tag samples | Buttery, Autumn, Make ahead, Vegetarian |
| Status chip | Done, or Draft |

Tag names are the cook's own text, shown as typed.

### Open questions

- **"Done" or "Published".** The design's status chip reads "Done". The shipped
  chip reads "Published", in green, with an orange "Draft". Turn 1 says "Done"
  is the one-word fallback if "Share" causes confusion. Not a tag question, but
  it sits in the same header.
- **Tap a tag before search exists.** In stage 3 the chip has no destination.
  Make it inert, or hold the tap until stage 4.
- **No-tag layout.** Whether the row collapses or leaves a gap is not drawn.
- **Shipped detail has no folder pills in this position.** It shows a
  "Folders" heading and folder labels with a folder icon, not teal pills. The
  tags rule ("visibly different shapes", checkpoint 3.3 step 5) only reads
  once the pills are teal.

---

## Editor, tag field

### On the screen

The editor form, top to bottom. Items marked "unchanged" set where the tag
field sits.

1. **Top bar**, unchanged: Close, the recipe name, Save.
2. **Cover**, unchanged.
3. **Title, source link and notes fields**, unchanged.
4. **Tags section**, new, 24pt below the notes field:
   - Header row: "Tags" in `UniFont.overline` on the left, "Anything you'd
     search for" in `UniFont.meta` on the right.
   - Chips, wrapping, 8pt gaps. Each is 34pt tall, radius `UniRadius.xs`,
     1pt `UniColor.hairlineStrong` border, fill `UniColor.surfaceWarm`, the
     name at 14pt medium in `UniColor.ink1` (`UniFont.label` with
     `UniColor.ink1`), and a 22pt remove button holding a 12pt lucide `x` in
     `UniColor.gray`. Accessibility label "Remove tag".
   - After the chips, an "Add tag" chip: same height and radius, dashed 1pt
     `UniColor.hairlineStrong` border, no fill, a plus and the label in
     `UniColor.ink3`.
5. **Ingredients**, 28pt below the tags, unchanged.
6. **Method**, unchanged.
7. **Bottom bar**, unchanged: Save draft and Share.

### What the cook can do

- **Tap Add tag.** Starts a new tag. The design shows only the button, not the
  text entry it opens.
- **Tap x on a chip.** Removes that tag from the recipe. Saved with the recipe,
  like every other field.
- **Save draft or Share.** Writes the tags with the recipe.

### States

- **New recipe (3.1).** No chips, only "Add tag".
- **With tags (11.7).** Four chips and "Add tag".
- **Typing, suggestions, duplicate, too long.** Not drawn.
- **Blocked finish (3.5).** The tag section is not flagged. Tags are not
  required, which matches the stage doc.

### Copy

| Where | String |
|---|---|
| Section | Tags |
| Hint | Anything you'd search for |
| Add button | Add tag |
| Remove (accessibility) | Remove tag |

### Open questions

- **Suggestions are not drawn.** The stage doc asks the field to suggest from
  every tag the cook has used. The design shows no text entry and no
  suggestion list.
- **Entry is not drawn.** Whether "Add tag" turns into an inline field, a
  sheet or a keyboard row is not shown. Nor is what commits a tag: return,
  comma or a tap.
- **Duplicates and length.** The schema stores one row per name,
  compared case-insensitively, trimmed to 1 to 40 characters. The design has
  no state for a repeated tag, an over-long one or an empty one.
- **Case shown.** Names are stored as typed. If a cook types "spicy" on one
  recipe and "Spicy" on another, the design does not say which spelling a
  suggestion or the search screen shows.
- **Onboarding's tag step is out of scope.** Card 15.1 ("What do you cook?")
  collects tags for pre-import, which ships as Coming soon. Its chips are
  pills with a terracotta selected state, which breaks the square-tag rule.
  Nothing in this stage builds it.
- **Shipped editor has no section headings in this style.** It is a system
  form with a "Recipe" section header. The design's overline headers ("Tags",
  "Ingredients", "Method") are a separate restyle, not part of this stage.
