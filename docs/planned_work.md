# Planned work

Work we've decided on but haven't started. Each entry says what and why;
anything with a ticket links to it.

## Tickets

- **Undo for folder actions** ([#32](https://github.com/eat-more-uni/uni-swift/issues/32)).
  After remove, add to or move to, show a short message with Undo. These only
  change folder memberships, so undo replays the steps in reverse.
- **Test account and sample data** ([#33](https://github.com/eat-more-uni/uni-swift/issues/33)).
  Simulator checks run against a real account today, and one already deleted
  real recipes. Checks should only ever sign in to a resettable test account.

## Later

- **Recoverable deletes.** Recipe and folder deletes are permanent in the
  backend. A `deleted_at` column, filtered reads and a purge job would let
  undo cover deletes too, and would have recovered the recipes lost during
  testing.
- **Selection mode in Kitchen.** Selection mode is built for folders first.
  Kitchen could use it to file or remove several recipes at once.
- **Pantry tab.** Removed from the dock until the feature exists.
- **Design project sync.** The Claude design project's `_ds/` predates
  `docs/design-system.md`. Update it from this repo, or retire it.
