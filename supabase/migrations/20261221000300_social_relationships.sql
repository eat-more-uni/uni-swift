create table uni_social_private.relationships (
  low_id uuid not null references public.social_profiles(id) on delete cascade,
  high_id uuid not null references public.social_profiles(id) on delete cascade,
  requester_id uuid,
  request_id uuid,
  accepted boolean not null default false,
  low_blocks boolean not null default false,
  high_blocks boolean not null default false,
  primary key (low_id, high_id),
  check (low_id < high_id),
  check (requester_id in (low_id, high_id)),
  check ((requester_id is null) = (request_id is null)),
  check ((request_id is not null) = (not low_blocks and not high_blocks)),
  check (not accepted or request_id is not null)
);
create index relationships_high_idx on uni_social_private.relationships (high_id, low_id);
create index relationships_pending_sender_idx on uni_social_private.relationships (requester_id)
  where not accepted and request_id is not null;

create table uni_social_private.relationship_rate (
  actor_id uuid not null references public.social_profiles(id) on delete cascade,
  operation text not null check (operation in ('lookup', 'request')),
  attempts timestamptz[] not null default '{}',
  primary key (actor_id, operation)
);

alter table uni_social_private.relationships enable row level security;
alter table uni_social_private.relationship_rate enable row level security;
revoke all on table uni_social_private.relationships, uni_social_private.relationship_rate
  from public, anon, authenticated, service_role;

alter table public.social_meals add column audience text not null default 'public'
  check (audience in ('public', 'friends'));

create function uni_social_private.social_viewer()
returns uuid language sql stable security definer set search_path = '' as $$
  select id from public.social_profiles where user_id = auth.uid()
    and uni_social_private.viewer_is_eligible();
$$;

create function uni_social_private.require_social_viewer()
returns uuid language plpgsql stable set search_path = '' as $$
declare
  viewer uuid := uni_social_private.social_viewer();
begin
  if viewer is null then
    raise insufficient_privilege using message = 'Social access is unavailable';
  end if;
  return viewer;
end;
$$;

create function uni_social_private.can_read_social_as(viewer uuid, author uuid, audience text)
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when audience is null or audience not in ('public', 'friends', 'private') then false
    when not uni_social_private.eligible_profile(viewer) or not uni_social_private.eligible_profile(author) then false
    when viewer = author then true
    when audience = 'private' then false
    else coalesce((select not (r.low_blocks or r.high_blocks) and (audience = 'public' or r.accepted)
      from uni_social_private.relationships r
      where r.low_id = least(viewer, author) and r.high_id = greatest(viewer, author)), audience = 'public')
  end;
$$;

create function uni_social_private.can_read_social(author uuid, audience text)
returns boolean language sql stable security definer set search_path = '' as $$
  select uni_social_private.can_read_social_as(uni_social_private.social_viewer(), author, audience);
$$;

create function uni_social_private.can_read_social_avatar(object_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_profiles p where p.avatar_path = object_name
    and uni_social_private.can_read_social(p.id, 'public'));
$$;

create function uni_social_private.lock_relationship(first_id uuid, second_id uuid)
returns void language sql volatile set search_path = '' as $$
  select pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    'social-relationship:' || least(first_id, second_id)::text || '/' || greatest(first_id, second_id)::text, 0));
$$;

create function uni_social_private.charge_relationship_rate(viewer uuid, kind text, max_attempts integer, lookback interval)
returns void language plpgsql set search_path = '' as $$
declare
  previous timestamptz[];
  recent timestamptz[];
  checked_at timestamptz;
begin
  insert into uni_social_private.relationship_rate as q (actor_id, operation) values (viewer, kind)
    on conflict (actor_id, operation) do update set attempts = q.attempts
    returning attempts into previous;
  checked_at := clock_timestamp();
  recent := array(select t from unnest(previous) as t where t > checked_at - lookback);
  if cardinality(recent) >= max_attempts then
    raise sqlstate 'PT429' using message = 'Try again later';
  end if;
  update uni_social_private.relationship_rate set attempts = array_append(recent, checked_at)
    where actor_id = viewer and operation = kind;
end;
$$;

create function uni_social_private.relationship_state(edge uni_social_private.relationships, viewer uuid)
returns text language sql immutable set search_path = '' as $$
  select case
    when edge.request_id is null then 'none'
    when edge.accepted then 'friends'
    when edge.requester_id = viewer then 'outgoing'
    else 'incoming'
  end;
$$;

create function public.lookup_social_handle(handle_query text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  exact_handle text := lower(btrim(handle_query) collate "C");
  result jsonb;
begin
  perform uni_social_private.charge_relationship_rate(viewer, 'lookup', 30, interval '1 minute');
  if exact_handle is null or exact_handle !~ '^[a-z0-9_]{3,30}$' then
    return null;
  end if;

  select jsonb_build_object('id', p.id, 'handle', p.handle, 'display_name', p.display_name,
      'avatar_path', p.avatar_path, 'state', uni_social_private.relationship_state(r, viewer), 'request_id', r.request_id)
    into result from public.social_profiles p
    left join uni_social_private.relationships r on r.low_id = least(viewer, p.id) and r.high_id = greatest(viewer, p.id)
    where p.handle = exact_handle and uni_social_private.can_read_social_as(viewer, p.id, 'public');
  return result;
end;
$$;

create function public.change_social_relationship(target_profile_id uuid, action text, expected_request_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  low_profile uuid := least(viewer, target_profile_id);
  high_profile uuid := greatest(viewer, target_profile_id);
  viewer_is_low boolean := viewer = low_profile;
  edge uni_social_private.relationships%rowtype;
begin
  if target_profile_id is null or target_profile_id = viewer or action is null
      or action not in ('request', 'cancel', 'accept', 'decline', 'remove', 'block', 'unblock') then
    raise invalid_parameter_value using message = 'Invalid relationship action';
  end if;

  perform uni_social_private.lock_relationship(viewer, target_profile_id);
  if uni_social_private.require_social_viewer() is distinct from viewer then
    raise insufficient_privilege using message = 'Social access is unavailable';
  end if;
  select * into edge from uni_social_private.relationships where low_id = low_profile and high_id = high_profile;

  if action = 'block' then
    if not exists (select 1 from public.social_profiles where id = target_profile_id) then
      raise no_data_found using message = 'Cook is unavailable';
    end if;
    insert into uni_social_private.relationships as r (low_id, high_id, low_blocks, high_blocks)
      values (low_profile, high_profile, viewer_is_low, not viewer_is_low)
      on conflict (low_id, high_id) do update set
        low_blocks = r.low_blocks or excluded.low_blocks, high_blocks = r.high_blocks or excluded.high_blocks,
        request_id = null, requester_id = null, accepted = false;
    return jsonb_build_object('state', 'blocked', 'request_id', null);
  elsif action = 'unblock' then
    if (case when viewer_is_low then edge.low_blocks else edge.high_blocks end) then
      if edge.low_blocks and edge.high_blocks then
        update uni_social_private.relationships set low_blocks = not viewer_is_low, high_blocks = viewer_is_low
          where low_id = low_profile and high_id = high_profile;
      else
        delete from uni_social_private.relationships where low_id = low_profile and high_id = high_profile;
      end if;
    end if;
    return jsonb_build_object('state', 'none', 'request_id', null);
  end if;

  if not uni_social_private.can_read_social_as(viewer, target_profile_id, 'public') then
    raise no_data_found using message = 'Cook is unavailable';
  end if;
  if action = 'request' then
    if edge.request_id is null then
      perform uni_social_private.charge_relationship_rate(viewer, 'request', 10, interval '1 hour');
      if (select count(*) from uni_social_private.relationships r
          where r.requester_id = viewer and not r.accepted and r.request_id is not null) >= 10 then
        raise sqlstate 'PT429' using message = 'Too many pending requests';
      end if;
      insert into uni_social_private.relationships (low_id, high_id, requester_id, request_id)
        values (low_profile, high_profile, viewer, gen_random_uuid()) returning * into edge;
    end if;
  else
    if expected_request_id is null or expected_request_id is distinct from edge.request_id
        or (action = 'cancel' and (edge.accepted or edge.requester_id <> viewer))
        or (action = 'accept' and edge.requester_id = viewer)
        or (action = 'decline' and (edge.accepted or edge.requester_id = viewer))
        or (action = 'remove' and not edge.accepted) then
      raise invalid_parameter_value using message = 'Relationship changed; refresh and try again';
    end if;
    if action = 'accept' then
      if not edge.accepted then
        update uni_social_private.relationships set accepted = true
          where low_id = low_profile and high_id = high_profile returning * into edge;
      end if;
    else
      delete from uni_social_private.relationships where low_id = low_profile and high_id = high_profile;
      return jsonb_build_object('state', 'none', 'request_id', null);
    end if;
  end if;

  return jsonb_build_object('state', uni_social_private.relationship_state(edge, viewer), 'request_id', edge.request_id);
end;
$$;

create function public.list_social_connections(kind text, page_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  result jsonb;
begin
  if kind is null or kind not in ('incoming', 'outgoing', 'friends', 'blocked')
      or page_offset is null or page_offset < 0 then
    raise invalid_parameter_value using message = 'Invalid connection list';
  end if;

  with connections as (
    select case when r.low_id = viewer then r.high_id else r.low_id end as other_id,
      r.request_id, uni_social_private.relationship_state(r, viewer) as state,
      case when r.low_id = viewer then r.low_blocks else r.high_blocks end as blocked_by_viewer
    from uni_social_private.relationships r where viewer in (r.low_id, r.high_id)
  ), visible as (
    select c.other_id, c.state,
      jsonb_build_object('id', p.id, 'handle', p.handle, 'display_name', p.display_name,
        'avatar_path', p.avatar_path, 'state', c.state, 'request_id', c.request_id) as item
    from connections c join public.social_profiles p on p.id = c.other_id
    where c.state <> 'none' and uni_social_private.can_read_social_as(viewer, p.id, 'public')
  ), page as (
    select row_number() over (order by other_id) as ordinal, item from (
      select other_id, item from visible where state = kind
      union all
      select other_id, jsonb_build_object('id', other_id) from connections
        where kind = 'blocked' and blocked_by_viewer
      order by other_id offset page_offset limit 25
    ) p
  )
  select jsonb_build_object(
    'incoming_count', (select count(*) from visible where state = 'incoming'),
    'items', coalesce(jsonb_agg(item order by ordinal) filter (where ordinal <= 24), '[]'::jsonb),
    'next_offset', case when count(*) > 24 then page_offset::bigint + 24 end
  ) into result from page;
  return result;
end;
$$;

revoke all on function uni_social_private.social_viewer(), uni_social_private.require_social_viewer(),
  uni_social_private.can_read_social_as(uuid, uuid, text), uni_social_private.can_read_social(uuid, text),
  uni_social_private.can_read_social_avatar(text), uni_social_private.lock_relationship(uuid, uuid),
  uni_social_private.charge_relationship_rate(uuid, text, integer, interval),
  uni_social_private.relationship_state(uni_social_private.relationships, uuid)
  from public, anon, authenticated, service_role;
grant execute on function uni_social_private.social_viewer(), uni_social_private.can_read_social(uuid, text),
  uni_social_private.can_read_social_avatar(text) to authenticated;

revoke all on function public.lookup_social_handle(text), public.change_social_relationship(uuid, text, uuid),
  public.list_social_connections(text, integer) from public, anon, authenticated, service_role;
grant execute on function public.lookup_social_handle(text), public.change_social_relationship(uuid, text, uuid),
  public.list_social_connections(text, integer) to authenticated;

alter policy social_profiles_member_read on public.social_profiles using (
  uni_social_private.can_read_social(id, 'public') and (
    id = (select uni_social_private.social_viewer()) or uni_social_private.can_read_social(id, 'friends')
    or exists (select 1 from public.social_recipes r where r.profile_id = social_profiles.id)
    or exists (select 1 from public.social_meals m where m.profile_id = social_profiles.id)
  )
);
alter policy social_recipes_member_read on public.social_recipes
  using (uni_social_private.can_read_social(profile_id, 'public'));
alter policy social_meals_member_read on public.social_meals
  using (uni_social_private.can_read_social(profile_id, audience)
    and exists (select 1 from public.social_recipes r where r.id = recipe_id));
alter policy social_bookmarks_owner_read on public.social_bookmarks
  using (user_id = (select auth.uid()) and exists (select 1 from public.social_recipes r where r.id = recipe_id));
alter policy social_avatar_photo_read on storage.objects
  using (bucket_id = 'social-avatars'
    and storage.operation() in ('storage.object.get_authenticated', 'object.get_authenticated')
    and uni_social_private.can_read_social_avatar(name));

create or replace function public.publish_social_meal(actor_id uuid, meal_id uuid, shared_recipe_id uuid, kitchen_recipe_id uuid,
  meal_caption text, photo_aspect_ratio real, confirmed_recipe jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid;
  author uuid;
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
    if not uni_social_private.can_read_social_as(viewer, author, 'public') then
      raise foreign_key_violation using message = 'Shared recipe is unavailable';
    end if;
  end if;
  return uni_social_private.publish_social_meal(actor_id, meal_id, shared_recipe_id, kitchen_recipe_id,
    meal_caption, photo_aspect_ratio, confirmed_recipe);
end;
$$;
