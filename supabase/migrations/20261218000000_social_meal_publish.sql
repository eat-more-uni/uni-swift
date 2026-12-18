-- Only the trusted operations service may call this after authenticating the
-- actor, getting explicit consent to share, and uploading a prepared JPEG to
-- social-meals/<meal ID>.jpg. Recipe and meal publication commit together.
create function public.publish_social_meal(
  actor_id uuid,
  meal_id uuid,
  shared_recipe_id uuid,
  kitchen_recipe_id uuid,
  meal_caption text,
  photo_aspect_ratio real,
  confirmed_recipe jsonb
) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare
  cook_id uuid;
  recipe_id_to_use uuid := shared_recipe_id;
  existing_meal public.social_meals%rowtype;
  published_fields jsonb;
  clean_caption text := nullif(btrim(meal_caption), '');
begin
  if meal_id is null or (shared_recipe_id is null) = (kitchen_recipe_id is null) then
    raise invalid_parameter_value using message = 'A meal requires exactly one recipe';
  end if;
  if (confirmed_recipe is null) <> (kitchen_recipe_id is null) then
    raise invalid_parameter_value using message = 'Confirm the public preview when sharing from Kitchen';
  end if;

  select id into cook_id from public.social_profiles where user_id = actor_id;
  if cook_id is null then
    raise insufficient_privilege using message = 'An invitation is required to publish';
  end if;

  -- Gate even retries on current membership and use one writer per submission.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('social-meal:' || meal_id::text, 0));
  select * into existing_meal from public.social_meals where id = meal_id;
  if found then
    if existing_meal.profile_id = cook_id
       and existing_meal.caption is not distinct from clean_caption
       and existing_meal.photo_ratio = photo_aspect_ratio
       and (existing_meal.recipe_id = shared_recipe_id or exists (
         select 1 from public.social_recipes sr
         where sr.id = existing_meal.recipe_id and sr.source_recipe_id = kitchen_recipe_id
           and sr.user_id = actor_id
       )) then
      recipe_id_to_use := existing_meal.recipe_id;
    else
      raise unique_violation using message = 'This meal ID cannot be reused';
    end if;
  elsif not exists (
    select 1 from storage.objects where bucket_id = 'social-meals' and name = meal_id::text || '.jpg'
  ) then
    raise invalid_parameter_value using message = 'Upload a meal photo before publishing';
  end if;

  if kitchen_recipe_id is not null and existing_meal.id is null then
    -- Only the owner can make a private recipe public. It is an explicit
    -- snapshot of title and ordered lines, not the full Kitchen record.
    insert into public.social_recipes (profile_id, user_id, source_recipe_id, title, ingredients, instructions)
    select cook_id, actor_id, r.id, btrim(r.title),
      array(select btrim(i.text) from public.recipe_ingredients i
            where i.recipe_id = r.id and i.user_id = actor_id and btrim(i.text) <> '' order by i.position),
      array(select btrim(s.text) from public.recipe_instructions s
            where s.recipe_id = r.id and s.user_id = actor_id and btrim(s.text) <> '' order by s.position)
    from public.recipes r where r.id = kitchen_recipe_id and r.user_id = actor_id
      and not exists (select 1 from public.social_recipes where source_recipe_id = r.id)
    on conflict (source_recipe_id) do nothing;

    select sr.id into recipe_id_to_use from public.social_recipes sr
      where sr.source_recipe_id = kitchen_recipe_id and sr.user_id = actor_id;
    if recipe_id_to_use is null then
      raise no_data_found using message = 'Kitchen recipe not found';
    end if;
  end if;

  if kitchen_recipe_id is not null then
    -- Check the actual public fields, not a parent version that may miss a
    -- line edit. A mismatch rolls back a newly inserted snapshot as well.
    select jsonb_build_object('title', sr.title, 'ingredients', sr.ingredients,
      'instructions', sr.instructions) into published_fields
      from public.social_recipes sr where sr.id = recipe_id_to_use for share;
    if published_fields is distinct from confirmed_recipe then
      raise check_violation using message = 'The public recipe preview changed; review it again';
    end if;
  end if;

  if existing_meal.id is not null then
    return meal_id;
  end if;

  insert into public.social_meals (id, profile_id, recipe_id, caption, photo_ratio)
  values (meal_id, cook_id, recipe_id_to_use, clean_caption, photo_aspect_ratio);
  return meal_id;
end;
$$;

revoke all on function public.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb)
  from public, anon, authenticated;
grant execute on function public.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb)
  to service_role;
