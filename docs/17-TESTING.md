# Testing — appendix

Reference, not a phase. The individual phase docs say when each suite gets written.

Proportional, not exhaustive. The bulk sits in Python, where the logic lives.

## SQL — `supabase test db` (phase 2)

The only SQL test suite in the project, and the only SQL you write beyond migrations. For each of the five tables: user B cannot read, update, or delete user A's rows, and anonymous access fails.

Keep it short. RLS policies are all the same one-liner, so the tests are all the same shape.

## Python — `pytest` (phases 6 and 12)

The main suite.

**Validation and concurrency (phase 6):**
- `missing_for_publish` against complete, empty-title, no-ingredient, no-instruction, and whitespace-only inputs.
- Stale `expected_version` returns 409 and leaves child rows untouched.
- Two concurrent updates at the same version: exactly one wins.
- Child replacement yields contiguous `position` after reorder, insert-in-middle, and delete-all.

**Import safety (phase 13):**
- Safe fetch fails closed on loopback, private IPv4 and IPv6, metadata endpoints, redirect-to-private, redirect loops, oversized compressed and uncompressed bodies, and timeout.
- Extraction runs against committed HTML fixtures with no network and produces identical output every run.

Mock network, DNS, and clock. Fixtures must contain no personal data and no nondeterministic content.

## Swift — XCTest (phases 7 and 8)

Error decoding and the conflict path in `RecipeStore`. That's it. Skip view tests — the checkpoints are the UI tests, and they're run by a human who can tell whether something looks wrong.

## What isn't tested

No snapshot tests, no UI automation, no load testing, no contract tests between the Swift client and FastAPI. If the API surface grows past roughly five endpoints, revisit generating the Swift client from `openapi.json` instead.
