create function public.social_feed_page(page_size integer default 20, after_cursor jsonb default null,
  author_id uuid default null, feed_mode text default 'feed')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  boundary timestamptz;
  cursor_tier integer;
  cursor_time timestamptz;
  cursor_kind text;
  cursor_id uuid;
  result jsonb;
begin
  if page_size is null or page_size not between 1 and 50
      or feed_mode is null or feed_mode not in ('feed', 'meals', 'recipes', 'shelf') then
    raise invalid_parameter_value using message = 'Invalid feed page';
  end if;

  if after_cursor = 'null'::jsonb then
    after_cursor := null;
  end if;

  if after_cursor is null then
    boundary := clock_timestamp();
  else
    begin
      boundary := (after_cursor->>'as_of')::timestamptz;
      cursor_tier := (after_cursor->>'tier')::integer;
      cursor_time := (after_cursor->>'t')::timestamptz;
      cursor_kind := after_cursor->>'kind';
      cursor_id := (after_cursor->>'id')::uuid;
    exception when others then
      raise invalid_parameter_value using message = 'Invalid feed cursor';
    end;
    if boundary is null or cursor_tier is null or cursor_tier not in (0, 1) or cursor_time is null
        or cursor_kind is null or cursor_kind not in ('meal', 'recipe') or cursor_id is null then
      raise invalid_parameter_value using message = 'Invalid feed cursor';
    end if;
  end if;

  with candidates as (
    select 'meal'::text as kind, m.id, m.profile_id, m.posted_at as event_at,
      jsonb_build_object('caption', m.caption, 'photo_path', m.photo_path, 'photo_ratio', m.photo_ratio,
        'audience', m.audience,
        'recipe', jsonb_build_object('state', v.state, 'id', v.recipe_id, 'title', v.title)) as detail
    from public.social_meals m
    join public.social_meal_recipes v on v.meal_id = m.id
    where feed_mode not in ('recipes', 'shelf') and m.posted_at <= boundary
      and (author_id is null or m.profile_id = author_id)
      and exists (select 1 from public.social_recipes r where r.id = m.recipe_id)
    union all
    select 'recipe', s.id, s.profile_id, s.published_at,
      jsonb_build_object('title', s.title)
    from public.social_recipes s
    where feed_mode <> 'meals' and s.is_public and s.published_at <= boundary
      and (author_id is null or s.profile_id = author_id)
      and uni_social_private.can_read_social(s.profile_id, 'public')
      and (feed_mode = 'recipes' or not exists (
        select 1 from public.social_meals pm
        where pm.recipe_id = s.id and pm.profile_id = s.profile_id and pm.published_with_recipe
          and uni_social_private.can_read_social(pm.profile_id, pm.audience)))
  ), tiered as (
    select c.*, case when c.profile_id = viewer or exists (
        select 1 from uni_social_private.relationships r
        where r.low_id = least(viewer, c.profile_id) and r.high_id = greatest(viewer, c.profile_id)
          and r.accepted and not (r.low_blocks or r.high_blocks)) then 0 else 1 end as tier
    from candidates c
  ), page as (
    select t.*, row_number() over (order by t.tier, t.event_at desc, t.kind, t.id desc) as ordinal
    from tiered t
    where (feed_mode <> 'shelf' or t.tier = 1)
      and (after_cursor is null
        or t.tier > cursor_tier
        or (t.tier = cursor_tier and (t.event_at < cursor_time
          or (t.event_at = cursor_time and (t.kind > cursor_kind
            or (t.kind = cursor_kind and t.id < cursor_id))))))
    order by t.tier, t.event_at desc, t.kind, t.id desc
    limit page_size + 1
  )
  select jsonb_build_object(
    'as_of', boundary,
    'items', coalesce(jsonb_agg(
      jsonb_build_object('kind', p.kind, 'id', p.id, 'profile_id', p.profile_id, 'event_at', p.event_at,
        'tier', case p.tier when 0 then 'friends' else 'public' end) || p.detail
      order by p.ordinal) filter (where p.ordinal <= page_size), '[]'::jsonb),
    'next_cursor', (select jsonb_build_object('as_of', boundary, 'tier', l.tier, 't', l.event_at,
        'kind', l.kind, 'id', l.id)
      from page l where l.ordinal = page_size and exists (select 1 from page x where x.ordinal = page_size + 1))
  ) into result from page p;
  return result;
end;
$$;

revoke all on function public.social_feed_page(integer, jsonb, uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.social_feed_page(integer, jsonb, uuid, text) to authenticated;
