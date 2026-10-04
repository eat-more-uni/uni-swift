create extension if not exists citext with schema extensions;

create table public.recipe_tags (
  recipe_id uuid not null references public.recipes(id) on delete cascade,
  user_id   uuid not null references auth.users(id) on delete cascade,
  name      extensions.citext not null
    check (length(btrim(name::text)) between 1 and 40),
  primary key (recipe_id, name)
);

create index recipe_tags_user_name_idx
  on public.recipe_tags (user_id, name);

alter table public.recipe_tags enable row level security;

create policy owner_all on public.recipe_tags for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

revoke all privileges on public.recipe_tags from anon, authenticated;
grant select, insert, update, delete on public.recipe_tags to authenticated;
