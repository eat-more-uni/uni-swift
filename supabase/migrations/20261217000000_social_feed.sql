-- Social publication is explicit. Kitchen recipe status is not visibility.
-- A server-created social profile records invite admission. Clients cannot
-- create profiles or publish recipes or meals directly.
create table public.social_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  handle text not null unique check (handle ~ '^[a-z0-9_]{3,30}$'),
  display_name text not null check (length(btrim(display_name)) between 1 and 60)
);

-- The paired foreign key proves publication belongs to the same cook as the
-- private source. Only explicitly submitted public fields are copied here.
alter table public.recipes add constraint recipes_id_owner_key unique (id, user_id);
alter table public.social_profiles add constraint social_profiles_id_owner_key unique (id, user_id);

create table public.social_recipes (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.social_profiles(id) on delete cascade,
  user_id uuid not null,
  source_recipe_id uuid not null unique,
  title text not null check (length(btrim(title)) between 1 and 200),
  ingredients text[] not null check (cardinality(ingredients) between 1 and 100 and array_position(ingredients, null) is null),
  instructions text[] not null check (cardinality(instructions) between 1 and 100 and array_position(instructions, null) is null),
  published_at timestamptz not null default now(),
  foreign key (profile_id, user_id) references public.social_profiles(id, user_id) on delete cascade,
  foreign key (source_recipe_id, user_id) references public.recipes(id, user_id) on delete cascade
);

create index social_recipes_profile_idx on public.social_recipes (profile_id);

create table public.social_meals (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.social_profiles(id) on delete cascade,
  recipe_id uuid references public.social_recipes(id) on delete set null,
  caption text check (length(caption) <= 500),
  -- The bucket stores only prepared JPEGs. The publisher uploads before
  -- inserting the visible meal row. Clients cannot choose a remote URL.
  photo_path text generated always as (id::text || '.jpg') stored,
  photo_ratio real not null check (photo_ratio between 0.5 and 2),
  posted_at timestamptz not null default now()
);

-- Withdrawal hides a linked meal without deleting a different cook's post.
-- A new meal still requires a recipe at publication.
create function public.social_meal_requires_recipe() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.recipe_id is null then
    raise not_null_violation using message = 'A meal requires a shared recipe';
  end if;
  return new;
end;
$$;
create trigger social_meal_requires_recipe before insert on public.social_meals
for each row execute function public.social_meal_requires_recipe();
revoke all on function public.social_meal_requires_recipe() from public, anon, authenticated;

create index social_meals_feed_idx on public.social_meals (posted_at desc, id desc);
create index social_meals_profile_idx on public.social_meals (profile_id, posted_at desc, id desc);
create index social_meals_recipe_idx on public.social_meals (recipe_id);

create table public.social_bookmarks (
  user_id uuid not null references public.social_profiles(user_id) on delete cascade,
  recipe_id uuid not null references public.social_recipes(id) on delete cascade,
  saved_at timestamptz not null default now(),
  primary key (user_id, recipe_id)
);

create index social_bookmarks_saved_idx on public.social_bookmarks (user_id, saved_at desc, recipe_id desc);
create index social_bookmarks_recipe_idx on public.social_bookmarks (recipe_id);

alter table public.social_profiles enable row level security;
alter table public.social_recipes enable row level security;
alter table public.social_meals enable row level security;
alter table public.social_bookmarks enable row level security;

revoke all on public.social_profiles, public.social_recipes, public.social_meals, public.social_bookmarks
  from public, anon, authenticated;
grant select, insert, update, delete on public.social_profiles, public.social_recipes, public.social_meals, public.social_bookmarks
  to service_role;
grant select (id, handle, display_name) on public.social_profiles to anon, authenticated;
grant select (id, profile_id, title, ingredients, instructions, published_at) on public.social_recipes to anon, authenticated;
grant select on public.social_meals to anon, authenticated;
grant select, delete, insert (user_id, recipe_id) on public.social_bookmarks to authenticated;

create policy social_profiles_public_read on public.social_profiles for select to anon, authenticated using (true);
create policy social_recipes_public_read on public.social_recipes for select to anon, authenticated using (true);
create policy social_meals_public_read on public.social_meals for select to anon, authenticated using (recipe_id is not null);

-- Owner-filtered projection. The view can read the hidden user_id; its
-- consumers only see public fields and cannot lookup somebody else's mapping.
create view public.my_social_profile with (security_barrier = true) as
  select id, handle, display_name from public.social_profiles where user_id = (select auth.uid());
revoke all on public.my_social_profile from public, anon, authenticated;
grant select on public.my_social_profile to authenticated;

create policy social_bookmarks_owner_read on public.social_bookmarks for select to authenticated
  using (user_id = (select auth.uid()));
create policy social_bookmarks_owner_insert on public.social_bookmarks for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy social_bookmarks_owner_remove on public.social_bookmarks for delete to authenticated
  using (user_id = (select auth.uid()));

-- A private bucket with a public read policy for exactly the photos whose meal
-- rows exist. No write policies for app roles; do not reuse the Kitchen bucket.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('social-meals', 'social-meals', false, 2097152, array['image/jpeg']);

create policy social_meal_photo_read on storage.objects for select to anon, authenticated
  using (bucket_id = 'social-meals' and exists (
    select 1 from public.social_meals m where m.photo_path = name
  ));

create unique index social_meals_photo_idx on public.social_meals (photo_path);
