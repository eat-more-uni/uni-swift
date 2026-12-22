create schema if not exists uni_social_private;
revoke all on schema uni_social_private from public, anon, authenticated, service_role;

create table uni_social_private.rollout (
  singleton boolean primary key default true check (singleton),
  mode text not null default 'disabled' check (mode in ('disabled', 'allowlist', 'open')),
  rules_version integer check (rules_version > 0),
  check (mode = 'disabled' or rules_version is not null)
);
insert into uni_social_private.rollout default values;

create table uni_social_private.allowlist (
  user_id uuid primary key references auth.users(id) on delete cascade
);

alter table public.social_profiles
  add column avatar_path text unique check (avatar_path ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$'),
  add column accepted_rules_version integer check (accepted_rules_version > 0),
  add column rules_accepted_at timestamptz,
  add constraint social_profile_rules_acceptance_pair check ((accepted_rules_version is null) = (rules_accepted_at is null)),
  add column suspended_at timestamptz,
  add column recipe_audience_default text not null default 'public' check (recipe_audience_default in ('private', 'public')),
  add column meal_audience_default text not null default 'public' check (meal_audience_default in ('friends', 'public'));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('social-avatars', 'social-avatars', false, 2097152, array['image/jpeg']);

create function uni_social_private.access_for(actor uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when u.id is null or u.is_anonymous is distinct from false then 'signed_out'
    when r.mode is null or r.mode = 'disabled' or r.rules_version is null then 'disabled'
    when p.suspended_at is not null then 'suspended'
    when r.mode = 'allowlist' and a.user_id is null then 'staged_out'
    when p.accepted_rules_version is distinct from r.rules_version then 'needs_enrollment'
    else 'eligible'
  end
  from (select actor as user_id) request
  left join auth.users u on u.id = request.user_id
  left join uni_social_private.rollout r on r.singleton
  left join uni_social_private.allowlist a on a.user_id = u.id
  left join public.social_profiles p on p.user_id = u.id;
$$;

create function uni_social_private.eligible_profile(profile uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_profiles p
    where p.id = profile and uni_social_private.access_for(p.user_id) = 'eligible');
$$;

create function uni_social_private.viewer_is_eligible()
returns boolean language sql stable security definer set search_path = '' as $$
  select uni_social_private.access_for(auth.uid()) = 'eligible';
$$;

revoke all on all functions in schema uni_social_private from public, anon, authenticated, service_role;
grant execute on function uni_social_private.eligible_profile(uuid), uni_social_private.viewer_is_eligible() to authenticated;

create function public.social_access()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('status', decision.status, 'rules_version', case
    when decision.status in ('needs_enrollment', 'eligible') then
      (select rules_version from uni_social_private.rollout where singleton)
    end)
  from (select uni_social_private.access_for(auth.uid()) as status) decision;
$$;

create function public.enroll_social_member(requested_handle text, requested_name text, rules_version integer,
  requested_avatar_path text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  profile uuid;
  current_version integer;
  previous_version integer;
  clean_handle text := lower(btrim(requested_handle) collate "C");
  clean_name text := btrim(requested_name);
begin
  select r.rules_version into current_version from uni_social_private.rollout r where r.singleton for share;
  if uni_social_private.access_for(actor) not in ('needs_enrollment', 'eligible') then
    raise insufficient_privilege using message = 'Social enrollment is unavailable';
  end if;

  perform 1 from uni_social_private.allowlist where user_id = actor for share;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('social-enrollment'), pg_catalog.hashtext(actor::text));
  select id, accepted_rules_version into profile, previous_version from public.social_profiles
    where user_id = actor for update;
  if uni_social_private.access_for(actor) not in ('needs_enrollment', 'eligible') then
    raise insufficient_privilege using message = 'Social enrollment is unavailable';
  end if;
  if rules_version is distinct from current_version then
    raise invalid_parameter_value using message = 'Accept the current social rules';
  end if;
  if profile is not null and previous_version = current_version then
    return profile;
  end if;
  if requested_avatar_path is not null and not exists (
    select 1 from storage.objects o where o.bucket_id = 'social-avatars'
      and o.name = requested_avatar_path and o.owner_id = actor::text
  ) then
    raise invalid_parameter_value using message = 'Choose an avatar staged for this account';
  end if;
  if profile is null then
    insert into public.social_profiles (user_id, handle, display_name, avatar_path, accepted_rules_version, rules_accepted_at)
      values (actor, clean_handle, clean_name, requested_avatar_path, current_version, statement_timestamp())
      returning id into profile;
  else
    update public.social_profiles set accepted_rules_version = current_version, rules_accepted_at = statement_timestamp(),
      avatar_path = coalesce(requested_avatar_path, avatar_path) where id = profile;
  end if;
  return profile;
end;
$$;

create function public.set_social_audience_defaults(recipe_default text, meal_default text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
begin
  perform 1 from uni_social_private.rollout where singleton for share;
  perform 1 from uni_social_private.allowlist where user_id = actor for share;
  perform 1 from public.social_profiles where user_id = actor for no key update;
  update public.social_profiles set recipe_audience_default = recipe_default, meal_audience_default = meal_default
  where user_id = actor and uni_social_private.access_for(actor) = 'eligible';
  if not found then
    raise insufficient_privilege using message = 'Social access is unavailable';
  end if;
end;
$$;

revoke all on function public.social_access(), public.enroll_social_member(text, text, integer, text),
  public.set_social_audience_defaults(text, text) from public, anon, authenticated, service_role;
grant execute on function public.social_access(), public.enroll_social_member(text, text, integer, text),
  public.set_social_audience_defaults(text, text) to authenticated;

revoke select (id, handle, display_name) on public.social_profiles from anon;
revoke select (id, profile_id, title, ingredients, instructions, published_at) on public.social_recipes from anon;
revoke select on public.social_meals from anon;
grant select (avatar_path) on public.social_profiles to authenticated;

create or replace view public.my_social_profile with (security_barrier = true) as
  select id, handle, display_name, avatar_path, recipe_audience_default, meal_audience_default
  from public.social_profiles where user_id = (select auth.uid()) and (select uni_social_private.viewer_is_eligible());

drop policy social_profiles_public_read on public.social_profiles;
drop policy social_recipes_public_read on public.social_recipes;
drop policy social_meals_public_read on public.social_meals;
drop policy social_meal_photo_read on storage.objects;

create policy social_profiles_member_read on public.social_profiles for select to authenticated
  using ((select uni_social_private.viewer_is_eligible()) and uni_social_private.eligible_profile(id));
create policy social_recipes_member_read on public.social_recipes for select to authenticated
  using ((select uni_social_private.viewer_is_eligible()) and uni_social_private.eligible_profile(profile_id));
create policy social_meals_member_read on public.social_meals for select to authenticated
  using (uni_social_private.eligible_profile(profile_id) and exists (select 1 from public.social_recipes r where r.id = recipe_id));

alter policy social_bookmarks_owner_read on public.social_bookmarks
  using (user_id = (select auth.uid()) and (select uni_social_private.viewer_is_eligible()));
alter policy social_bookmarks_owner_insert on public.social_bookmarks
  with check (user_id = (select auth.uid()) and exists (select 1 from public.social_recipes r where r.id = recipe_id));
alter policy social_bookmarks_owner_remove on public.social_bookmarks
  using (user_id = (select auth.uid()) and (select uni_social_private.viewer_is_eligible()));

create policy social_meal_photo_read on storage.objects for select to authenticated
  using (bucket_id = 'social-meals'
    and storage.operation() in ('storage.object.get_authenticated', 'object.get_authenticated')
    and exists (select 1 from public.social_meals m where m.photo_path = name));
create policy social_avatar_photo_read on storage.objects for select to authenticated
  using (bucket_id = 'social-avatars'
    and storage.operation() in ('storage.object.get_authenticated', 'object.get_authenticated')
    and exists (select 1 from public.social_profiles p where p.avatar_path = name));

revoke insert, update on public.social_profiles, public.social_recipes, public.social_meals from service_role;

alter function public.social_meal_recipe_preview(uuid, uuid) set schema uni_social_private;
alter function public.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb) set schema uni_social_private;
revoke execute on function uni_social_private.social_meal_recipe_preview(uuid, uuid),
  uni_social_private.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb) from service_role;

create function public.social_meal_recipe_preview(actor_id uuid, kitchen_recipe_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when uni_social_private.access_for(actor_id) = 'eligible' then
    uni_social_private.social_meal_recipe_preview(actor_id, kitchen_recipe_id) end;
$$;

create function public.publish_social_meal(actor_id uuid, meal_id uuid, shared_recipe_id uuid, kitchen_recipe_id uuid,
  meal_caption text, photo_aspect_ratio real, confirmed_recipe jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from uni_social_private.rollout where singleton for share;
  perform 1 from uni_social_private.allowlist where user_id = actor_id for share;
  perform 1 from public.social_profiles where user_id = actor_id for share;
  if uni_social_private.access_for(actor_id) <> 'eligible' then
    raise insufficient_privilege using message = 'Social access is unavailable';
  end if;
  if meal_id is not null and kitchen_recipe_id is null and shared_recipe_id is not null and not exists (
    select 1 from public.social_recipes r where r.id = shared_recipe_id and uni_social_private.eligible_profile(r.profile_id)
  ) then
    raise foreign_key_violation using message = 'Shared recipe is unavailable';
  end if;
  return uni_social_private.publish_social_meal(actor_id, meal_id, shared_recipe_id, kitchen_recipe_id,
    meal_caption, photo_aspect_ratio, confirmed_recipe);
end;
$$;

revoke all on function public.social_meal_recipe_preview(uuid, uuid),
  public.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb) from public, anon, authenticated, service_role;
grant execute on function public.social_meal_recipe_preview(uuid, uuid),
  public.publish_social_meal(uuid, uuid, uuid, uuid, text, real, jsonb) to service_role;
