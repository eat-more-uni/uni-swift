begin;
select no_plan();

create function pg_temp.ij_user(n integer) returns uuid language sql immutable as $$
  select ('1a000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.ij_viewer(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub', pg_temp.ij_user(n)::text, true);
$$;

create temp table ij_jobs (name text primary key, job jsonb);
grant all on ij_jobs to public;
create function pg_temp.ij_id(n text) returns uuid language sql stable as $$
  select (job->>'id')::uuid from ij_jobs where name = n;
$$;

insert into auth.users (id, email)
  select pg_temp.ij_user(n), 'ij-' || n || '@example.invalid' from generate_series(1, 2) n;
insert into public.recipes (id, user_id, title) values
  ('1a100000-0000-0000-0000-000000000001', pg_temp.ij_user(1), 'IJ saved draft'),
  ('1a100000-0000-0000-0000-000000000002', pg_temp.ij_user(2), 'IJ other cook draft');

set local role anon;
select throws_ok($$select public.import_job_submit('k', 'share')$$, '42501', null, 'anon cannot submit');
select throws_ok($$select public.import_jobs_list()$$, '42501', null, 'anon cannot list');
reset role;

set local role authenticated;
select throws_ok('select id from uni_import_private.import_jobs', '42501', null, 'authenticated cannot read the table');
select throws_ok($$select public.import_job_claim('1a200000-0000-0000-0000-000000000000')$$, '42501', null, 'authenticated cannot run worker transitions');
select throws_ok($$select public.import_jobs_expire()$$, '42501', null, 'authenticated cannot run the expiry sweep');
reset role;

set local role authenticated;
select pg_temp.ij_viewer(1);
insert into ij_jobs select 'first', public.import_job_submit('share-1', 'share');
select is((select job->>'state' from ij_jobs where name = 'first'), 'queued', 'a submission is accepted as queued');
select is((select public.import_job_submit('share-1', 'share')->>'id'), (select job->>'id' from ij_jobs where name = 'first'),
  'the same key returns the same job');
select is((select count(*) from public.import_jobs_list()), 1::bigint, 'a repeated key does not create a second job');
select throws_ok($$select public.import_job_submit('share-1', 'url')$$, '22023', null,
  'a key reused for a different import is rejected');
select throws_ok($$select public.import_job_submit('', 'share')$$, '23514', null, 'empty keys are rejected');
select throws_ok($$select public.import_job_submit('bad-kind', 'video')$$, '23514', null, 'unknown source kinds are rejected');
reset role;

set local role authenticated;
select pg_temp.ij_viewer(2);
insert into ij_jobs select 'other', public.import_job_submit('share-1', 'share');
select isnt((select job->>'id' from ij_jobs where name = 'other'), (select job->>'id' from ij_jobs where name = 'first'),
  'the same key under another account is a different job');
select is((select public.import_job_get(pg_temp.ij_id('first'))), null::jsonb,
  'another account cannot read the job');
select is((select public.import_job_cancel(pg_temp.ij_id('first'))), null::jsonb,
  'another account cannot cancel the job');
select is((select public.import_job_save(pg_temp.ij_id('first'),
  '1a100000-0000-0000-0000-000000000002')), null::jsonb, 'another account cannot save the job');
select is((select count(*) from public.import_jobs_list()), 1::bigint, 'the list shows only the caller''s jobs');
reset role;

select is((select state from uni_import_private.import_jobs where id = pg_temp.ij_id('first')),
  'queued', 'foreign cancel and save left the job untouched');

set local role service_role;
select throws_ok($$select public.import_job_complete(pg_temp.ij_id('first'), '{"recipe": {}}'::jsonb)$$,
  '23514', null, 'a queued job cannot jump to ready');
select is((select public.import_job_claim(pg_temp.ij_id('first'))->>'state'), 'running', 'a worker claims a queued job');
select is((select public.import_job_claim(pg_temp.ij_id('first'))->>'state'), 'running', 'a repeated claim is harmless');
select throws_ok($$select public.import_job_complete(pg_temp.ij_id('first'),
  '{"recipe": {}, "caption": "raw caption text"}'::jsonb)$$, '23514', null, 'raw evidence keys cannot be stored in a result');
select throws_ok($$select public.import_job_complete(pg_temp.ij_id('first'), '[]'::jsonb)$$,
  '23514', null, 'a result must be an object');
select is((select public.import_job_requeue(pg_temp.ij_id('first'))->>'state'), 'queued', 'a running job can be requeued for retry');
select is((select public.import_job_claim(pg_temp.ij_id('first'))->>'state'), 'running', 'a requeued job can be claimed again');
insert into ij_jobs select 'ready', public.import_job_complete(pg_temp.ij_id('first'),
    '{"recipe": {"title": "Soup"}, "sources": [{"id": "caption"}], "warnings": [], "coverage": "full"}'::jsonb);
select is((select job->>'state' from ij_jobs where name = 'ready'), 'ready', 'a running job becomes ready with a result');
select is((select (job->>'expires_at')::timestamptz - (job->>'ready_at')::timestamptz from ij_jobs where name = 'ready'), interval '7 days',
  'an unsaved result expires seven days after it is ready');
select is((select job->>'state' from (select public.import_job_complete(pg_temp.ij_id('first'),
  '{"recipe": {"title": "Changed"}}'::jsonb) as job) late), 'ready', 'a duplicate completion keeps the first result');
select is((select job #>> '{result,recipe,title}' from (select public.import_job_complete(pg_temp.ij_id('first'),
  '{"recipe": {"title": "Changed"}}'::jsonb) as job) late), 'Soup', 'a duplicate completion does not overwrite');
select is((select public.import_job_fail(pg_temp.ij_id('first'), 'late')->>'state'), 'ready',
  'a late failure cannot undo a ready result');
reset role;

set local role authenticated;
select pg_temp.ij_viewer(1);
select is((select public.import_job_get(pg_temp.ij_id('first')) #>> '{result,recipe,title}'), 'Soup',
  'the owner reads the ready result');
select throws_ok($$select public.import_job_save(pg_temp.ij_id('first'), '1a100000-0000-0000-0000-000000000002')$$,
  '42501', null, 'a job cannot be saved as another account''s recipe');
insert into ij_jobs select 'saved', public.import_job_save(pg_temp.ij_id('first'), '1a100000-0000-0000-0000-000000000001');
select is((select job->>'state' from ij_jobs where name = 'saved'), 'saved', 'an explicit save marks the job saved');
select is((select job->'result' from ij_jobs where name = 'saved'), 'null'::jsonb, 'a saved job keeps no result payload');
select is((select public.import_job_save(pg_temp.ij_id('first'), '1a100000-0000-0000-0000-000000000001')->>'saved_at'),
  (select job->>'saved_at' from ij_jobs where name = 'saved'), 'repeating the same save changes nothing');
select throws_ok($$select public.import_job_cancel(pg_temp.ij_id('first'))$$, '23514', null,
  'a saved job cannot be cancelled');
reset role;

update uni_import_private.import_jobs
  set ready_at = ready_at - interval '8 days', expires_at = expires_at - interval '8 days'
  where id = pg_temp.ij_id('first');
select is((select state from uni_import_private.import_jobs where id = pg_temp.ij_id('first')), 'saved',
  'a saved import outlives the seven-day window');
select ok(exists (select 1 from public.recipes where id = '1a100000-0000-0000-0000-000000000001'),
  'the saved recipe persists after the window');

set local role authenticated;
select pg_temp.ij_viewer(1);
insert into ij_jobs select 'second', public.import_job_submit('share-2', 'url');
reset role;
set local role service_role;
select is((select public.import_job_claim(pg_temp.ij_id('second'))->>'state'), 'running', 'second job claimed');
select is((select public.import_job_complete(pg_temp.ij_id('second'), '{"recipe": {"title": "Pasta"}}'::jsonb)->>'state'), 'ready', 'second job ready');
reset role;
update uni_import_private.import_jobs
  set ready_at = ready_at - interval '6 days', expires_at = expires_at - interval '6 days'
  where id = pg_temp.ij_id('second');

set local role authenticated;
select pg_temp.ij_viewer(1);
select is((select public.import_job_get(pg_temp.ij_id('second'))->>'state'), 'ready',
  'a result is still readable inside the window');
reset role;
update uni_import_private.import_jobs
  set ready_at = ready_at - interval '2 days', expires_at = expires_at - interval '2 days'
  where id = pg_temp.ij_id('second');

set local role authenticated;
select pg_temp.ij_viewer(1);
select throws_ok($$select public.import_job_save(pg_temp.ij_id('second'), '1a100000-0000-0000-0000-000000000001')$$,
  '23514', null, 'an expired result cannot be saved');
select is((select public.import_job_get(pg_temp.ij_id('second'))->>'state'), 'expired', 'the read reports expiry');
select is((select public.import_job_get(pg_temp.ij_id('second'))->'result'), 'null'::jsonb, 'an expired job exposes no result');
select is((select public.import_job_cancel(pg_temp.ij_id('second'))->>'state'), 'expired', 'cancelling an expired job does not change it');
select throws_ok($$select public.import_job_save(pg_temp.ij_id('second'), '1a100000-0000-0000-0000-000000000001')$$,
  '23514', null, 'an expired job stays unsavable');
reset role;
select is((select result from uni_import_private.import_jobs where id = pg_temp.ij_id('second')), null::jsonb,
  'expiry removes the stored result');

set local role authenticated;
select pg_temp.ij_viewer(1);
insert into ij_jobs select 'third', public.import_job_submit('share-3', 'text');
reset role;
set local role service_role;
select is((select public.import_job_claim(pg_temp.ij_id('third'))->>'state'), 'running', 'third job claimed');
reset role;
set local role authenticated;
select pg_temp.ij_viewer(1);
select is((select public.import_job_cancel(pg_temp.ij_id('third'))->>'state'), 'cancelled', 'a running job can be cancelled');
select is((select public.import_job_cancel(pg_temp.ij_id('third'))->>'state'), 'cancelled', 'cancelling twice is harmless');
reset role;
set local role service_role;
select is((select public.import_job_complete(pg_temp.ij_id('third'), '{"recipe": {"title": "Late"}}'::jsonb)->>'state'),
  'cancelled', 'a late result after cancel is suppressed');
select is((select public.import_job_fail(pg_temp.ij_id('third'), 'late')->>'state'), 'cancelled',
  'a late failure after cancel is ignored');
reset role;
select is((select result from uni_import_private.import_jobs where id = pg_temp.ij_id('third')), null::jsonb,
  'a cancelled job stores no result');
set local role authenticated;
select pg_temp.ij_viewer(1);
select throws_ok($$select public.import_job_save(pg_temp.ij_id('third'), '1a100000-0000-0000-0000-000000000001')$$,
  '23514', null, 'a cancelled job cannot be saved');
reset role;

select throws_ok($$update uni_import_private.import_jobs set state = 'running'
  where id = pg_temp.ij_id('third')$$, '23514', null, 'a cancelled job cannot be revived');
select throws_ok($$update uni_import_private.import_jobs set state = 'queued'
  where id = pg_temp.ij_id('first')$$, '23514', null, 'a saved job cannot be requeued');
select throws_ok($$update uni_import_private.import_jobs set user_id = pg_temp.ij_user(2)
  where id = pg_temp.ij_id('first')$$, '23514', null, 'ownership cannot be reassigned');

set local role authenticated;
select pg_temp.ij_viewer(2);
insert into ij_jobs select 'failed', public.import_job_submit('share-4', 'media');
reset role;
set local role service_role;
select is((select public.import_job_fail(pg_temp.ij_id('failed'), 'no_evidence')->>'error_code'), 'no_evidence',
  'a queued job can fail with a code');
select is((select public.import_jobs_expire()), 0, 'the sweep leaves unexpired jobs alone');
reset role;

delete from public.recipes where id = '1a100000-0000-0000-0000-000000000001';
select is((select state from uni_import_private.import_jobs where id = pg_temp.ij_id('first')), 'saved',
  'deleting the saved recipe keeps the job record');

select * from finish();
rollback;
