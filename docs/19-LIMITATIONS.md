# Known limitations (appendix)

Reference, not a phase. These are accepted trade-offs. Document them; don't pre-solve them.

## Recipe writes aren't transactional across tables

PostgREST has no cross-request transaction, and business logic is deliberately out of SQL, so a recipe save is: claim the version, then replace child rows.

If the process dies between those two steps, a recipe ends up with an advanced version and stale children. It's visible, and the next save fixes it.

**Upgrade path if this stops being acceptable:** a direct asyncpg connection with a real transaction and `set local request.jwt.claims` so RLS still applies. About 15 lines of setup, and the write functions port over nearly unchanged.

## A conflict can't say why

Zero rows back from the versioned update means one of: the version moved on, the row was deleted, or it isn't yours. The API returns `conflict` for all three.

Distinguishing them would need a second query and wouldn't change what the user does — reload either way.

## No generated types

No generated database types, no generated OpenAPI client. On eight tables and six endpoints these cost more setup and CI time than the typos they catch.

**Revisit when:** the FastAPI surface passes roughly five endpoints, or a second client (web, watch) appears.

## `image_path` is written but never read

Child rows carry `image_path`, always `NULL` this release. The column, the storage path convention, and the RLS policy are in place so per-ingredient and per-step photos are an additive change rather than a migration.

## Connectivity required

No offline mode, no caching. Reads and writes both need a network. Offline reading of published recipes is a later project, and it would change the storage and sync model substantially.

## Publish isn't visibility

`draft` and `published` are completeness states. Nothing in this app is publicly readable. If public sharing is ever added, it needs a separate visibility field and a separate set of RLS policies — do not overload `status`.
