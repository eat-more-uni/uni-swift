alter table public.social_meals
  add column recipe_title_disclosed boolean not null default false,
  add column published_with_recipe boolean not null default false;

alter policy social_meals_member_read on public.social_meals
  using (uni_social_private.can_read_social(profile_id, audience));

revoke select on public.social_meals from authenticated;
grant select (id, profile_id, caption, photo_path, photo_ratio, posted_at, audience, recipe_title_disclosed, published_with_recipe)
  on public.social_meals to authenticated;

create function uni_social_private.note_new_social_recipe()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform pg_catalog.set_config('uni.new_social_recipes',
    coalesce(pg_catalog.current_setting('uni.new_social_recipes', true), '') || new.id::text || ',', true);
  return null;
end;
$$;

create trigger note_new_social_recipe after insert on public.social_recipes
  for each row execute function uni_social_private.note_new_social_recipe();

create function uni_social_private.mark_simultaneous_publication()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.published_with_recipe := new.recipe_id is not null
    and position(new.recipe_id::text || ',' in coalesce(pg_catalog.current_setting('uni.new_social_recipes', true), '')) > 0;
  return new;
end;
$$;

create trigger mark_simultaneous_publication before insert on public.social_meals
  for each row execute function uni_social_private.mark_simultaneous_publication();

create function public.set_social_meal_title_disclosure(target_meal uuid, disclosed boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.social_meals set recipe_title_disclosed = coalesce(disclosed, false)
    where id = target_meal and profile_id = uni_social_private.require_social_viewer()
      and (not coalesce(disclosed, false) or exists (
        select 1 from public.social_recipes s where s.id = social_meals.recipe_id and s.profile_id = social_meals.profile_id));
  if not found then
    raise no_data_found using message = 'Meal not found';
  end if;
end;
$$;

create view public.social_meal_recipes with (security_barrier = true) as
  select m.id as meal_id, m.published_with_recipe,
    case when readable.ok then 'readable' when titled.ok then 'title_only' else 'unavailable' end as state,
    case when readable.ok then s.id end as recipe_id,
    case when readable.ok or titled.ok then s.title end as title
  from public.social_meals m
  left join public.social_recipes s on s.id = m.recipe_id
  cross join lateral (select s.id is not null and (
      (s.is_public and uni_social_private.can_read_social(s.profile_id, 'public'))
      or uni_social_private.tagged_import_readable(s.id)) as ok) readable
  cross join lateral (select s.id is not null and m.recipe_title_disclosed
      and s.profile_id = m.profile_id and uni_social_private.can_read_social(m.profile_id, 'friends') as ok) titled
  where uni_social_private.can_read_social(m.profile_id, m.audience);

revoke all on public.social_meal_recipes from public, anon, authenticated, service_role;
grant select on public.social_meal_recipes to authenticated;

revoke all on function uni_social_private.note_new_social_recipe(), uni_social_private.mark_simultaneous_publication()
  from public, anon, authenticated, service_role;
revoke all on function public.set_social_meal_title_disclosure(uuid, boolean) from public, anon, authenticated, service_role;
grant execute on function public.set_social_meal_title_disclosure(uuid, boolean) to authenticated;
