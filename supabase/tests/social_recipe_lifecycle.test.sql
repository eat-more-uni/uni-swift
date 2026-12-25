begin;
select no_plan();

create function pg_temp.r1_id(n integer) returns uuid language sql immutable as $$
  select ('96c7e81d-c74a-476a-9000-' || lpad(n::text, 12, '0'))::uuid;
$$;

create function pg_temp.r1_payload(title text, n integer, extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('status', 'published', 'title', title,
    'notes', 'Private R1 kitchen note', 'tags', array['Lunch'],
    'ingredients', jsonb_build_array(jsonb_build_object('id', pg_temp.r1_id(n), 'text', ' Grain ')),
    'instructions', jsonb_build_array(jsonb_build_object('id', pg_temp.r1_id(n + 1), 'text', 'Fold.'))) || extra;
$$;

insert into auth.users (id, email) values
  (pg_temp.r1_id(1), 'r1-author@example.invalid'), (pg_temp.r1_id(2), 'r1-saver@example.invalid'),
  (pg_temp.r1_id(3), 'r1-outsider@example.invalid'), (pg_temp.r1_id(4), 'r1-guest@example.invalid');
update uni_social_private.rollout set mode = 'open', rules_version = 1 where singleton;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at)
  select pg_temp.r1_id(n + 10), pg_temp.r1_id(n), 'r1_cook_' || n, 'R1 Cook ' || n, 1, now()
  from generate_series(1, 3) n;
insert into public.recipes (id, user_id, title, status) values (pg_temp.r1_id(21), pg_temp.r1_id(1), 'Existing', 'published');

insert into public.recipes (id, user_id, title, source_name, source_url, status) values
  (pg_temp.r1_id(70), pg_temp.r1_id(1), 'Backfill import', 'r1_cook_1', 'https://www.example.invalid/bf?token=PRIVATE', 'published');
insert into public.recipe_tags (recipe_id, user_id, name) values (pg_temp.r1_id(70), pg_temp.r1_id(1), 'Legacy');
alter table public.social_recipes disable trigger social_recipe_project_metadata;
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions)
  values (pg_temp.r1_id(71), pg_temp.r1_id(11), pg_temp.r1_id(1), pg_temp.r1_id(70), 'Backfill import', array['Grain'], array['Fold.']);
alter table public.social_recipes enable trigger social_recipe_project_metadata;
select results_eq($$select origin, tags, source_name, source_url from public.social_recipes where id = pg_temp.r1_id(71)$$,
  $$values ('original'::text, '{}'::text[], null::text, null::text)$$, 'a pre-existing row starts without projected metadata');
update public.social_recipes set title = title;
select results_eq($$select origin, tags, source_name, source_url from public.social_recipes where id = pg_temp.r1_id(71)$$,
  $$values ('import'::text, array['Legacy'], 'r1_cook_1'::text, 'https://www.example.invalid/bf'::text)$$,
  'the migration backfill projects origin, tags and display-safe credit onto existing rows');
delete from public.social_recipes where id = pg_temp.r1_id(71);

set local role anon;
select throws_ok($$select public.save_kitchen_recipe(null, null, '{}')$$, '42501', null, 'anonymous callers cannot save');
select throws_ok('select * from public.saved_social_recipes()', '42501', null, 'anonymous callers cannot list Saved');
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', pg_temp.r1_id(4)::text, true);
select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r1_payload('Guest', 30))$$,
  'Kitchen remains writable outside social');
select throws_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r1_payload('Guest', 32, '{"social_audience":"public"}'))$$,
  '42501', null, 'public save needs social eligibility');

select set_config('request.jwt.claim.sub', pg_temp.r1_id(1)::text, true);
select is((select recipe_audience_default from public.my_social_profile), 'public', 'first-time preference suggests Public');
select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r1_payload('No explicit audience', 34))$$,
  'a legacy client can save a new finished Kitchen recipe');
select lives_ok($$select public.save_kitchen_recipe(pg_temp.r1_id(21), 1, pg_temp.r1_payload('Existing changed', 36))$$,
  'a legacy edit does not publish an existing recipe');
select is_empty('select id from public.social_recipes', 'the Public preference is not consent to publish');
select throws_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r1_payload('Draft', 38, '{"status":"draft","social_audience":"public"}'))$$,
  '22023', null, 'a draft cannot be published');
select throws_ok($$select public.save_kitchen_recipe(null, null, '{"status":"published","social_audience":"public","title":"No rows"}')$$,
  '23514', null, 'public RPC refuses an incomplete recipe');
select throws_ok($$update public.recipes set adapted_from = '@someone' where id = pg_temp.r1_id(21)$$,
  '42501', null, 'clients cannot directly invent Uni attribution');

select set_config('r1.kitchen', public.save_kitchen_recipe(null, null,
  pg_temp.r1_payload('First public', 40, '{"social_audience":"public","origin":"original"}'))->>'id', true);
select set_config('r1.shared', (select id::text from public.social_recipes where title = 'First public'), true);
select set_config('r1.published_at', (select published_at::text from public.social_recipes where id = current_setting('r1.shared')::uuid), true);
select is((select title from public.social_recipes where id = current_setting('r1.shared')::uuid), 'First public', 'explicit public save creates a shared recipe');
select is((select ingredients from public.social_recipes where id = current_setting('r1.shared')::uuid), array['Grain'], 'projection contains normalized recipe lines');
select throws_ok('select notes from public.social_recipes', '42703', null, 'no Kitchen notes column exists in the shared projection');

select set_config('request.jwt.claim.sub', pg_temp.r1_id(2)::text, true);
select is(public.social_recipe_editor_context(current_setting('r1.kitchen')::uuid), null::jsonb, 'another cook cannot resolve private edit context');
select is(public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 1, pg_temp.r1_payload('Not mine', 60)),
  '{"current_version":null}'::jsonb, 'another cook cannot edit or read the version');
insert into public.social_bookmarks (user_id, recipe_id) values (pg_temp.r1_id(2), current_setting('r1.shared')::uuid);
select set_config('r1.bookmark', (select bookmark_id::text from public.saved_social_recipes()), true);
select is((select title from public.saved_social_recipes()), 'First public', 'Saved reads the live source');
select set_config('r1.copy', public.save_kitchen_recipe(null, null, pg_temp.r1_payload('My copy', 42,
  jsonb_build_object('status', 'draft', 'copied_from_recipe_id', current_setting('r1.shared'), 'notes', null)))->>'id', true);
select is(public.social_recipe_editor_context(current_setting('r1.copy')::uuid),
  '{"social_audience":"private","origin":"copy","adapted_from":"@r1_cook_1"}'::jsonb, 'copy starts as a private draft with server-resolved credit');

select set_config('request.jwt.claim.sub', pg_temp.r1_id(1)::text, true);
select lives_ok($$select public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 1,
  pg_temp.r1_payload('Live edit', 40, '{"tags":["Updated"],"ingredients":[{"id":"96c7e81d-c74a-476a-9000-000000000040","text":"Rice"}]}'))$$,
  'legacy save updates the live projection in the same call');
select is(public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 1,
  pg_temp.r1_payload('Stale hide', 40, '{"social_audience":"private"}')),
  '{"current_version":2}'::jsonb, 'stale save cannot change audience or content');
select throws_ok($$select public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 2,
  pg_temp.r1_payload('Partial write', 40, '{"ingredients":[]}'))$$, '23514', null,
  'invalid projection rolls back the whole Kitchen edit');
select is((select title from public.recipes where id = current_setting('r1.kitchen')::uuid), 'Live edit', 'failed projection did not alter Kitchen');

select set_config('request.jwt.claim.sub', pg_temp.r1_id(2)::text, true);
select results_eq($$select title, ingredients, tags, published_at::text from public.social_recipes where id = current_setting('r1.shared')::uuid$$,
  $$values ('Live edit'::text, array['Rice'], array['Updated'], current_setting('r1.published_at'))$$, 'direct read sees edit, live tags and original timestamp');
select is((select title from public.saved_social_recipes()), 'Live edit', 'existing bookmark sees the same edit');
select is((select title from public.recipes where id = current_setting('r1.copy')::uuid), 'My copy', 'source edit did not rewrite the copy');

select set_config('request.jwt.claim.sub', pg_temp.r1_id(1)::text, true);
select lives_ok($$select public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 2,
  pg_temp.r1_payload('Hidden', 40, '{"social_audience":"private"}'))$$, 'visibility can be withdrawn without deleting');
select lives_ok($$select public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 3,
  pg_temp.r1_payload('Private edit', 40, '{"tags":["Private tag"]}'))$$, 'a save while private does not publish');
select set_config('request.jwt.claim.sub', pg_temp.r1_id(2)::text, true);
select is_empty($$select title from public.social_recipes where id = current_setting('r1.shared')::uuid$$, 'direct fetch cannot read hidden recipe');
select results_eq('select bookmark_id::text, recipe_id, title from public.saved_social_recipes()',
  $$values (current_setting('r1.bookmark'), null::uuid, null::text)$$, 'hidden bookmark has no recipe ID or title');
select set_config('request.jwt.claim.sub', pg_temp.r1_id(3)::text, true);
select is_empty('select * from public.saved_social_recipes()', 'another member cannot read the unavailable marker');
select lives_ok($$select public.remove_social_recipe_bookmark(current_setting('r1.bookmark')::uuid)$$, 'another member cannot remove the marker');

select set_config('request.jwt.claim.sub', pg_temp.r1_id(1)::text, true);
select throws_ok($$select public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 4,
  pg_temp.r1_payload('Invalid restore', 40, '{"social_audience":"public","instructions":[]}'))$$,
  '23514', null, 'republish validates current content');
select lives_ok($$select public.save_kitchen_recipe(current_setting('r1.kitchen')::uuid, 4,
  pg_temp.r1_payload('Restored', 40, '{"social_audience":"public"}'))$$, 'explicit public save restores the same recipe');
select set_config('request.jwt.claim.sub', pg_temp.r1_id(2)::text, true);
select results_eq('select bookmark_id::text, recipe_id::text, title from public.saved_social_recipes()',
  $$values (current_setting('r1.bookmark'), current_setting('r1.shared'), 'Restored'::text)$$, 'same bookmark resolves again');

select set_config('request.jwt.claim.sub', pg_temp.r1_id(1)::text, true);
delete from public.recipes where id = current_setting('r1.kitchen')::uuid;
select is((select count(*) from public.my_social_profile), 1::bigint, 'withdrawing a recipe does not erase the cook');
select set_config('request.jwt.claim.sub', pg_temp.r1_id(2)::text, true);
select results_eq('select bookmark_id::text, recipe_id, title from public.saved_social_recipes()',
  $$values (current_setting('r1.bookmark'), null::uuid, null::text)$$, 'FK deletion retains only the marker');
select is((select count(*) from public.social_bookmarks), 0::bigint, 'deleted recipe no longer has a live bookmark relation');
select lives_ok($$select public.remove_social_recipe_bookmark(current_setting('r1.bookmark')::uuid)$$, 'owner can remove the marker');
select is_empty('select * from public.saved_social_recipes()', 'removed marker no longer appears');
select lives_ok($$select public.save_kitchen_recipe(current_setting('r1.copy')::uuid, 1,
  pg_temp.r1_payload('Adapted copy', 42, '{"social_audience":"public"}'))$$, 'copy can be shared independently after source deletion');
select results_eq($$select origin, adapted_from, tags from public.social_recipes where title = 'Adapted copy'$$,
  $$values ('copy'::text, '@r1_cook_1'::text, array['Lunch'])$$, 'adapted text and copy tags survive source deletion');

select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r1_payload('Named import', 50,
  '{"origin":"import","source_name":"r1_cook_1","source_url":"https://www.youtube.com/watch?v=AbCdEF012_3&token=PRIVATE#fragment"}'))$$,
  'import defaults to private despite a Public preference');
select is_empty($$select id from public.social_recipes where title = 'Named import'$$, 'private import is excluded from discovery');
select throws_ok($$select public.save_kitchen_recipe((select id from public.recipes where title = 'Named import'), 1,
  pg_temp.r1_payload('Named import', 50, '{"social_audience":"public"}'))$$,
  '23514', 'An imported recipe stays private', 'a linked import cannot be made public by an edit');
select throws_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r1_payload('Domain import', 52,
  '{"origin":"import","social_audience":"public","source_url":"https://www.example.invalid/loaf?auth=PRIVATE#private"}'))$$,
  '23514', 'An imported recipe stays private', 'a linked domain import cannot be shared');
select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r1_payload('Unknown import', 54,
  '{"origin":"import","social_audience":"public"}'))$$, 'an import without a link is an ordinary original and can be shared');
select is_empty($$select id from public.social_recipes where title in ('Named import', 'Domain import')$$, 'linked imports are never discoverable');
select results_eq($$select title, origin, source_name, source_url, adapted_from from public.social_recipes where title like '% import' order by title$$,
  $$values ('Unknown import'::text, 'original'::text, null::text, null::text, null::text)$$,
  'external credit is display-only and never becomes a Uni identity');
reset role;
set constraints all immediate;
select * from finish();
rollback;
