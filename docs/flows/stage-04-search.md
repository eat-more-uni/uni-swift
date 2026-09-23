# Stage 4 flows: search

Source: `Uni - all flows.dc.html`, cards 11.3, 11.4, 11.5 and 12.3, and the
Kitchen search field in 11.1. Every card is drawn by `UniScreen.dc.html`
(screen `search`, and `lib` for the entry point).

Token names are from `Uni/Uni/Features/Shared/UniTheme.swift`. "No token" marks
a value `UniTheme` does not have.

## Screens

### Kitchen search field

The entry point. A field-shaped button on Kitchen, under the header.

### Search

One field, two scopes. Recipes matches titles, ingredients and tags and says
why each result matched. Folders matches folder names and the recipes inside
them.

---

## Kitchen search field

### On the screen

A 44pt pill (`UniRadius.pill`), full width inside the `UniSpace.s5` gutter,
14pt under the Kitchen header. Fill `UniColor.surfaceWarm`, 1pt
`UniColor.hairlineStrong` border. A 17pt lucide `search` icon and the
placeholder, both `UniColor.gray`, the placeholder at 15pt regular (no token;
nearest `UniFont.body`).

### What the cook can do

- **Tap it.** Opens Search. In the prototype it opens with results already
  showing; the idle card (11.3) is the state a fresh tap should land on.

### Copy

| Where | String |
|---|---|
| Placeholder | Titles, ingredients, tags |

---

## Search

### On the screen

Full screen, over Kitchen. The dock is hidden.

1. **Field row**, 16pt side padding:
   - The field: 44pt pill, fill `UniColor.surfaceWarm`, 1pt border in
     `UniColor.terracotta` while focused. A 17pt lucide `search` icon in
     `UniColor.ink3`. Text at 15pt regular in `UniColor.ink1`. Same
     placeholder as Kitchen.
   - "Cancel" to its right, 15pt medium, `UniColor.ink3`.
2. **Scope switch**, 14pt below, left-aligned. A pill with a 1pt
   `UniColor.hairlineStrong` border holding "Recipes" and "Folders", each 32pt
   tall at 13pt medium. Selected: fill `UniColor.ink1`, label
   `UniColor.canvas`. Unselected: no fill, label `UniColor.ink3`. This is ink,
   not the terracotta used by the gallery and list switch.
3. **Content**, 16pt below, `UniSpace.s5` gutter. One of the states below.

**Recipe results.** A count line in `UniFont.meta` ("5 recipes"), then one row
per recipe with a `UniColor.hairline` rule under each:

- 52pt thumbnail, radius `UniRadius.md`. With no cover,
  `UniColor.surfaceWarm2` and a faint lucide `utensils` in `UniColor.gray`.
- Title at 16pt medium in `UniColor.ink1`, one line, truncated.
- Match reason under it at 12pt medium in `UniColor.terracottaInk`. This is
  `UniFont.meta` in terracotta ink instead of grey.

Rows rise in, 26pt apart in delay.

**Folder results.** A count line ("3 folders"), then one row per folder:

- 48pt tile, radius `UniRadius.md`, fill `UniColor.surfaceWarm2`, a 19pt
  lucide `folder` in `UniColor.ink3`.
- Name at 16pt medium in `UniColor.ink1`.
- Under it, in `UniFont.meta` (grey, not terracotta): the folder's recipe
  count, a middle dot, and the match reason.
- A lucide `chevron-right` in `UniColor.hairlineStrong`.

### What the cook can do

- **Type.** Results update as you type. There is no search button.
- **Switch scope.** Swaps Recipes and Folders results for the same text. The
  field keeps its text.
- **Tap a recipe row.** Opens the recipe.
- **Tap a folder row.** Opens the folder.
- **Tap a tag chip** (idle state). Searches that tag.
- **Cancel.** Returns to Kitchen.
- A tag chip on a recipe (stage 3) also lands here, with that tag searched.

### States

- **Idle (11.3).** Empty field. "Your tags" in `UniFont.overline`, then the
  cook's tags as chips: 34pt pills (`UniRadius.pill`), 1pt
  `UniColor.hairlineStrong` border, fill `UniColor.canvas`, 13pt medium in
  `UniColor.ink2`, wrapping with 8pt gaps.
- **Recipe results (11.4).** Searching "gochujang": five rows.
- **Folder results (12.3).** Same text, Folders scope: three rows.
- **No matches (11.5).** Searching "sumac". A 26pt lucide `search-x` in
  `UniColor.gray`, "No matches for sumac" in `UniFont.title2`, and a 40pt pill
  button with a `UniColor.hairlineStrong` border.
- **Loading, error.** Not drawn. Matching is in memory, so neither should
  happen after Kitchen has loaded.

### Copy

| Where | String |
|---|---|
| Placeholder | Titles, ingredients, tags |
| Cancel | Cancel |
| Scopes | Recipes, Folders |
| Idle label | Your tags |
| Recipe count | 5 recipes (*n* recipes) |
| Folder count | 3 folders (*n* folders) |
| Reason, title | Title match |
| Reason, ingredient | Ingredient · gochujang (Ingredient · *matched text*) |
| Reason, tag | Tag · Spicy (Tag · *tag name*) |
| Folder row meta | 4 recipes · Name match |
| Folder row meta | 10 recipes · Contains 2 matches |
| No matches | No matches for sumac (No matches for *query*) |
| No matches button | Search the feed |

## Open questions

- **"Search the feed" leads nowhere real.** The no-matches state offers a
  button into the feed. `05-stage-04-search.md` says feed search is not in
  this stage and the feed is Coming soon. Either drop the button or let it
  open the Coming soon screen.
- **The placeholder does not say "your kitchen".** The stage doc says the
  field "searches your kitchen, and the placeholder says so". The design's
  placeholder is "Titles, ingredients, tags" and the flow note says the field
  is identical in Feed and Kitchen so the gesture transfers. Keep the design's
  string or change it.
- **Folder scope answers checkpoint 4.3 step 2.** A folder whose name does not
  match but whose recipes do is listed, with "Contains 2 matches". A name
  match reads "Name match". What a folder that matches on both shows is not
  drawn.
- **One reason per recipe.** A recipe that matches on title and ingredient
  shows one row (checkpoint 4.2's likely failure is showing it twice), but the
  design does not say which reason wins. Title, then tag, then ingredient is
  one order.
- **Which ingredient text.** "Ingredient · gochujang" shows the query, not the
  whole ingredient line ("2 tbsp gochujang"). Confirm the reason shows the
  query or the matched word, not the full line.
- **Tag case.** "Tag · Spicy" shows the stored spelling. Tags are stored as
  typed and compared case-insensitively, so two recipes can hold "Spicy" and
  "spicy". Which one the idle list shows is not decided.
- **Idle tag chips are pills.** Stage 3's rule is that tags are square at
  `UniRadius.xs` and pills belong to folders. The idle chips here are pills.
- **Sort order.** Neither scope says how results are ordered.
- **Empty field after typing.** Clearing the field presumably returns to
  idle. Not drawn.
- **Kitchen with no tags.** The idle state with no tags yet is not drawn.
- **Token gaps.** No token for the 15pt field text or the 13pt chip and scope
  labels. The terracotta match reason is `UniFont.meta` with its colour
  overridden.
