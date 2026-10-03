-- Structured ingredient and timer annotations on instruction text. See
-- docs/adr/0001-structured-instruction-annotations.md.
--
-- Ranges are zero-based UTF-16 offsets, end exclusive, matching NSRange.
-- PostgreSQL can't check that a range fits its instruction or that ranges
-- don't overlap; the API checks both before writing.

create type public.annotation_kind as enum ('ingredient', 'timer');
create type public.annotation_origin as enum ('manual', 'automatic');

-- Targets for the composite foreign keys below, so an annotation can only
-- point at children of its own recipe and owner.
alter table public.recipe_ingredients
  add constraint recipe_ingredients_owner_recipe_id_key unique (user_id, recipe_id, id);
alter table public.recipe_instructions
  add constraint recipe_instructions_owner_recipe_id_key unique (user_id, recipe_id, id);

create table public.instruction_annotations (
  id              uuid primary key,
  user_id         uuid not null references auth.users(id) on delete cascade,
  recipe_id       uuid not null,
  instruction_id  uuid not null,
  kind            public.annotation_kind not null,
  origin          public.annotation_origin not null,
  start_utf16     integer not null check (start_utf16 >= 0),
  length_utf16    integer not null check (length_utf16 > 0),
  surface_text    text not null check (length(surface_text) > 0),
  ingredient_id   uuid,
  minimum_seconds integer,
  maximum_seconds integer,

  constraint instruction_annotations_payload check (
    (kind = 'ingredient'
      and ingredient_id is not null
      and minimum_seconds is null
      and maximum_seconds is null)
    or
    (kind = 'timer'
      and ingredient_id is null
      and minimum_seconds > 0
      and maximum_seconds >= minimum_seconds)
  ),

  constraint instruction_annotations_instruction_fkey
    foreign key (user_id, recipe_id, instruction_id)
    references public.recipe_instructions (user_id, recipe_id, id)
    on delete cascade,

  -- Inactive for timers: a foreign key with a null column isn't checked.
  constraint instruction_annotations_ingredient_fkey
    foreign key (user_id, recipe_id, ingredient_id)
    references public.recipe_ingredients (user_id, recipe_id, id)
    on delete cascade
);

create index instruction_annotations_instruction_idx
  on public.instruction_annotations (instruction_id, start_utf16);
create index instruction_annotations_ingredient_idx
  on public.instruction_annotations (ingredient_id)
  where ingredient_id is not null;
create index instruction_annotations_recipe_idx
  on public.instruction_annotations (recipe_id);

alter table public.instruction_annotations enable row level security;

create policy owner_all on public.instruction_annotations for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

revoke all privileges on public.instruction_annotations from anon, authenticated;
grant select, insert, update, delete on public.instruction_annotations to authenticated;
