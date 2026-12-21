-- Retry metadata is deliberately separate from the publicly readable meals.
create table public.social_meal_submissions (
  meal_id uuid primary key references public.social_meals(id) on delete cascade,
  request_digest bytea not null
);
alter table public.social_meal_submissions enable row level security;
revoke all on public.social_meal_submissions from public, anon, authenticated, service_role;
grant select, insert on public.social_meal_submissions to service_role;

-- The sole Kitchen-to-public projection. Once a recipe is shared, show the
-- existing public snapshot, not subsequent edits to the private original.
create function public.social_meal_recipe_preview(actor_id uuid, kitchen_recipe_id uuid)
returns jsonb language sql stable security invoker set search_path = '' as $$
  select case when sr.id is not null then
    jsonb_build_object('title', sr.title, 'ingredients', sr.ingredients, 'instructions', sr.instructions)
  else
    jsonb_build_object('title', btrim(r.title),
      'ingredients', array(select btrim(i.text) from public.recipe_ingredients i
        where i.recipe_id = r.id and i.user_id = r.user_id and btrim(i.text) <> '' order by i.position, i.id),
      'instructions', array(select btrim(s.text) from public.recipe_instructions s
        where s.recipe_id = r.id and s.user_id = r.user_id and btrim(s.text) <> '' order by s.position, s.id))
  end
  from public.recipes r
  left join public.social_recipes sr on sr.source_recipe_id = r.id and sr.user_id = r.user_id
  where r.id = kitchen_recipe_id and r.user_id = actor_id
    and exists (select 1 from public.social_profiles where user_id = actor_id);
$$;
revoke all on function public.social_meal_recipe_preview(uuid, uuid) from public, anon, authenticated;
grant execute on function public.social_meal_recipe_preview(uuid, uuid) to service_role;
-- The preview runs as the invoker (the backend's service_role). It reads the
-- caller-scoped Kitchen rows, filtered by actor_id above; read-only access.
grant select on public.recipes, public.recipe_ingredients, public.recipe_instructions
  to service_role;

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
  submission_digest bytea;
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
  -- Hash the stored float's bytes, not session-dependent decimal formatting.
  submission_digest := pg_catalog.sha256(pg_catalog.convert_to(
    jsonb_build_array(shared_recipe_id, kitchen_recipe_id, clean_caption,
                      pg_catalog.encode(pg_catalog.float4send(photo_aspect_ratio), 'hex'), confirmed_recipe)::text,
    'UTF8'));
  select * into existing_meal from public.social_meals where id = meal_id;
  if found then
    if existing_meal.profile_id = cook_id
       and existing_meal.recipe_id is not null
       and exists (select 1 from public.social_meal_submissions s
                   where s.meal_id = existing_meal.id and s.request_digest = submission_digest) then
      return meal_id;
    end if;
    raise unique_violation using message = 'This meal ID cannot be reused';
  elsif not exists (
    select 1 from storage.objects where bucket_id = 'social-meals' and name = meal_id::text || '.jpg'
  ) then
    raise invalid_parameter_value using message = 'Upload a meal photo before publishing';
  end if;

  if kitchen_recipe_id is not null then
    select sr.id into recipe_id_to_use from public.social_recipes sr
      where sr.source_recipe_id = kitchen_recipe_id and sr.user_id = actor_id for share;
    if recipe_id_to_use is null then
      published_fields := public.social_meal_recipe_preview(actor_id, kitchen_recipe_id);
      if published_fields is null then
        raise no_data_found using message = 'Kitchen recipe not found';
      end if;
      insert into public.social_recipes (profile_id, user_id, source_recipe_id, title, ingredients, instructions)
      values (cook_id, actor_id, kitchen_recipe_id, published_fields->>'title',
        array(select jsonb_array_elements_text(published_fields->'ingredients')),
        array(select jsonb_array_elements_text(published_fields->'instructions')))
      on conflict (source_recipe_id) do nothing;
      select sr.id into strict recipe_id_to_use from public.social_recipes sr
        where sr.source_recipe_id = kitchen_recipe_id and sr.user_id = actor_id for share;
    end if;
    -- Check the actual public fields, not a parent version that may miss a
    -- line edit. A mismatch rolls back a newly inserted snapshot as well.
    published_fields := public.social_meal_recipe_preview(actor_id, kitchen_recipe_id);
    if published_fields is distinct from confirmed_recipe then
      raise check_violation using message = 'The public recipe preview changed; review it again';
    end if;
  end if;

  insert into public.social_meals (id, profile_id, recipe_id, caption, photo_ratio)
  values (meal_id, cook_id, recipe_id_to_use, clean_caption, photo_aspect_ratio);
  insert into public.social_meal_submissions (meal_id, request_digest)
  values (meal_id, submission_digest);
  return meal_id;
end;
$$;

revoke all on function public.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb)
  from public, anon, authenticated;
grant execute on function public.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb)
  to service_role;
