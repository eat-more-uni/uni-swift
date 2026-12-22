create schema if not exists uni_import_private;
revoke all on schema uni_import_private from public, anon, authenticated, service_role;

create table uni_import_private.import_jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  idempotency_key text not null check (char_length(idempotency_key) between 1 and 128),
  source_kind text not null check (source_kind in ('share', 'url', 'text', 'media')),
  state text not null default 'queued'
    check (state in ('queued', 'running', 'ready', 'saved', 'failed', 'cancelled', 'expired')),
  result jsonb check (
    result is null or (
      jsonb_typeof(result) = 'object'
      and result - array['recipe', 'sources', 'warnings', 'coverage'] = '{}'::jsonb
      and pg_column_size(result) <= 262144
    )
  ),
  error_code text check (char_length(error_code) between 1 and 64),
  saved_recipe_id uuid references public.recipes(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  ready_at timestamptz,
  expires_at timestamptz,
  saved_at timestamptz,
  unique (user_id, idempotency_key),
  check ((state = 'ready') = (result is not null)),
  check (state <> 'ready' or (ready_at is not null and expires_at = ready_at + interval '7 days')),
  check (state <> 'saved' or saved_at is not null),
  check (state <> 'failed' or error_code is not null)
);
create index import_jobs_user_recent_idx on uni_import_private.import_jobs (user_id, created_at desc);
create index import_jobs_expiry_idx on uni_import_private.import_jobs (expires_at) where state = 'ready';

alter table uni_import_private.import_jobs enable row level security;
revoke all on table uni_import_private.import_jobs from public, anon, authenticated, service_role;

create function uni_import_private.guard_transition()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.user_id is distinct from old.user_id
    or new.idempotency_key is distinct from old.idempotency_key
    or new.source_kind is distinct from old.source_kind then
    raise exception 'import job identity is immutable' using errcode = '23514';
  end if;
  if new.state is distinct from old.state and not exists (
    select 1 from (values
      ('queued', 'running'), ('queued', 'failed'), ('queued', 'cancelled'),
      ('running', 'queued'), ('running', 'ready'), ('running', 'failed'), ('running', 'cancelled'),
      ('ready', 'saved'), ('ready', 'cancelled'), ('ready', 'expired')
    ) allowed(from_state, to_state)
    where allowed.from_state = old.state and allowed.to_state = new.state
  ) then
    raise exception 'invalid import job transition % -> %', old.state, new.state using errcode = '23514';
  end if;
  new.updated_at = now();
  return new;
end;
$$;
create trigger import_jobs_guard_transition before update on uni_import_private.import_jobs
  for each row execute function uni_import_private.guard_transition();

create function uni_import_private.job_json(j uni_import_private.import_jobs)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', j.id,
    'state', j.state,
    'source_kind', j.source_kind,
    'created_at', j.created_at,
    'updated_at', j.updated_at,
    'ready_at', j.ready_at,
    'expires_at', j.expires_at,
    'saved_at', j.saved_at,
    'saved_recipe_id', j.saved_recipe_id,
    'error_code', j.error_code,
    'result', j.result
  );
$$;

create function uni_import_private.expire_due(p_user uuid default null)
returns integer language sql volatile security definer set search_path = '' as $$
  with expired as (
    update uni_import_private.import_jobs
    set state = 'expired', result = null
    where state = 'ready' and expires_at <= now() and (p_user is null or user_id = p_user)
    returning 1
  )
  select count(*)::integer from expired;
$$;

create function uni_import_private.viewer()
returns uuid language plpgsql stable set search_path = '' as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  return uid;
end;
$$;

create function public.import_job_submit(p_idempotency_key text, p_source_kind text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  uid uuid := uni_import_private.viewer();
  j uni_import_private.import_jobs;
begin
  insert into uni_import_private.import_jobs (user_id, idempotency_key, source_kind)
  values (uid, p_idempotency_key, p_source_kind)
  on conflict (user_id, idempotency_key) do nothing
  returning * into j;
  if j.id is null then
    select * into j from uni_import_private.import_jobs
    where user_id = uid and idempotency_key = p_idempotency_key;
    if j.source_kind <> p_source_kind then
      raise exception 'idempotency key already used for a different import' using errcode = '22023';
    end if;
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_job_get(p_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  uid uuid := uni_import_private.viewer();
  j uni_import_private.import_jobs;
begin
  perform uni_import_private.expire_due(uid);
  select * into j from uni_import_private.import_jobs where id = p_id and user_id = uid;
  return case when j.id is null then null else uni_import_private.job_json(j) end;
end;
$$;

create function public.import_jobs_list(p_limit integer default 50)
returns setof jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  uid uuid := uni_import_private.viewer();
begin
  perform uni_import_private.expire_due(uid);
  return query
    select uni_import_private.job_json(j)
    from uni_import_private.import_jobs j
    where j.user_id = uid
    order by j.created_at desc, j.id
    limit greatest(1, least(coalesce(p_limit, 50), 100));
end;
$$;

create function public.import_job_cancel(p_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  uid uuid := uni_import_private.viewer();
  j uni_import_private.import_jobs;
begin
  perform uni_import_private.expire_due(uid);
  select * into j from uni_import_private.import_jobs where id = p_id and user_id = uid for update;
  if j.id is null then
    return null;
  end if;
  if j.state in ('queued', 'running', 'ready') then
    update uni_import_private.import_jobs set state = 'cancelled', result = null
    where id = j.id returning * into j;
  elsif j.state = 'saved' then
    raise exception 'import job cannot be cancelled from %', j.state using errcode = '23514';
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_job_save(p_id uuid, p_recipe_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  uid uuid := uni_import_private.viewer();
  j uni_import_private.import_jobs;
begin
  perform uni_import_private.expire_due(uid);
  select * into j from uni_import_private.import_jobs where id = p_id and user_id = uid for update;
  if j.id is null then
    return null;
  end if;
  if j.state = 'saved' and j.saved_recipe_id is not distinct from p_recipe_id then
    return uni_import_private.job_json(j);
  end if;
  if j.state <> 'ready' then
    raise exception 'import job cannot be saved from %', j.state using errcode = '23514';
  end if;
  if not exists (select 1 from public.recipes where id = p_recipe_id and user_id = uid) then
    raise exception 'recipe not found' using errcode = '42501';
  end if;
  update uni_import_private.import_jobs
  set state = 'saved', result = null, saved_recipe_id = p_recipe_id, saved_at = now()
  where id = j.id returning * into j;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_job_claim(p_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  j uni_import_private.import_jobs;
begin
  select * into j from uni_import_private.import_jobs where id = p_id for update;
  if j.id is null then
    return null;
  end if;
  if j.state = 'queued' then
    update uni_import_private.import_jobs set state = 'running' where id = j.id returning * into j;
  elsif j.state <> 'running' then
    return uni_import_private.job_json(j);
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_job_requeue(p_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  j uni_import_private.import_jobs;
begin
  select * into j from uni_import_private.import_jobs where id = p_id for update;
  if j.id is null then
    return null;
  end if;
  if j.state = 'running' then
    update uni_import_private.import_jobs set state = 'queued' where id = j.id returning * into j;
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_job_complete(p_id uuid, p_result jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  j uni_import_private.import_jobs;
begin
  select * into j from uni_import_private.import_jobs where id = p_id for update;
  if j.id is null then
    return null;
  end if;
  if j.state = 'running' then
    update uni_import_private.import_jobs
    set state = 'ready', result = p_result, ready_at = now(), expires_at = now() + interval '7 days'
    where id = j.id returning * into j;
  elsif j.state not in ('cancelled', 'expired', 'ready', 'saved') then
    raise exception 'import job cannot complete from %', j.state using errcode = '23514';
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_job_fail(p_id uuid, p_error_code text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  j uni_import_private.import_jobs;
begin
  select * into j from uni_import_private.import_jobs where id = p_id for update;
  if j.id is null then
    return null;
  end if;
  if j.state in ('queued', 'running') then
    update uni_import_private.import_jobs set state = 'failed', error_code = p_error_code
    where id = j.id returning * into j;
  elsif j.state not in ('cancelled', 'expired', 'failed', 'saved', 'ready') then
    raise exception 'import job cannot fail from %', j.state using errcode = '23514';
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_jobs_expire()
returns integer language sql volatile security definer set search_path = '' as $$
  select uni_import_private.expire_due(null);
$$;

revoke all on function
  uni_import_private.guard_transition(),
  uni_import_private.job_json(uni_import_private.import_jobs),
  uni_import_private.expire_due(uuid),
  uni_import_private.viewer(),
  public.import_job_submit(text, text),
  public.import_job_get(uuid),
  public.import_jobs_list(integer),
  public.import_job_cancel(uuid),
  public.import_job_save(uuid, uuid),
  public.import_job_claim(uuid),
  public.import_job_requeue(uuid),
  public.import_job_complete(uuid, jsonb),
  public.import_job_fail(uuid, text),
  public.import_jobs_expire()
  from public, anon, authenticated, service_role;

grant execute on function
  public.import_job_submit(text, text),
  public.import_job_get(uuid),
  public.import_jobs_list(integer),
  public.import_job_cancel(uuid),
  public.import_job_save(uuid, uuid)
  to authenticated;
grant execute on function
  public.import_job_claim(uuid),
  public.import_job_requeue(uuid),
  public.import_job_complete(uuid, jsonb),
  public.import_job_fail(uuid, text),
  public.import_jobs_expire()
  to service_role;
