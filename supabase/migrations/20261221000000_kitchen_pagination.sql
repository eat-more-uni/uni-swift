create index recipes_kitchen_page_idx on public.recipes (user_id, status, updated_at desc, id desc);

create schema kitchen_query;
revoke all on schema kitchen_query from public, anon, authenticated;
grant usage on schema kitchen_query to authenticated;

create function kitchen_query.unicode_case_key(input_text text) returns text
language sql immutable strict security invoker
set search_path = ''
as $$
  select normalize(array_to_string(array(
    select replace(lower(upper(replace(part, 'ẞ', 'ß') collate pg_catalog."und-x-icu")), 'ς', 'σ')
    from unnest(string_to_array(normalize(input_text, NFD), 'ı')) with ordinality as segments(part, ordinal)
    order by ordinal
  ), 'ı'));
$$;

revoke all on function kitchen_query.unicode_case_key(text) from public, anon, authenticated;
grant execute on function kitchen_query.unicode_case_key(text) to authenticated;

create function kitchen_query.matching_recipes(
  requested_status public.recipe_status,
  requested_folder_id uuid,
  search_text text,
  selected_tags text[]
) returns setof public.recipes
language sql stable security invoker
set search_path = ''
as $$
  select recipe.*
  from public.recipes recipe
  cross join lateral (
    select kitchen_query.unicode_case_key(btrim(coalesce(search_text, ''),
      U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000'))
      as needle
  ) query
  where recipe.user_id = (select auth.uid())
    and recipe.status = requested_status
    and (requested_folder_id is null or exists (
      select 1 from public.recipe_folders member
      join public.folders folder on folder.id = member.folder_id and folder.user_id = recipe.user_id
      where member.recipe_id = recipe.id and member.user_id = recipe.user_id
        and member.folder_id = requested_folder_id
    ))
    and not exists (
      select 1 from unnest(selected_tags) as selected(name)
      where not exists (
        select 1 from public.recipe_tags tag
        where tag.recipe_id = recipe.id and tag.user_id = recipe.user_id
          and kitchen_query.unicode_case_key(tag.name::text) collate "C" = kitchen_query.unicode_case_key(selected.name)
      )
    )
    and (query.needle = '' or strpos(kitchen_query.unicode_case_key(recipe.title) collate "C", query.needle) > 0 or exists (
      select 1 from public.recipe_tags tag
      where tag.recipe_id = recipe.id and tag.user_id = recipe.user_id
        and strpos(kitchen_query.unicode_case_key(tag.name::text) collate "C", query.needle) > 0
    ) or exists (
      select 1 from public.recipe_ingredients ingredient
      where ingredient.recipe_id = recipe.id and ingredient.user_id = recipe.user_id
        and strpos(kitchen_query.unicode_case_key(ingredient.text) collate "C", query.needle) > 0
    ));
$$;

revoke all on function kitchen_query.matching_recipes(public.recipe_status, uuid, text, text[]) from public, anon, authenticated;
grant execute on function kitchen_query.matching_recipes(public.recipe_status, uuid, text, text[]) to authenticated;

create function public.kitchen_recipe_page(
  recipe_status public.recipe_status default 'published',
  folder_id uuid default null,
  search_text text default null,
  selected_tags text[] default null,
  before_updated_at timestamptz default null,
  before_id uuid default null
) returns jsonb
language plpgsql stable security invoker
set search_path = ''
as $$
begin
  if (before_updated_at is null) <> (before_id is null) then
    raise exception 'Both cursor fields are required' using errcode = '22023';
  end if;

  return (
    with candidates as materialized (
      select recipe.*
      from kitchen_query.matching_recipes(recipe_status, folder_id, search_text, selected_tags) recipe
      where before_id is null or (recipe.updated_at, recipe.id) < (before_updated_at, before_id)
      order by recipe.updated_at desc, recipe.id desc
      limit 25
    ), page as materialized (
      select * from candidates
      order by updated_at desc, id desc
      limit 24
    )
    select jsonb_build_object(
      'recipes', coalesce((
        select jsonb_agg(to_jsonb(recipe) || jsonb_build_object(
          'tags', coalesce((
            select jsonb_agg(jsonb_build_object('name', tag.name) order by tag.name)
            from public.recipe_tags tag
            where tag.recipe_id = recipe.id and tag.user_id = recipe.user_id
          ), '[]'::jsonb),
          'ingredients', coalesce((
            select jsonb_agg(to_jsonb(ingredient) order by ingredient.position, ingredient.id)
            from public.recipe_ingredients ingredient
            where ingredient.recipe_id = recipe.id and ingredient.user_id = recipe.user_id
          ), '[]'::jsonb),
          'recipe_folders', coalesce((
            select jsonb_agg(jsonb_build_object('folder_id', member.folder_id) order by member.folder_id)
            from public.recipe_folders member
            join public.folders folder on folder.id = member.folder_id and folder.user_id = recipe.user_id
            where member.recipe_id = recipe.id and member.user_id = recipe.user_id
          ), '[]'::jsonb)
        ) order by recipe.updated_at desc, recipe.id desc)
        from page recipe
      ), '[]'::jsonb),
      'next_cursor', case when (select count(*) from candidates) = 25 then (
        select jsonb_build_object('updated_at', updated_at, 'id', id)
        from page order by updated_at, id limit 1
      ) end
    )
  );
end;
$$;

revoke all on function public.kitchen_recipe_page(public.recipe_status, uuid, text, text[], timestamptz, uuid) from public, anon, authenticated, service_role;
grant execute on function public.kitchen_recipe_page(public.recipe_status, uuid, text, text[], timestamptz, uuid) to authenticated;

create function public.kitchen_recipe_summary(
  recipe_status public.recipe_status default 'published',
  folder_id uuid default null,
  search_text text default null,
  selected_tags text[] default null
) returns jsonb
language sql stable security invoker
set search_path = ''
as $$
  with matching as materialized (
    select recipe.id, recipe.user_id
    from kitchen_query.matching_recipes($1, $2, $3, $4) recipe
  ), tag_counts as (
    select min(tag.name::text collate "C") as name, count(distinct recipe.id) as recipe_count
    from matching recipe
    join public.recipe_tags tag on tag.recipe_id = recipe.id and tag.user_id = recipe.user_id
    group by kitchen_query.unicode_case_key(tag.name::text) collate "C"
  ), member_counts as (
    select member.folder_id, count(*) as recipe_count
    from matching recipe
    join public.recipe_folders member on member.recipe_id = recipe.id and member.user_id = recipe.user_id
    group by member.folder_id
  ), folder_counts as (
    select folder.id, folder.name, coalesce(member_counts.recipe_count, 0) as recipe_count
    from public.folders folder
    left join member_counts on folder.id = member_counts.folder_id
    where folder.user_id = (select auth.uid())
  )
  select jsonb_build_object(
    'tags', coalesce((select jsonb_agg(to_jsonb(counts) order by recipe_count desc, name)
      from tag_counts counts), '[]'::jsonb),
    'folders', coalesce((select jsonb_agg(to_jsonb(counts) order by name, id)
      from folder_counts counts), '[]'::jsonb)
  );
$$;

revoke all on function public.kitchen_recipe_summary(public.recipe_status, uuid, text, text[]) from public, anon, authenticated, service_role;
grant execute on function public.kitchen_recipe_summary(public.recipe_status, uuid, text, text[]) to authenticated;
