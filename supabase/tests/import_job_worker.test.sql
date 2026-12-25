begin;
select no_plan();

create function pg_temp.jw_user(n integer) returns uuid language sql immutable as $$
  select ('1b000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.jw_viewer(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub', pg_temp.jw_user(n)::text, true);
$$;
create temp table jw_jobs (name text primary key, job jsonb);
grant all on jw_jobs to public;
create function pg_temp.jw_id(n text) returns uuid language sql stable as $$
  select (job->>'id')::uuid from jw_jobs where name = n;
$$;

insert into auth.users (id, email)
  select pg_temp.jw_user(n), 'jw-' || n || '@example.invalid' from generate_series(1, 2) n;

set local role anon;
select throws_ok($$select public.import_job_submit_url('k', 'share', 'https://example.com')$$, '42501', null, 'anon cannot submit');
reset role;
set local role authenticated;
select throws_ok($$select * from public.import_jobs_lease(1, 60, 3)$$, '42501', null, 'authenticated cannot lease');
select throws_ok($$select * from public.import_job_ready_events()$$, '42501', null, 'authenticated cannot read events');
reset role;

set local role authenticated;
select pg_temp.jw_viewer(1);
insert into jw_jobs select 'a', public.import_job_submit_url('k1', 'share', 'https://www.instagram.com/reel/Cabc123xyz/');
select is((select public.import_job_submit_url('k1', 'share', 'https://www.instagram.com/reel/Cabc123xyz/')->>'id'),
  (select job->>'id' from jw_jobs where name = 'a'), 'a repeated submission returns the same job');
select throws_ok($$select public.import_job_submit_url('k1', 'share', 'https://www.instagram.com/reel/Cother12345/')$$,
  '22023', null, 'the same key for another post is rejected');
select throws_ok($$select public.import_job_submit_url('k2', 'media', 'https://www.instagram.com/reel/Cabc123xyz/')$$,
  '22023', null, 'unsupported source kinds are rejected');
reset role;
select is((select count(*) from uni_import_private.import_job_inputs), 1::bigint, 'a repeated submission stores one input');

set local role service_role;
select is((select count(*) from public.import_jobs_lease(5, 60, 3)), 1::bigint, 'a due job is leased once');
select is((select count(*) from public.import_jobs_lease(5, 60, 3)), 0::bigint, 'a live lease is not leased again');
reset role;
select is((select state from uni_import_private.import_jobs where id = pg_temp.jw_id('a')), 'running', 'leasing runs the job');

update uni_import_private.import_job_inputs set lease_expires_at = now() - interval '1 second' where job_id = pg_temp.jw_id('a');
set local role service_role;
select is((select (l->>'attempt')::integer from public.import_jobs_lease(5, 60, 3) l), 2, 'an expired lease is recovered with a new attempt');
select is((select public.import_job_defer(pg_temp.jw_id('a'), 3600)->>'state'), 'queued', 'a retry returns the job to the queue');
select is((select count(*) from public.import_jobs_lease(5, 60, 3)), 0::bigint, 'a deferred job waits for its delay');
reset role;
update uni_import_private.import_job_inputs set next_attempt_at = now() - interval '1 second' where job_id = pg_temp.jw_id('a');
update uni_import_private.import_job_inputs set attempts = 3 where job_id = pg_temp.jw_id('a');
set local role service_role;
select is((select count(*) from public.import_jobs_lease(5, 60, 3)), 0::bigint, 'an exhausted job is not leased');
reset role;
select is((select error_code from uni_import_private.import_jobs where id = pg_temp.jw_id('a')), 'attempts_exhausted', 'attempt bound fails the job');
select is((select count(*) from uni_import_private.import_job_inputs), 0::bigint, 'a failed job drops its input');

set local role authenticated;
select pg_temp.jw_viewer(1);
insert into jw_jobs select 'b', public.import_job_submit_url('k3', 'url', 'https://www.tiktok.com/@cook/video/1234567890123');
reset role;
set local role service_role;
select is((select count(*) from public.import_jobs_lease(5, 60, 3)), 1::bigint, 'second job leased');
select is((select public.import_job_complete(pg_temp.jw_id('b'), '{"recipe": {"title": "Eggs"}}'::jsonb)->>'state'), 'ready', 'completion makes it ready');
select is((select public.import_job_complete(pg_temp.jw_id('b'), '{"recipe": {"title": "Again"}}'::jsonb)->'result'->'recipe'->>'title'),
  'Eggs', 'a second completion keeps the first result');
select is((select count(*) from public.import_job_ready_events()), 1::bigint, 'one ready event is published');
select is((select public.import_job_event_delivered(pg_temp.jw_id('b'))), true, 'the event is marked delivered');
select is((select public.import_job_event_delivered(pg_temp.jw_id('b'))), false, 'delivery is recorded once');
select is((select count(*) from public.import_job_ready_events()), 0::bigint, 'a delivered event is not published again');
reset role;
select is((select count(*) from uni_import_private.import_job_inputs), 0::bigint, 'a ready job drops its input');

set local role authenticated;
select pg_temp.jw_viewer(1);
insert into jw_jobs select 'c', public.import_job_submit_url('k4', 'share', 'https://www.instagram.com/reel/Ccancel1234/');
reset role;
set local role service_role;
select is((select count(*) from public.import_jobs_lease(5, 60, 3)), 1::bigint, 'third job leased');
reset role;
set local role authenticated;
select pg_temp.jw_viewer(1);
select is((select public.import_job_cancel(pg_temp.jw_id('c'))->>'state'), 'cancelled', 'cancel while running');
reset role;
set local role service_role;
select is((select public.import_job_complete(pg_temp.jw_id('c'), '{"recipe": {"title": "Late"}}'::jsonb)->>'state'), 'cancelled', 'a late result is suppressed');
select is((select count(*) from public.import_job_ready_events()), 0::bigint, 'a cancelled job publishes no ready event');
reset role;

set local role authenticated;
select pg_temp.jw_viewer(2);
select is((select public.import_job_get(pg_temp.jw_id('b'))), null::jsonb, 'another account cannot read the job');
reset role;

select * from finish();
rollback;
