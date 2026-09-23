# Stage 6 flows: profile

Source: `Uni - all flows.dc.html`, card 13.5 and flow 9 (cards 9.1 to 9.5),
and the dock drawn across every tab screen. Every card is drawn by
`UniScreen.dc.html` (screen `account`, and the bottom nav).

Token names are from `Uni/Uni/Features/Shared/UniTheme.swift`. "No token" marks
a value `UniTheme` does not have.

Flow 9's framing, from before the stats and settings were added: profile is
identity, sign out and delete. Account deletion and recipe deletion are the
two places copy may run to a full sentence.

## Screens

### Profile

Who you are, what you have, your settings, and the two ways to leave.

### Sign out confirmation

A dialog before signing out.

### Delete account confirmation

A dialog that states exactly what goes, before anything does.

### Deleting

The same dialog while the request runs.

### Account gone

A full-screen close after deletion.

### Profile in the dock

The dock's Profile destination, drawn as your avatar.

---

## Profile

### On the screen

Top to bottom, `UniSpace.s5` gutter:

1. **Title.** "Profile", `UniFont.display2`.
2. **Identity row**, 20pt below:
   - Avatar, 64pt circle (`UniRadius.pill`), 1pt `UniColor.hairlineStrong`
     border. In the design it is the striped photo stand-in.
   - A 26pt badge overlapping the avatar's bottom right: fill `UniColor.ink1`,
     1.5pt `UniColor.canvas` ring, a 13pt lucide `camera` in
     `UniColor.canvas`. Accessibility label "Change photo".
   - Display name, 19pt semibold in `UniColor.ink1` (no token; between
     `UniFont.title2` and `UniFont.title1`).
   - Under it, handle and email joined by a middle dot, 13pt medium in
     `UniColor.gray` (no token for the size; `UniFont.meta` is 12pt).
3. **Stats**, 22pt below. Four equal cells in one row, 1pt `UniColor.hairline`
   gaps between them, outer radius 14pt (no token), each cell filled
   `UniColor.surfaceWarm`. In each: the number at 19pt semibold in
   `UniColor.ink1`, and the label at 11pt medium in `UniColor.gray` (not
   uppercase, so not `UniFont.overline`).
4. **Settings header.** "Settings" in `UniFont.overline`, 30pt below the stats.
5. **Settings rows**, a `UniColor.hairline` rule under each. Each row: a 19pt
   icon in `UniColor.ink3`, the label at 16pt medium in `UniColor.ink1`, the
   current value at 13pt medium in `UniColor.gray` (truncated at 120pt), and a
   lucide `chevron-right` in `UniColor.hairlineStrong`.
   - lucide `sun-moon`, Appearance
   - lucide `ruler`, Units
   - lucide `at-sign`, Connected accounts
   - lucide `bell`, Notifications
6. **Sign out**, 24pt below. A full-width 52pt button, radius `UniRadius.md`,
   1pt `UniColor.hairlineStrong` border, fill `UniColor.canvas`, label at 15pt
   semibold in `UniColor.ink1`.
7. **Danger zone**, 36pt below, after a `UniColor.hairline` rule with 24pt
   above the button:
   - "Delete account", the same 52pt button outlined in the design's danger
     red (no token) with a red label. No fill. Flow 9: "the only outlined-red
     control in the app".
   - A caption under it, 13pt regular in `UniColor.gray`.
8. **Logo.** `assets/uni-logo.svg` from the design project, 92 by 55pt,
   centred, 32pt below, at 28% opacity. Inverted in dark mode.

The dock shows at the bottom.

### What the cook can do

- **Tap the avatar badge.** Changes the photo. The picker is not drawn.
- **Tap a settings row.** Opens that setting. None of the four destinations is
  drawn.
- **Sign out.** Opens the sign out confirmation.
- **Delete account.** Opens the delete account confirmation.

### States

- **Filled in (13.5, 9.1).** Sample data throughout.
- **New account, no photo, no name, no handle.** Not drawn.
- **Loading or failing to load the profile row.** Not drawn.
- **Saving a name or photo.** Not drawn.

### Copy

| Where | String |
|---|---|
| Title | Profile |
| Name sample | Rosa Medina |
| Handle and email sample | @rosacooks · rosa@icloud.com |
| Change photo (accessibility) | Change photo |
| Stat labels | Recipes, Imported, Folders, Cooked |
| Stat samples | 47, 12, 4, 23 |
| Section | Settings |
| Rows and sample values | Appearance · System; Units · US cups; Connected accounts · TikTok, Instagram; Notifications · Off |
| Buttons | Sign out, Delete account |
| Delete caption | Deletes every recipe, folder and photo permanently. No export, no recovery. |

---

## Sign out confirmation

### On the screen

A centred dialog, 24pt from each side, 24pt padding, radius 18pt (no token),
fill `UniColor.canvas`, a heavy shadow, over a 40% dark scrim. It scales in
from 86% over 240ms.

1. **Title**, 19pt semibold, `UniColor.ink1`.
2. **Body**, 15pt regular, `UniColor.ink3`.
3. **Buttons**, stacked, 50pt, radius `UniRadius.md`: "Sign out" filled
   `UniColor.ink1` with a white label; "Cancel" filled `UniColor.surfaceWarm2`
   with a `UniColor.ink1` label.

### What the cook can do

- **Sign out.** Signs out and returns to sign-in.
- **Cancel, or the scrim.** Closes the dialog.

### Copy

| Where | String |
|---|---|
| Title | Sign out? |
| Body | Your library stays where it is. |
| Buttons | Sign out, Cancel |

---

## Delete account confirmation

### On the screen

The same dialog. The primary button is filled with the design's danger red.

### What the cook can do

- **Delete everything.** Sends the deletion and moves to Deleting.
- **Cancel, or the scrim.** Closes the dialog. Nothing is deleted.

### Copy

| Where | String |
|---|---|
| Title | Delete your account? |
| Body | 47 recipes, 4 folders and every photo are permanently deleted. No export, no recovery. (*n* recipes, *n* folders…) |
| Buttons | Delete everything, Cancel |

---

## Deleting

### On the screen

The same dialog. The red button holds a 15pt white spinner beside its label.
The Cancel button is still there.

### What the cook can do

- **Wait.** On success, the account gone screen.
- **Cancel.** Drawn, but see open questions.

### Copy

| Where | String |
|---|---|
| Title | Deleting your account |
| Body | This takes a few seconds. |
| Buttons | Deleting…, Cancel |

---

## Account gone

### On the screen

Full screen, fill `UniColor.surfaceWarm`, 32pt padding, centred:

1. **Title**, `UniFont.title1`.
2. **Body**, 15pt regular in `UniColor.ink3`, at most 250pt wide.
3. **Button**, 48pt pill, 1pt `UniColor.hairlineStrong` border, fill
   `UniColor.canvas`, 15pt semibold in `UniColor.ink1`.

No dock, no illustration. Flow 9: "no apology, no win-back".

### What the cook can do

- **Back to start.** Returns to sign-in.

### Copy

| Where | String |
|---|---|
| Title | Your account is gone |
| Body | Every recipe, folder and photo has been deleted. |
| Button | Back to start |

---

## Profile in the dock

### On the screen

The design's dock is one frosted pill, 62pt tall, inset 12pt from each side,
radius `UniRadius.pill`, fill `UniColor.floatGlass`, 1pt `UniColor.hairline`
border, holding five equal columns: Feed, Kitchen, a 44pt `UniGradient.cta`
New circle, Pantry, Profile. Each destination is a 21pt icon over a 10pt
medium label (no token).

The Profile column is a 24pt circle of the avatar, then "Profile". Selected,
the avatar gets a 2pt `UniColor.terracottaInk` ring and the label turns
`UniColor.terracottaInk`. Unselected, no ring and a `UniColor.ink3` label.

### Copy

| Where | String |
|---|---|
| Label | Profile |

---

## Open questions

- **Cooked has nothing behind it.** The Cooked stat (23 in the sample) needs a
  log the schema does not have. Turn 1 of the same design says the end of a
  recipe is "deliberately untracked" because "there's no last-cooked field to
  write to and no honest way to fake one". The profile card contradicts that.
  The stage doc says ask before dropping the tile or adding `cooked_at`.
- **Notifications has nothing behind it.** The app sends none, and the stage
  doc does not mention the row. Drop it, or route it to Coming soon.
- **Connected accounts reads as connected.** Its sample value, "TikTok,
  Instagram", says both are linked. The stage doc routes the row to Coming
  soon, and social import is blocked on platform access. A value that claims a
  connection that cannot exist should not ship.
- **Appearance and Units options.** Neither setting screen is drawn. "System"
  and "US cups" are the only values shown. Nothing in the app reads a units
  setting yet, so changing it would do nothing visible.
- **The handle.** Shown as "@rosacooks". The schema has no handle, the stage
  doc adds a `handle` column, and nothing says how it is chosen, whether it
  must be unique, or what a new account shows. The handoff doc names a public
  handle as a feed dependency, which makes uniqueness a question now, not
  later.
- **No default avatar in the design project.** The stage doc says to pull the
  default avatar from the design project. The project holds
  `assets/uni-logo.svg`, `uploads/uni-logo.png` and `uploads/uni-logo.svg`, and
  no avatar. Every avatar in the design is the striped photo stand-in.
- **Where deletion ends.** The design ends on "Your account is gone" with a
  Back to start button. `archive/16-phase-14-deletion-polish.md` and
  checkpoint 6.4 both say the app returns to sign-in. One extra screen, or
  none.
- **Cancel while deleting.** The Deleting dialog keeps a Cancel button. The
  endpoint removes storage first and then the auth user, so cancelling
  partway can leave an account with its photos gone and its rows intact.
  Cancel should not be offered once the request is sent.
- **Deletion failure.** Not drawn. Recipe deletion has "Couldn't delete it" and
  "Nothing changed". Account deletion can fail after storage is cleared, so
  "nothing changed" would not be true there.
- **Sign out differs.** Design: a neutral button, then a confirmation dialog.
  Shipped: a red destructive "Sign out" row with no confirmation.
- **Delete account copy has live counts.** "47 recipes, 4 folders" comes from
  the loaded store. The design does not say what the body reads if the counts
  are not loaded.
- **Imported.** The stage doc counts imported as `sourceURL != nil`. A recipe
  typed by hand with a source link pasted in would count as imported.
- **The dock disagrees with the shipped one.** Design: five columns with labels
  and New in the middle. Shipped (`UniDock.swift`): four icon-only
  destinations in a bar and a separate create circle beside it, Kitchen
  first, Profile as `person.crop.circle`. The avatar replaces the icon either
  way. Only the avatar is this stage's to change.
- **Avatar is public, email is not.** The stage makes the avatars bucket
  public-read so the feed can show it later. The email on this screen is from
  auth and must stay private. The design puts both on one line.
- **Token gaps.** `UniTheme` has no danger red. No token for the 19pt name and
  stat numbers, the 13pt handle and values, the 15pt button labels, the 10pt
  dock labels, the 14pt stats radius or the 18pt dialog radius.
