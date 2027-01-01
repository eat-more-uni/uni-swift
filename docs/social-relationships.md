# Social relationships and visibility (F1)

## Client contract

Use authenticated RPCs with the signed-in cook's session. The server derives the caller from `auth.uid()`. IDs in these responses are public **profile** IDs, not auth user IDs. No social rollout switch changes in this migration.

| RPC | Contract |
| --- | --- |
| `lookup_social_handle(handle_query)` | POST a complete handle. Trims whitespace and normalizes ASCII case; no prefixes, wildcards or contacts. Returns `null` for no match, ineligible cooks and either direction of block. Otherwise returns `id`, `handle`, `display_name`, `avatar_path`, `state`, and `request_id`. |
| `change_social_relationship(target_profile_id, action, expected_request_id?)` | Returns `{state, request_id}`. States are `none`, `outgoing`, `incoming`, `friends`, and (on `block`) `blocked`. See transitions below. |
| `list_social_connections(kind, page_offset = 0)` | `kind` is `incoming`, `outgoing`, `friends`, or `blocked`. Returns `items` (up to 24), viewer's total `incoming_count`, and `next_offset` (or `null`). Order is by peer profile ID; reload from the first page when relationships or eligibility change. Normal items use the lookup shape. Blocked items are intentionally just `{id}`: callers see only their own blocks, not the other cook's current profile or whether the other cook blocked back. |

- `request`: a new pair starts `outgoing`. Same-direction retry returns the existing token. A crossed request returns `incoming` with the original token; the receiver still has to tap Accept. An existing friendship is unchanged.
- `cancel` is sender-only; `accept` and `decline` are receiver-only; `remove` is for either accepted friend. Supply the token for all four. Accepting the same token again as its recipient is idempotent while that friendship still exists. A stale or invalid transition returns `22023`; refresh instead of retrying against a new token. Unavailable cooks and blocked pairs return the same `P0002` on relationship requests and transitions.
- `block` clears the edge and sets the caller's own block. One direction is enough to deny reads and requests to both cooks. `unblock` clears only the caller's block, never restores a request or friendship and does not disclose a reverse block. Both actions are safe to repeat for the same known target.
- Rate limits are per eligible cook: 30 exact lookup attempts (including misses) per rolling minute, 10 new requests per rolling hour and 10 outstanding outgoing requests. `PT429` means stop and let the cook try later. Repeated or crossed requests don't spend another request; cancelling doesn't refund the rolling quota.
- I1 must not auto-accept an unverified invitation. When an unverified recipient explicitly redeems it, use `request` from the recipient to the inviter if no edge exists; the inviter must explicitly `accept` the current token. A crossed request stays pending and keeps its original direction: do not treat that result as confirmation. Invite redemption, verification and expiry are not part of F1.

## Shared server policy

Use `uni_social_private.can_read_social(author_profile_id, audience)` for authenticated reads, or the internal `can_read_social_as(viewer_profile_id, author_profile_id, audience)` only within trusted functions that derive the viewer from a validated actor. Do not expose a viewer argument to app callers. Both profiles must be eligible. A held or removed author is denied to every other viewer, and the moderation read policies, the meal recipe label view and the feed page also deny a held or removed author's own meals and recipes to that author, so an embedded cook is never null. Eligible authors can read their own content; strangers can read Public, accepted friends can also read Friends, and Private is owner-only. Blocks deny both directions before any Public/Friends grant. Unknown audiences fail closed. Keep moderation and publication checks alongside this predicate when those lanes add them; do not build another graph.

The direct profile table remains an attribution surface for own, friends' and visibly published content; it is not a member directory. Use the exact-handle RPC to discover a cook without visible posts. Meal and avatar Storage reads use the same visibility decision; the S1 restriction against signing social URLs remains. A blocked recipe's bookmark is not readable while its source is hidden. F1 does not purge previously downloaded bytes or change R1's future unavailable marker. On relationship changes, invalidate affected profile, feed, detail, thumbnail and Saved cache entries instead of reusing stale data.

Existing meals remain Public by default. The legacy composer still publishes only Public meals and a meal still requires a readable linked recipe; M1 owns the audience write path and independent meal/recipe-link display. Recipe visibility changes belong to R1. F1 does not change the iOS UI, deploy or enable access.

## Local proof

From an isolated worktree/host or disposable Supabase project with its own `project_id` and free ports, run `scripts/integration`. `supabase/tests/social_relationships.test.sql` seeds three synthetic cooks and checks exact lookup, crossing, pending counts, explicit/replayed acceptance, direct Friends and media reads, unfriend, bilateral blocks, blocked publishing, unblock and request limits. On real local Supabase, also exercise the RPCs and authenticated Storage HTTP under those roles; a PostgreSQL Storage stub is not proof of the HTTP operation gate. Do not point any of these checks at a hosted database.

There is no Friends screen to tap in this branch. Run `scripts/verify-ios` from the worktree for the unchanged iOS regression suite; after a real local integration setup, `scripts/run-simulator` can exercise the existing Feed for an eligible test cook. P2 and G2 own the Friends UI and fixture/end-to-end tap path.
