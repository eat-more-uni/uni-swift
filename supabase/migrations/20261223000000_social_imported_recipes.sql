create function uni_social_private.kitchen_recipe_imported(recipe public.recipes)
returns boolean language sql immutable set search_path = '' as $$
  select case coalesce(recipe.origin, case when nullif(btrim(recipe.source_url), '') is not null then 'import' else 'original' end)
    when 'import' then true
    when 'copy' then recipe.credit_url is not null or nullif(btrim(recipe.source_url), '') is not null
    else false end;
$$;

create function uni_social_private.classify_new_recipe()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.origin is null then
    new.origin := case when nullif(btrim(new.source_url), '') is not null then 'import' else 'original' end;
    if new.origin = 'import' then
      select credit_name, credit_url into new.credit_name, new.credit_url
        from uni_social_private.recipe_credit(new.source_name, new.source_url);
    end if;
  end if;
  return new;
end;
$$;

create trigger classify_new_recipe before insert on public.recipes
  for each row execute function uni_social_private.classify_new_recipe();

create function uni_social_private.refresh_private_snapshot(kitchen public.recipes)
returns void language sql security definer set search_path = '' as $$
  update public.social_recipes s set title = f.fields->>'title',
    ingredients = array(select jsonb_array_elements_text(f.fields->'ingredients')),
    instructions = array(select jsonb_array_elements_text(f.fields->'instructions'))
  from (select uni_social_private.kitchen_recipe_fields(kitchen) as fields) f
  where s.source_recipe_id = kitchen.id and not s.is_public and f.fields->>'title' <> ''
    and jsonb_array_length(f.fields->'ingredients') > 0 and jsonb_array_length(f.fields->'instructions') > 0;
$$;

create or replace function uni_social_private.public_recipe_metadata()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  kitchen public.recipes;
begin
  select * into kitchen from public.recipes where id = new.source_recipe_id and user_id = new.user_id;
  if not found then
    raise foreign_key_violation using message = 'Kitchen recipe does not belong to the cook';
  end if;
  new.origin := coalesce(kitchen.origin,
    case when nullif(btrim(kitchen.source_url), '') is not null then 'import' else 'original' end);
  new.adapted_from := kitchen.adapted_from;
  new.source_name := kitchen.credit_name;
  new.source_url := kitchen.credit_url;
  if kitchen.origin is null and new.origin = 'import' then
    select credit_name, credit_url into new.source_name, new.source_url
      from uni_social_private.recipe_credit(kitchen.source_name, kitchen.source_url);
  end if;
  new.tags := array(select t.name from public.recipe_tags t
    where t.recipe_id = kitchen.id and t.user_id = kitchen.user_id order by t.name);
  return new;
end;
$$;

create or replace function uni_social_private.social_meal_recipe_preview(actor_id uuid, kitchen_recipe_id uuid)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select case when s.id is null or not s.is_public then uni_social_private.kitchen_recipe_fields(r)
    else jsonb_build_object('title', s.title, 'ingredients', s.ingredients, 'instructions', s.instructions) end
  from public.recipes r left join public.social_recipes s on s.source_recipe_id = r.id
  where r.id = kitchen_recipe_id and r.user_id = actor_id and r.status = 'published'
    and (s.id is null or s.is_public or uni_social_private.kitchen_recipe_imported(r))
    and exists (select 1 from public.social_profiles where user_id = actor_id);
$$;

create or replace function public.publish_social_meal(actor_id uuid, meal_id uuid, shared_recipe_id uuid, kitchen_recipe_id uuid,
  meal_caption text, photo_aspect_ratio real, confirmed_recipe jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid;
  author uuid;
  readable boolean;
  kitchen public.recipes;
begin
  perform 1 from uni_social_private.rollout where singleton for share;
  perform 1 from uni_social_private.allowlist where user_id = actor_id for share;
  select p.id into viewer from public.social_profiles p where p.user_id = actor_id for share;
  if uni_social_private.access_for(actor_id) <> 'eligible' then
    raise insufficient_privilege using message = 'Social access is unavailable';
  end if;
  if meal_id is not null and kitchen_recipe_id is null and shared_recipe_id is not null then
    select r.profile_id into author from public.social_recipes r where r.id = shared_recipe_id;
    if author is not null and author <> viewer then
      perform uni_social_private.lock_relationship(viewer, author);
    end if;
    select r.is_public into readable from public.social_recipes r where r.id = shared_recipe_id for share;
    if not coalesce(readable, false) or not uni_social_private.can_read_social_as(viewer, author, 'public') then
      raise foreign_key_violation using message = 'Shared recipe is unavailable';
    end if;
  elsif kitchen_recipe_id is not null and shared_recipe_id is null then
    select * into kitchen from public.recipes where id = kitchen_recipe_id and user_id = actor_id for share;
    select r.is_public into readable from public.social_recipes r where r.source_recipe_id = kitchen_recipe_id for share;
    if readable is false and not coalesce(uni_social_private.kitchen_recipe_imported(kitchen), false) then
      raise foreign_key_violation using message = 'Shared recipe is unavailable';
    end if;
    if readable is false then
      perform uni_social_private.refresh_private_snapshot(kitchen);
    end if;
  end if;
  return uni_social_private.publish_social_meal(actor_id, meal_id, shared_recipe_id, kitchen_recipe_id,
    meal_caption, photo_aspect_ratio, confirmed_recipe);
end;
$$;

create or replace function public.save_kitchen_recipe(target_id uuid, expected_version integer, recipe jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  viewer uuid;
  kitchen public.recipes;
  source public.social_recipes;
  source_id uuid := (recipe->>'copied_from_recipe_id')::uuid;
  requested_origin text := recipe->>'origin';
  requested_audience text := recipe->>'social_audience';
  next_status public.recipe_status := coalesce((recipe->>'status')::public.recipe_status, 'draft');
  ingredient_rows jsonb := coalesce(recipe->'ingredients', '[]');
  instruction_rows jsonb := coalesce(recipe->'instructions', '[]');
  written integer;
  shared_id uuid;
  was_public boolean;
  fields jsonb;
  saved_origin text;
  credit_label text;
  credit_link text;
  attribution text;
begin
  if actor is null then raise insufficient_privilege; end if;
  if (target_id is null) <> (expected_version is null)
    or (target_id is not null and (requested_origin is not null or source_id is not null))
    or requested_origin not in ('original', 'import')
    or (source_id is not null and requested_origin is not null)
    or requested_audience not in ('private', 'public')
    or (requested_audience = 'public' and next_status <> 'published') then
    raise invalid_parameter_value using message = 'Invalid recipe origin, audience or version';
  end if;

  if requested_audience = 'public' or source_id is not null then
    perform 1 from uni_social_private.rollout where singleton for share;
    perform 1 from uni_social_private.allowlist where user_id = actor for share;
    perform 1 from public.social_profiles where user_id = actor for share;
    viewer := uni_social_private.require_social_viewer();
  end if;

  if target_id is null then
    saved_origin := case when requested_origin is distinct from 'original'
      and nullif(btrim(recipe->>'source_url'), '') is not null then 'import' else 'original' end;
    if source_id is not null then
      select profile_id into source.profile_id from public.social_recipes where id = source_id;
      if source.profile_id is not null and viewer <> source.profile_id then
        perform uni_social_private.lock_relationship(viewer, source.profile_id);
      end if;
      select * into source from public.social_recipes where id = source_id for share;
      if not coalesce(source.is_public, false)
        or not uni_social_private.can_read_social_as(viewer, source.profile_id, 'public') then
        raise no_data_found using message = 'Shared recipe is unavailable';
      end if;
      saved_origin := 'copy';
      select '@' || handle into attribution from public.social_profiles where id = source.profile_id;
      credit_label := source.source_name;
      credit_link := source.source_url;
    elsif saved_origin = 'import' then
      select credit_name, credit_url into credit_label, credit_link
        from uni_social_private.recipe_credit(recipe->>'source_name', recipe->>'source_url');
    end if;
    insert into public.recipes (user_id, title, source_url, source_name, notes, status, origin, adapted_from, credit_name, credit_url)
    values (actor, coalesce(recipe->>'title', ''), recipe->>'source_url', recipe->>'source_name', recipe->>'notes',
      next_status, saved_origin, attribution, credit_label, credit_link) returning * into kitchen;
  else
    select * into kitchen from public.recipes where id = target_id and user_id = actor for update;
    if not found or kitchen.version is distinct from expected_version then
      return jsonb_build_object('current_version', kitchen.version);
    end if;
    saved_origin := coalesce(kitchen.origin, case when nullif(btrim(kitchen.source_url), '') is not null then 'import' else 'original' end);
    credit_label := kitchen.credit_name;
    credit_link := kitchen.credit_url;
    if kitchen.origin is null and saved_origin = 'import' then
      select credit_name, credit_url into credit_label, credit_link
        from uni_social_private.recipe_credit(kitchen.source_name, kitchen.source_url);
    end if;
    update public.recipes set title = coalesce(recipe->>'title', ''), source_url = recipe->>'source_url',
      source_name = recipe->>'source_name', notes = recipe->>'notes', status = next_status,
      origin = saved_origin, credit_name = credit_label, credit_url = credit_link,
      version = kitchen.version + 1, updated_at = now()
      where id = kitchen.id and user_id = actor returning * into kitchen;
  end if;

  delete from public.instruction_annotations where recipe_id = kitchen.id and user_id = actor;
  delete from public.recipe_ingredients old where old.recipe_id = kitchen.id and old.user_id = actor
    and not exists (select 1 from jsonb_array_elements(ingredient_rows) i where (i->>'id')::uuid = old.id);
  delete from public.recipe_instructions old where old.recipe_id = kitchen.id and old.user_id = actor
    and not exists (select 1 from jsonb_array_elements(instruction_rows) i where (i->>'id')::uuid = old.id);

  insert into public.recipe_ingredients as child (id, recipe_id, user_id, position, text, quantity, unit)
    select (item->>'id')::uuid, kitchen.id, actor, (n - 1)::integer, item->>'text', item->>'quantity', item->>'unit'
    from jsonb_array_elements(ingredient_rows) with ordinality as items(item, n)
    on conflict (id) do update set position = excluded.position, text = excluded.text,
      quantity = excluded.quantity, unit = excluded.unit
    where child.recipe_id = kitchen.id and child.user_id = actor;
  get diagnostics written = row_count;
  if written <> jsonb_array_length(ingredient_rows) then
    raise sqlstate 'PT422' using message = 'invalid_child';
  end if;

  insert into public.recipe_instructions as child (id, recipe_id, user_id, position, text)
    select (item->>'id')::uuid, kitchen.id, actor, (n - 1)::integer, item->>'text'
    from jsonb_array_elements(instruction_rows) with ordinality as items(item, n)
    on conflict (id) do update set position = excluded.position, text = excluded.text
    where child.recipe_id = kitchen.id and child.user_id = actor;
  get diagnostics written = row_count;
  if written <> jsonb_array_length(instruction_rows) then
    raise sqlstate 'PT422' using message = 'invalid_child';
  end if;

  insert into public.instruction_annotations (id, recipe_id, user_id, instruction_id, kind, origin,
    start_utf16, length_utf16, surface_text, ingredient_id, minimum_seconds, maximum_seconds)
    select a.id, kitchen.id, actor, (item->>'id')::uuid, a.kind, a.origin,
      a.start_utf16, a.length_utf16, a.surface_text, a.ingredient_id, a.minimum_seconds, a.maximum_seconds
    from jsonb_array_elements(instruction_rows) item
    cross join lateral jsonb_to_recordset(coalesce(item->'annotations', '[]')) as a(
      id uuid, kind public.annotation_kind, origin public.annotation_origin, start_utf16 integer, length_utf16 integer,
      surface_text text, ingredient_id uuid, minimum_seconds integer, maximum_seconds integer);

  delete from public.recipe_tags where recipe_id = kitchen.id and user_id = actor;
  insert into public.recipe_tags (recipe_id, user_id, name)
    select kitchen.id, actor, tag from jsonb_array_elements_text(coalesce(recipe->'tags', '[]')) tag;

  if uni_social_private.kitchen_recipe_imported(kitchen) then
    if requested_audience = 'public' then
      raise check_violation using message = 'An imported recipe stays private';
    end if;
    update public.social_recipes set is_public = false where source_recipe_id = kitchen.id and is_public;
    perform uni_social_private.refresh_private_snapshot(kitchen);
    return jsonb_build_object('id', kitchen.id);
  end if;

  select id, is_public into shared_id, was_public from public.social_recipes where source_recipe_id = kitchen.id for update;
  if requested_audience = 'private' or next_status = 'draft' then
    update public.social_recipes set is_public = false where id = shared_id and is_public;
  elsif requested_audience = 'public' or was_public then
    fields := uni_social_private.kitchen_recipe_fields(kitchen);
    if fields->>'title' = '' or jsonb_array_length(fields->'ingredients') = 0
      or jsonb_array_length(fields->'instructions') = 0 then
      raise check_violation using message = 'A public recipe requires a title, ingredients and instructions';
    end if;
    if shared_id is null then
      insert into public.social_recipes (profile_id, user_id, source_recipe_id, title, ingredients, instructions)
      values (viewer, actor, kitchen.id, fields->>'title',
        array(select jsonb_array_elements_text(fields->'ingredients')),
        array(select jsonb_array_elements_text(fields->'instructions')));
    else
      update public.social_recipes set is_public = true, title = fields->>'title',
        ingredients = array(select jsonb_array_elements_text(fields->'ingredients')),
        instructions = array(select jsonb_array_elements_text(fields->'instructions')) where id = shared_id;
    end if;
  end if;
  return jsonb_build_object('id', kitchen.id);
end;
$$;

create function uni_social_private.keep_imported_recipe_private()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.is_public and exists (select 1 from public.recipes r
    where r.id = new.source_recipe_id and uni_social_private.kitchen_recipe_imported(r)) then
    new.is_public := false;
  end if;
  return new;
end;
$$;

create trigger keep_imported_recipe_private before insert or update of is_public on public.social_recipes
  for each row execute function uni_social_private.keep_imported_recipe_private();

create function uni_social_private.tagged_import_readable(shared_recipe_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_meals m
    join public.social_recipes s on s.id = m.recipe_id and not s.is_public
    join public.recipes r on r.id = s.source_recipe_id and uni_social_private.kitchen_recipe_imported(r)
    where m.recipe_id = shared_recipe_id and uni_social_private.can_read_social(m.profile_id, m.audience));
$$;

create policy social_recipes_tagged_import_read on public.social_recipes for select to authenticated
  using (not is_public and uni_social_private.tagged_import_readable(id));

create function uni_social_private.social_recipe_is_public(shared_recipe_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_recipes where id = shared_recipe_id and is_public);
$$;

alter policy social_bookmarks_owner_insert on public.social_bookmarks
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.social_recipes r where r.id = recipe_id)
    and uni_social_private.social_recipe_is_public(recipe_id));

create function uni_social_private.backfill_imported_recipes()
returns void language sql security definer set search_path = '' as $$
  update public.recipes set origin = 'original'
    where origin = 'import' and credit_url is null and nullif(btrim(source_url), '') is null;
  update public.recipes r set origin = 'import',
    credit_name = (select c.credit_name from uni_social_private.recipe_credit(r.source_name, r.source_url) c),
    credit_url = (select c.credit_url from uni_social_private.recipe_credit(r.source_name, r.source_url) c)
    where r.origin is null and nullif(btrim(r.source_url), '') is not null;
  update public.recipes set origin = 'original' where origin is null;
  update public.social_recipes s set is_public = false
    from public.recipes r where r.id = s.source_recipe_id and s.is_public and uni_social_private.kitchen_recipe_imported(r);
  update public.social_recipes set title = title where title is not null;
$$;

select uni_social_private.backfill_imported_recipes();

revoke all on function uni_social_private.kitchen_recipe_imported(public.recipes),
  uni_social_private.keep_imported_recipe_private(), uni_social_private.tagged_import_readable(uuid),
  uni_social_private.classify_new_recipe(), uni_social_private.refresh_private_snapshot(public.recipes),
  uni_social_private.backfill_imported_recipes()
  from public, anon, authenticated, service_role;
revoke all on function uni_social_private.social_recipe_is_public(uuid) from public, anon, authenticated, service_role;
grant execute on function uni_social_private.tagged_import_readable(uuid), uni_social_private.social_recipe_is_public(uuid) to authenticated;
