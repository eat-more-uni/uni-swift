# Phase 2 — Schema, RLS, and storage

**Goal:** five tables with row-level security proven by a two-user test, plus a private storage bucket.

**Prerequisites:** carry-forward from phase 1 — project ref, working client.

---

## What you build

`supabase/migrations/0001_init.sql`, exactly as below. Then the storage bucket and its policy.

### Why child tables

Ingredients and instructions are **child tables**, one row per item, ordered by explicit `position`. Each carries a nullable `image_path` from day one: per-ingredient and per-step photos are planned, and retrofitting them onto a JSON blob later would be a painful migration.

```sql
create type recipe_status as enum ('draft', 'published');

create table recipes (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  title       text not null default '',
  source_url  text,
  source_name text,
  notes       text,
  cover_path  text,                                   -- "<user_id>/<recipe_id>/cover.jpg"
  status      recipe_status not null default 'draft',
  version     integer not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create index recipes_user_updated_idx on recipes (user_id, updated_at desc);

create table recipe_ingredients (
  id         uuid primary key default gen_random_uuid(),
  recipe_id  uuid not null references recipes(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  position   integer not null,
  text       text not null,
  image_path text,                                    -- reserved; unused this release
  unique (recipe_id, position) deferrable initially deferred
);

create table recipe_instructions (
  id         uuid primary key default gen_random_uuid(),
  recipe_id  uuid not null references recipes(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  position   integer not null,
  text       text not null,
  image_path text,                                    -- reserved; unused this release
  unique (recipe_id, position) deferrable initially deferred
);

create index recipe_ingredients_recipe_idx  on recipe_ingredients  (recipe_id, position);
create index recipe_instructions_recipe_idx on recipe_instructions (recipe_id, position);

create table folders (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references auth.users(id) on delete cascade,
  name       text not null check (length(btrim(name)) between 1 and 60),
  created_at timestamptz not null default now(),
  unique (user_id, name)
);

create table recipe_folders (
  recipe_id uuid not null references recipes(id) on delete cascade,
  folder_id uuid not null references folders(id) on delete cascade,
  user_id   uuid not null references auth.users(id) on delete cascade,
  primary key (recipe_id, folder_id)
);

create index recipe_folders_folder_idx on recipe_folders (folder_id);
```

Deliberate choices, don't "improve" them:

- `position` is `0..n-1`, contiguous, assigned by Python on every write. The `deferrable` unique constraint lets a full replace happen in one batch without tripping over itself mid-shuffle.
- Child rows duplicate `user_id` on purpose — it lets every RLS policy be the same one-liner instead of a subquery join back to `recipes`.
- `image_path` exists now, written as `NULL`. When per-item images ship, column and policy are already in place.
- **No** check constraints encoding publish rules, **no** version trigger. Both are Python's job (phase 6).

### RLS

The one thing that stays in SQL. Declarative policies, not logic, and the actual security boundary — an app-layer ownership check is one forgotten filter away from a data leak. Reference: https://supabase.com/docs/guides/database/postgres/row-level-security

```sql
alter table recipes             enable row level security;
alter table recipe_ingredients  enable row level security;
alter table recipe_instructions enable row level security;
alter table folders             enable row level security;
alter table recipe_folders      enable row level security;

create policy owner_all on recipes for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);
-- repeat verbatim, changing only the table name, for the other four
```

### Storage

Private bucket `recipe-covers`. Paths are always `<user_id>/<recipe_id>/cover.jpg` — never a user-supplied filename. The nested shape leaves room for `<user_id>/<recipe_id>/ingredients/<id>.jpg` later without a policy change. Reference: https://supabase.com/docs/guides/storage

```sql
insert into storage.buckets (id, name, public) values ('recipe-covers', 'recipe-covers', false);

create policy covers_owner on storage.objects for all
  using (bucket_id = 'recipe-covers' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'recipe-covers' and (storage.foldername(name))[1] = auth.uid()::text);
```

Also write `supabase/tests/` covering, for each of the five tables: user B cannot read, update, or delete user A's rows, and anonymous access fails. This is the only SQL test suite in the project.

---

## 🛑 STOP — link and apply

Tell me to run:

```bash
supabase login
supabase link --project-ref <PROJECT_REF>
supabase db push
```

Reference: https://supabase.com/docs/guides/local-development/database-migrations

Ask me back for: the output of `supabase db push`, and any error text in full.

---

## ✅ CHECKPOINT 2A — the tables exist

*What I do:* open the dashboard Table Editor and Storage.

*Pass:* five tables — `recipes`, `recipe_ingredients`, `recipe_instructions`, `folders`, `recipe_folders` — each showing an "RLS enabled" badge. A `recipe-covers` bucket marked **private**.

*Likely failure:* tables present but no RLS badge means the `alter table ... enable row level security` statements didn't run.

---

## ✅ CHECKPOINT 2B — two-user isolation

This is the most important checkpoint in the build. Give me SQL I can paste into the SQL Editor that creates two test users, gives each one recipe, then runs a select as each.

*Pass:* user A's query returns **exactly one** recipe — theirs.

*Failure, both directions:*
- Zero rows → the policy is too tight, or `user_id` wasn't set on insert.
- Two rows → RLS isn't actually enforcing. This is the dangerous one, and it looks like success if you only check "did I get data back."

Then have me run `supabase test db` and confirm it passes.

---

## Carry-forward block

```
MIGRATION_FILE=
TABLES_CONFIRMED=yes/no
RLS_TWO_USER_TEST=pass/fail
BUCKET=recipe-covers (private)
TEST_USER_A_ID=
TEST_USER_B_ID=
COMMIT=
```
