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

alter table recipes             enable row level security;
alter table recipe_ingredients  enable row level security;
alter table recipe_instructions enable row level security;
alter table folders             enable row level security;
alter table recipe_folders      enable row level security;

create policy owner_all on recipes for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy owner_all on recipe_ingredients for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy owner_all on recipe_instructions for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy owner_all on folders for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy owner_all on recipe_folders for all
  using (auth.uid() = user_id) with check (auth.uid() = user_id);

revoke all privileges
  on recipes, recipe_ingredients, recipe_instructions, folders, recipe_folders
  from anon, authenticated;

grant select, insert, update, delete
  on recipes, recipe_ingredients, recipe_instructions, folders, recipe_folders
  to authenticated;

insert into storage.buckets (id, name, public) values ('recipe-covers', 'recipe-covers', false);

create policy covers_owner on storage.objects for all
  using (bucket_id = 'recipe-covers' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'recipe-covers' and (storage.foldername(name))[1] = auth.uid()::text);
