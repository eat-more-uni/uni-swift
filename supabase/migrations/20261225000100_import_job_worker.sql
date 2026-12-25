create table uni_import_private.import_job_inputs (
  job_id uuid primary key references uni_import_private.import_jobs(id) on delete cascade,
  source_url text not null check (char_length(source_url) between 1 and 2048),
  attempts integer not null default 0 check (attempts >= 0),
  next_attempt_at timestamptz not null default now(),
  lease_expires_at timestamptz
);
alter table uni_import_private.import_job_inputs enable row level security;
revoke all on table uni_import_private.import_job_inputs from public, anon, authenticated, service_role;

create table uni_import_private.import_job_events (
  job_id uuid primary key references uni_import_private.import_jobs(id) on delete cascade,
  kind text not null check (kind = 'ready'),
  created_at timestamptz not null default now(),
  delivered_at timestamptz
);
create index import_job_events_pending_idx on uni_import_private.import_job_events (created_at) where delivered_at is null;
alter table uni_import_private.import_job_events enable row level security;
revoke all on table uni_import_private.import_job_events from public, anon, authenticated, service_role;

create function uni_import_private.drop_finished_input()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.state not in ('queued', 'running') then
    delete from uni_import_private.import_job_inputs where job_id = new.id;
  end if;
  return new;
end;
$$;
create trigger import_jobs_drop_finished_input after update of state on uni_import_private.import_jobs
  for each row execute function uni_import_private.drop_finished_input();

create function public.import_job_submit_url(p_idempotency_key text, p_source_kind text, p_source_url text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  uid uuid := uni_import_private.viewer();
  j uni_import_private.import_jobs;
  stored text;
begin
  if p_source_kind not in ('share', 'url') then
    raise exception 'unsupported import source' using errcode = '22023';
  end if;
  if p_source_url is null or char_length(p_source_url) not between 1 and 2048 then
    raise exception 'invalid import source url' using errcode = '22023';
  end if;
  insert into uni_import_private.import_jobs (user_id, idempotency_key, source_kind)
  values (uid, p_idempotency_key, p_source_kind)
  on conflict (user_id, idempotency_key) do nothing
  returning * into j;
  if j.id is null then
    select * into j from uni_import_private.import_jobs
    where user_id = uid and idempotency_key = p_idempotency_key;
    select source_url into stored from uni_import_private.import_job_inputs where job_id = j.id;
    if j.source_kind <> p_source_kind or (stored is not null and stored <> p_source_url) then
      raise exception 'idempotency key already used for a different import' using errcode = '22023';
    end if;
  else
    insert into uni_import_private.import_job_inputs (job_id, source_url) values (j.id, p_source_url);
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_jobs_lease(p_limit integer, p_lease_seconds integer, p_max_attempts integer)
returns setof jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  due record;
  j uni_import_private.import_jobs;
  input uni_import_private.import_job_inputs;
begin
  for due in
    select i.job_id
    from uni_import_private.import_job_inputs i
    join uni_import_private.import_jobs jobs on jobs.id = i.job_id
    where (jobs.state = 'queued' and i.next_attempt_at <= now())
       or (jobs.state = 'running' and i.lease_expires_at <= now())
    order by i.next_attempt_at, jobs.created_at
    limit greatest(1, least(coalesce(p_limit, 1), 10))
    for update of i skip locked
  loop
    select * into j from uni_import_private.import_jobs where id = due.job_id for update;
    select * into input from uni_import_private.import_job_inputs where job_id = due.job_id;
    if j.id is null or input.job_id is null or j.state not in ('queued', 'running') then
      continue;
    end if;
    if input.attempts >= greatest(1, coalesce(p_max_attempts, 3)) then
      update uni_import_private.import_jobs set state = 'failed', error_code = 'attempts_exhausted'
      where id = j.id;
      continue;
    end if;
    if j.state = 'queued' then
      update uni_import_private.import_jobs set state = 'running' where id = j.id returning * into j;
    end if;
    update uni_import_private.import_job_inputs
    set attempts = attempts + 1,
        lease_expires_at = now() + make_interval(secs => greatest(1, coalesce(p_lease_seconds, 120)))
    where job_id = j.id returning * into input;
    return next jsonb_build_object(
      'job', uni_import_private.job_json(j),
      'user_id', j.user_id,
      'source_url', input.source_url,
      'attempt', input.attempts
    );
  end loop;
end;
$$;

create function public.import_job_defer(p_id uuid, p_delay_seconds integer)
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
    update uni_import_private.import_job_inputs
    set next_attempt_at = now() + make_interval(secs => greatest(0, coalesce(p_delay_seconds, 0))),
        lease_expires_at = null
    where job_id = j.id;
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create or replace function public.import_job_complete(p_id uuid, p_result jsonb)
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
    insert into uni_import_private.import_job_events (job_id, kind) values (j.id, 'ready')
    on conflict (job_id) do nothing;
  elsif j.state not in ('cancelled', 'expired', 'ready', 'saved') then
    raise exception 'import job cannot complete from %', j.state using errcode = '23514';
  end if;
  return uni_import_private.job_json(j);
end;
$$;

create function public.import_job_ready_events(p_limit integer default 50)
returns setof jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('job_id', e.job_id, 'user_id', j.user_id, 'kind', e.kind, 'created_at', e.created_at)
  from uni_import_private.import_job_events e
  join uni_import_private.import_jobs j on j.id = e.job_id
  where e.delivered_at is null and j.state = 'ready'
  order by e.created_at, e.job_id
  limit greatest(1, least(coalesce(p_limit, 50), 100));
$$;

create function public.import_job_event_delivered(p_job_id uuid)
returns boolean language sql volatile security definer set search_path = '' as $$
  with marked as (
    update uni_import_private.import_job_events set delivered_at = now()
    where job_id = p_job_id and delivered_at is null
    returning 1
  )
  select exists (select 1 from marked);
$$;

revoke all on function
  uni_import_private.drop_finished_input(),
  public.import_job_submit_url(text, text, text),
  public.import_jobs_lease(integer, integer, integer),
  public.import_job_defer(uuid, integer),
  public.import_job_complete(uuid, jsonb),
  public.import_job_ready_events(integer),
  public.import_job_event_delivered(uuid)
  from public, anon, authenticated, service_role;

grant execute on function public.import_job_submit_url(text, text, text) to authenticated;
grant execute on function
  public.import_jobs_lease(integer, integer, integer),
  public.import_job_defer(uuid, integer),
  public.import_job_complete(uuid, jsonb),
  public.import_job_ready_events(integer),
  public.import_job_event_delivered(uuid)
  to service_role;
