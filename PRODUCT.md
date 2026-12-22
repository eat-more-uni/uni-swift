# Uni product

Uni is a native iOS app for saving, cooking and sharing recipes. A cook keeps a private Kitchen, imports recipes from the web, follows steps in Cook mode, and shares what they made with friends and other signed-in cooks.

## Design authority

`docs/design-system.md` is the visual and interaction authority. Feature work reads it first and adds missing tokens or components there before building. This file holds product truth only; it never restates tokens.

## Principles

- Photos carry the page. Chrome stays flat and quiet.
- One primary action per decision. Extra actions live behind a menu, not beside it.
- Private by default. Nothing becomes visible to others without a plain preview of who sees what.
- Reuse before inventing: existing screens, shared components and copy rules first.
- Mobile first: thumb reach, one-handed use, interruptions, Dynamic Type and Reduce Motion are part of done.
- No global redesign inside a feature card.

## Anti-references

- Feeds built on engagement: ratings, streaks, likes, comments, follower graphs, push nudges.
- Stacked cards, many badges, loud gradients, decorative motion, emoji copy.
- Web-style patterns: hover affordances, modal piles, dense toolbars.

## Reference

- Pinterest-style masonry gallery for photo-led browsing; Uni keeps its own warm canvas, terracotta and teal roles.
- Decisions and open questions: the Uni Social PRD and UX notes in the owner's vault. Anlon owns taste; record his feedback in `docs/design-system.md` or here.
