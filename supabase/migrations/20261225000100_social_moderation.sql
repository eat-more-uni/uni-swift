create table uni_social_private.moderators (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create table uni_social_private.filter_terms (
  term text primary key check (term = lower(btrim(term)) and length(term) between 2 and 80)
);

create table uni_social_private.moderation_cases (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('hold', 'report')),
  subject_kind text not null check (subject_kind in ('meal', 'recipe', 'profile')),
  subject_id uuid not null,
  revision text not null,
  status text not null default 'open' check (status in ('open', 'dismissed', 'cleared', 'removed')),
  reason text not null check (reason in ('filter', 'objectionable', 'spam', 'harassment', 'credit_or_ownership', 'other')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references auth.users(id) on delete set null,
  decision_note text check (length(decision_note) <= 500),
  check (kind = 'hold' or status <> 'cleared'),
  check (kind = 'report' or status <> 'dismissed'),
  check ((status = 'open') = (decided_at is null))
);
create unique index moderation_open_hold on uni_social_private.moderation_cases (subject_kind, subject_id)
  where kind = 'hold' and status = 'open';
create unique index moderation_open_report on uni_social_private.moderation_cases (subject_kind, subject_id, revision)
  where kind = 'report' and status = 'open';
create index moderation_denied on uni_social_private.moderation_cases (subject_kind, subject_id)
  where status = 'removed' or (kind = 'hold' and status = 'open');

create table uni_social_private.moderation_reports (
  case_id uuid not null references uni_social_private.moderation_cases(id) on delete cascade,
  reporter_id uuid not null references public.social_profiles(id) on delete cascade,
  reason text not null check (reason in ('objectionable', 'spam', 'harassment', 'credit_or_ownership', 'other')),
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  primary key (case_id, reporter_id)
);

alter table uni_social_private.moderators enable row level security;
alter table uni_social_private.filter_terms enable row level security;
alter table uni_social_private.moderation_cases enable row level security;
alter table uni_social_private.moderation_reports enable row level security;
revoke all on table uni_social_private.moderators, uni_social_private.filter_terms,
  uni_social_private.moderation_cases, uni_social_private.moderation_reports
  from public, anon, authenticated, service_role;

create function uni_social_private.subject_revision(kind text, subject uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case kind
    when 'meal' then (select md5(coalesce(m.caption, '') || '|' || m.photo_path) from public.social_meals m where m.id = subject)
    when 'recipe' then (select md5(r.title || '|' || array_to_string(r.ingredients, E'\n') || '|' || array_to_string(r.instructions, E'\n'))
      from public.social_recipes r where r.id = subject)
    when 'profile' then (select md5(p.handle || '|' || p.display_name || '|' || coalesce(p.avatar_path, '')) from public.social_profiles p where p.id = subject)
  end;
$$;

create function uni_social_private.subject_denied(target_kind text, target_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select target_id is not null and exists (select 1 from uni_social_private.moderation_cases c
    where c.subject_kind = target_kind and c.subject_id = target_id
      and (c.status = 'removed' or (c.kind = 'hold' and c.status = 'open')));
$$;

create function uni_social_private.avatar_denied(object_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_profiles p where p.avatar_path = object_name
    and uni_social_private.subject_denied('profile', p.id));
$$;

create function uni_social_private.meal_photo_denied(object_name text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_meals m where m.photo_path = object_name
    and (uni_social_private.subject_denied('meal', m.id) or uni_social_private.subject_denied('recipe', m.recipe_id)));
$$;

create function uni_social_private.text_filtered(content text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from uni_social_private.filter_terms t where position(t.term in lower(content)) > 0);
$$;

create function uni_social_private.hold_if_filtered(kind text, subject uuid, content text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if uni_social_private.text_filtered(content) and not uni_social_private.subject_denied(kind, subject) then
    insert into uni_social_private.moderation_cases (kind, subject_kind, subject_id, revision, reason)
      values ('hold', kind, subject, uni_social_private.subject_revision(kind, subject), 'filter')
      on conflict do nothing;
  end if;
end;
$$;

create function uni_social_private.filter_meal() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform uni_social_private.hold_if_filtered('meal', new.id, coalesce(new.caption, ''));
  return null;
end;
$$;

create function uni_social_private.filter_recipe() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform uni_social_private.hold_if_filtered('recipe', new.id,
    new.title || E'\n' || array_to_string(new.ingredients, E'\n') || E'\n' || array_to_string(new.instructions, E'\n'));
  return null;
end;
$$;

create function uni_social_private.filter_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform uni_social_private.hold_if_filtered('profile', new.id, new.handle || E'\n' || new.display_name);
  return null;
end;
$$;

create trigger social_meals_filter after insert or update of caption on public.social_meals
  for each row execute function uni_social_private.filter_meal();
create trigger social_recipes_filter after insert or update of title, ingredients, instructions on public.social_recipes
  for each row execute function uni_social_private.filter_recipe();
create trigger social_profiles_filter after insert or update of handle, display_name on public.social_profiles
  for each row execute function uni_social_private.filter_profile();

create policy moderation_meals_read on public.social_meals as restrictive for select to authenticated
  using (not uni_social_private.subject_denied('meal', id) and not uni_social_private.subject_denied('recipe', recipe_id));
create policy moderation_recipes_read on public.social_recipes as restrictive for select to authenticated
  using (not uni_social_private.subject_denied('recipe', id));
create policy moderation_profiles_read on public.social_profiles as restrictive for select to authenticated
  using (not uni_social_private.subject_denied('profile', id));
create policy moderation_meal_photo_read on storage.objects as restrictive for select to authenticated
  using (bucket_id <> 'social-meals' or not uni_social_private.meal_photo_denied(name));
create policy moderation_avatar_read on storage.objects as restrictive for select to authenticated
  using (bucket_id <> 'social-avatars' or not uni_social_private.avatar_denied(name));

create or replace function uni_social_private.can_read_social_as(viewer uuid, author uuid, audience text)
returns boolean language sql stable security definer set search_path = '' as $$
  select case
    when audience is null or audience not in ('public', 'friends', 'private') then false
    when not uni_social_private.eligible_profile(viewer) or not uni_social_private.eligible_profile(author) then false
    when viewer = author then true
    when uni_social_private.subject_denied('profile', author) then false
    when audience = 'private' then false
    else coalesce((select not (r.low_blocks or r.high_blocks) and (audience = 'public' or r.accepted)
      from uni_social_private.relationships r
      where r.low_id = least(viewer, author) and r.high_id = greatest(viewer, author)), audience = 'public')
  end;
$$;

create or replace function public.saved_social_recipes()
returns table (bookmark_id uuid, saved_at timestamptz, recipe_id uuid, title text)
language sql stable security definer set search_path = '' as $$
  select saved.bookmark_id, saved.saved_at, saved.recipe_id, saved.title from (
    select b.bookmark_id, b.saved_at, r.id as recipe_id, r.title
    from public.social_bookmarks b
    left join public.social_recipes r on r.id = b.recipe_id and r.is_public
      and not uni_social_private.subject_denied('recipe', r.id)
      and uni_social_private.can_read_social(r.profile_id, 'public')
    where b.user_id = (select auth.uid())
    union all
    select d.bookmark_id, d.saved_at, null, null
    from uni_social_private.deleted_recipe_bookmarks d where d.user_id = (select auth.uid())
  ) saved where (select uni_social_private.viewer_is_eligible())
  order by saved.saved_at desc, saved.bookmark_id desc;
$$;

create or replace view public.social_meal_recipes with (security_barrier = true) as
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
  where uni_social_private.can_read_social(m.profile_id, m.audience)
    and not uni_social_private.subject_denied('meal', m.id)
    and not uni_social_private.subject_denied('recipe', m.recipe_id);

create function uni_social_private.require_moderator()
returns uuid language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not exists (select 1 from uni_social_private.moderators where user_id = auth.uid()) then
    raise insufficient_privilege using message = 'Moderator access required';
  end if;
  return auth.uid();
end;
$$;

create function uni_social_private.subject_reportable(viewer uuid, kind text, subject uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select case kind
    when 'meal' then exists (select 1 from public.social_meals m
      where m.id = subject and m.profile_id <> viewer and uni_social_private.can_read_social(m.profile_id, m.audience)
        and not uni_social_private.subject_denied('meal', m.id))
    when 'recipe' then exists (select 1 from public.social_recipes s
      where s.id = subject and s.profile_id <> viewer and not uni_social_private.subject_denied('recipe', s.id)
        and ((s.is_public and uni_social_private.can_read_social(s.profile_id, 'public')) or uni_social_private.tagged_import_readable(s.id)))
    when 'profile' then subject <> viewer and uni_social_private.can_read_social(subject, 'public')
      and not uni_social_private.subject_denied('profile', subject)
    else false
  end;
$$;

create function public.report_social_content(target_kind text, target_id uuid, report_reason text, report_note text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  current_revision text;
  found_case uuid;
begin
  if report_reason is null or report_reason not in ('objectionable', 'spam', 'harassment', 'credit_or_ownership', 'other') then
    raise invalid_parameter_value using message = 'Choose a report reason';
  end if;
  if not uni_social_private.subject_reportable(viewer, target_kind, target_id) then
    raise no_data_found using message = 'Content not found';
  end if;
  current_revision := uni_social_private.subject_revision(target_kind, target_id);
  insert into uni_social_private.moderation_cases (kind, subject_kind, subject_id, revision, reason)
    values ('report', target_kind, target_id, current_revision, report_reason)
    on conflict (subject_kind, subject_id, revision) where kind = 'report' and status = 'open' do nothing;
  select c.id into found_case from uni_social_private.moderation_cases c
    where c.kind = 'report' and c.status = 'open' and c.subject_kind = target_kind
      and c.subject_id = target_id and c.revision = current_revision;
  insert into uni_social_private.moderation_reports (case_id, reporter_id, reason, note)
    values (found_case, viewer, report_reason, nullif(btrim(report_note), ''))
    on conflict do nothing;
  return found_case;
end;
$$;

create function public.social_moderation_queue()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform uni_social_private.require_moderator();
  return coalesce((select jsonb_agg(queued order by queued.created_at) from (
    select c.id as case_id, c.kind, c.subject_kind, c.subject_id, c.reason, c.created_at, c.revision as case_revision,
      uni_social_private.subject_revision(c.subject_kind, c.subject_id) as current_revision,
      c.revision is distinct from uni_social_private.subject_revision(c.subject_kind, c.subject_id) as stale,
      (select count(*) from uni_social_private.moderation_reports r where r.case_id = c.id) as report_count,
      (select coalesce(jsonb_agg(distinct r.reason), '[]'::jsonb) from uni_social_private.moderation_reports r where r.case_id = c.id) as report_reasons,
      case c.subject_kind
        when 'meal' then (select m.caption from public.social_meals m where m.id = c.subject_id)
        when 'recipe' then (select s.title from public.social_recipes s where s.id = c.subject_id)
        else (select p.display_name from public.social_profiles p where p.id = c.subject_id)
      end as preview
    from uni_social_private.moderation_cases c where c.status = 'open'
  ) queued), '[]'::jsonb);
end;
$$;

create function public.decide_social_moderation(target_case uuid, decision text, expected_revision text, note text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  moderator uuid := uni_social_private.require_moderator();
  found_case uni_social_private.moderation_cases;
  current_revision text;
  new_status text;
begin
  select * into found_case from uni_social_private.moderation_cases where id = target_case for update;
  if not found then
    raise no_data_found using message = 'Case not found';
  end if;
  if found_case.status <> 'open' then
    raise object_not_in_prerequisite_state using message = 'Case already decided';
  end if;
  new_status := case
    when decision = 'remove' then 'removed'
    when decision = 'dismiss' and found_case.kind = 'report' then 'dismissed'
    when decision = 'clear' and found_case.kind = 'hold' then 'cleared'
  end;
  if new_status is null then
    raise invalid_parameter_value using message = 'Decision does not fit this case';
  end if;
  current_revision := uni_social_private.subject_revision(found_case.subject_kind, found_case.subject_id);
  if expected_revision is distinct from current_revision
    or (decision = 'remove' and found_case.kind = 'report' and found_case.revision is distinct from current_revision) then
    raise serialization_failure using message = 'Content changed since this case was reviewed';
  end if;
  update uni_social_private.moderation_cases c
    set status = new_status, decided_at = now(), decided_by = moderator, decision_note = nullif(btrim(note), '')
    where c.id = target_case;
  return new_status;
end;
$$;

create function public.set_social_suspension(target_profile uuid, suspend boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform uni_social_private.require_moderator();
  update public.social_profiles p set suspended_at = case when suspend then coalesce(p.suspended_at, now()) end
    where p.id = target_profile;
  if not found then
    raise no_data_found using message = 'Profile not found';
  end if;
end;
$$;

create function public.set_social_filter_term(filter_term text, enabled boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform uni_social_private.require_moderator();
  if enabled then
    insert into uni_social_private.filter_terms (term) values (lower(btrim(filter_term))) on conflict do nothing;
  else
    delete from uni_social_private.filter_terms t where t.term = lower(btrim(filter_term));
  end if;
end;
$$;

revoke all on function uni_social_private.subject_revision(text, uuid), uni_social_private.subject_denied(text, uuid),
  uni_social_private.avatar_denied(text), uni_social_private.meal_photo_denied(text), uni_social_private.text_filtered(text),
  uni_social_private.hold_if_filtered(text, uuid, text), uni_social_private.filter_meal(), uni_social_private.filter_recipe(),
  uni_social_private.filter_profile(), uni_social_private.require_moderator(), uni_social_private.subject_reportable(uuid, text, uuid)
  from public, anon, authenticated, service_role;
grant execute on function uni_social_private.subject_denied(text, uuid), uni_social_private.avatar_denied(text),
  uni_social_private.meal_photo_denied(text) to authenticated;
revoke all on function public.report_social_content(text, uuid, text, text), public.social_moderation_queue(),
  public.decide_social_moderation(uuid, text, text, text), public.set_social_suspension(uuid, boolean),
  public.set_social_filter_term(text, boolean) from public, anon, authenticated, service_role;
grant execute on function public.report_social_content(text, uuid, text, text), public.social_moderation_queue(),
  public.decide_social_moderation(uuid, text, text, text), public.set_social_suspension(uuid, boolean),
  public.set_social_filter_term(text, boolean) to authenticated;
