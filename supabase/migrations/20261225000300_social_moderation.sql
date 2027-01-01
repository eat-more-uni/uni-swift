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
    and (uni_social_private.subject_denied('meal', m.id) or uni_social_private.subject_denied('recipe', m.recipe_id)
      or uni_social_private.subject_denied('profile', m.profile_id)));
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

create trigger social_meals_filter_insert after insert on public.social_meals
  for each row execute function uni_social_private.filter_meal();
create trigger social_meals_filter_update after update of caption on public.social_meals
  for each row when (old.caption is distinct from new.caption) execute function uni_social_private.filter_meal();
create trigger social_recipes_filter_insert after insert on public.social_recipes
  for each row execute function uni_social_private.filter_recipe();
create trigger social_recipes_filter_update after update of title, ingredients, instructions on public.social_recipes
  for each row when (old.title is distinct from new.title or old.ingredients is distinct from new.ingredients
    or old.instructions is distinct from new.instructions) execute function uni_social_private.filter_recipe();
create trigger social_profiles_filter_insert after insert on public.social_profiles
  for each row execute function uni_social_private.filter_profile();
create trigger social_profiles_filter_update after update of handle, display_name on public.social_profiles
  for each row when (old.handle is distinct from new.handle or old.display_name is distinct from new.display_name)
  execute function uni_social_private.filter_profile();

create policy moderation_meals_read on public.social_meals as restrictive for select to authenticated
  using (not uni_social_private.subject_denied('meal', id) and not uni_social_private.subject_denied('recipe', recipe_id)
    and not uni_social_private.subject_denied('profile', profile_id));
create policy moderation_recipes_read on public.social_recipes as restrictive for select to authenticated
  using (not uni_social_private.subject_denied('recipe', id) and not uni_social_private.subject_denied('profile', profile_id));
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

create or replace function uni_social_private.tagged_import_readable(shared_recipe_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_meals m
    join public.social_recipes s on s.id = m.recipe_id and not s.is_public
    join public.recipes r on r.id = s.source_recipe_id and uni_social_private.kitchen_recipe_imported(r)
    where m.recipe_id = shared_recipe_id and uni_social_private.can_read_social(m.profile_id, m.audience)
      and not uni_social_private.subject_denied('meal', m.id));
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
    and not uni_social_private.subject_denied('recipe', m.recipe_id)
    and not uni_social_private.subject_denied('profile', m.profile_id);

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
        or uni_social_private.subject_denied('recipe', source.id)
        or uni_social_private.subject_denied('profile', source.profile_id)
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

create or replace function public.social_feed_page(page_size integer default 20, after_cursor jsonb default null,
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
      and not uni_social_private.subject_denied('profile', m.profile_id)
      and exists (select 1 from public.social_recipes r where r.id = m.recipe_id)
    union all
    select 'recipe', s.id, s.profile_id, s.published_at,
      jsonb_build_object('title', s.title)
    from public.social_recipes s
    where feed_mode <> 'meals' and s.is_public and s.published_at <= boundary
      and not uni_social_private.subject_denied('recipe', s.id)
      and not uni_social_private.subject_denied('profile', s.profile_id)
      and (author_id is null or s.profile_id = author_id)
      and uni_social_private.can_read_social(s.profile_id, 'public')
      and (feed_mode = 'recipes' or not exists (
        select 1 from public.social_meals pm
        where pm.recipe_id = s.id and pm.profile_id = s.profile_id and pm.published_with_recipe
          and uni_social_private.can_read_social(pm.profile_id, pm.audience)
          and not uni_social_private.subject_denied('meal', pm.id)))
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

create or replace function uni_social_private.social_recipe_is_public(shared_recipe_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.social_recipes where id = shared_recipe_id and is_public)
    and not uni_social_private.subject_denied('recipe', shared_recipe_id);
$$;
