begin;
select no_plan();

insert into auth.users (id, email) values
  ('b1000000-0000-0000-0000-000000000001', 'kitchen-a@example.invalid'),
  ('b1000000-0000-0000-0000-000000000002', 'kitchen-b@example.invalid');

insert into public.recipes (id, user_id, title, status, updated_at)
select ('b2000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid,
  'b1000000-0000-0000-0000-000000000001',
  case when n = 1 then 'LaTe Harvest 100%_' when n = 5 then '100abc'
    when n = 10 then 'Σαλάτες 200%_ bowl'
    when n = 13 then 'Σαλάτες 200abc bowl'
    when n = 14 then 'Σαλατες 200%_ bowl'
    when n between 6 and 9 then 'Fold fixture ' || n else 'Recipe ' || n end,
  'published', '2026-01-01 00:00:00+00'::timestamptz + ((n - 1) / 40) * interval '1 hour'
from generate_series(1, 500) as n;

insert into public.recipes (id, user_id, title, status, updated_at) values
  ('b2000000-0000-0000-0000-000000000501', 'b1000000-0000-0000-0000-000000000001', 'Late draft', 'draft', '2026-02-01'),
  ('b2000000-0000-0000-0000-000000000502', 'b1000000-0000-0000-0000-000000000002', 'Late private harvest', 'published', '2026-02-01');

insert into public.folders (id, user_id, name) values
  ('b3000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'Late folder'),
  ('b3000000-0000-0000-0000-000000000002', 'b1000000-0000-0000-0000-000000000001', 'Empty folder'),
  ('b3000000-0000-0000-0000-000000000003', 'b1000000-0000-0000-0000-000000000002', 'Other Kitchen');

insert into public.recipe_folders (recipe_id, folder_id, user_id) values
  ('b2000000-0000-0000-0000-000000000001', 'b3000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001'),
  ('b2000000-0000-0000-0000-000000000003', 'b3000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001'),
  ('b2000000-0000-0000-0000-000000000501', 'b3000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001'),
  ('b2000000-0000-0000-0000-000000000502', 'b3000000-0000-0000-0000-000000000003', 'b1000000-0000-0000-0000-000000000002'),
  ('b2000000-0000-0000-0000-000000000001', 'b3000000-0000-0000-0000-000000000003', 'b1000000-0000-0000-0000-000000000001');

insert into public.recipe_tags (recipe_id, user_id, name) values
  ('b2000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'Rare Citrus'),
  ('b2000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'Weeknight'),
  ('b2000000-0000-0000-0000-000000000003', 'b1000000-0000-0000-0000-000000000001', 'weeknight'),
  ('b2000000-0000-0000-0000-000000000499', 'b1000000-0000-0000-0000-000000000001', 'Weeknight'),
  ('b2000000-0000-0000-0000-000000000501', 'b1000000-0000-0000-0000-000000000001', 'Rare Citrus'),
  ('b2000000-0000-0000-0000-000000000502', 'b1000000-0000-0000-0000-000000000002', 'Rare Citrus'),
  ('b2000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000002', 'Private tag');

insert into public.recipe_ingredients (recipe_id, user_id, position, text) values
  ('b2000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 1, 'Café powder'),
  ('b2000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 0, 'Wild Ginger'),
  ('b2000000-0000-0000-0000-000000000004', 'b1000000-0000-0000-0000-000000000001', 0, 'Wild Ginger'),
  ('b2000000-0000-0000-0000-000000000502', 'b1000000-0000-0000-0000-000000000002', 0, 'Wild Ginger'),
  ('b2000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000002', 2, 'Private spice');

set local role authenticated;
set local request.jwt.claim.sub = 'b1000000-0000-0000-0000-000000000001';

create temp table k1_first as select public.kitchen_recipe_page() as page;
select is((select jsonb_array_length(page->'recipes') from k1_first), 24, 'first page is capped at 24');
select is((select page#>>'{recipes,0,id}' from k1_first), 'b2000000-0000-0000-0000-000000000500',
  'owner and status filters apply before descending updated_at/id order');
select is((select page#>>'{next_cursor,id}' from k1_first), 'b2000000-0000-0000-0000-000000000477',
  'next cursor is the last returned item, not the lookahead');
select is((select page#>>'{next_cursor,updated_at}' from k1_first),
  (select page#>>'{recipes,23,updated_at}' from k1_first), 'cursor preserves the timestamp of the same row');
select throws_ok($$select public.kitchen_recipe_page(before_id => 'b2000000-0000-0000-0000-000000000477')$$,
  '22023', null, 'half a cursor is rejected');
select is(public.kitchen_recipe_page(recipe_status => 'draft')#>>'{recipes,0,title}', 'Late draft',
  'drafts have an independent scope');
select is(public.kitchen_recipe_page(recipe_status => 'draft')->'next_cursor', 'null'::jsonb,
  'a short page terminates');
select is(public.kitchen_recipe_page(before_updated_at => '2026-01-01 00:00:00+00',
  before_id => 'b2000000-0000-0000-0000-000000000025')->'next_cursor', 'null'::jsonb,
  'exactly 24 remaining rows do not advertise an empty next page');

select is(public.kitchen_recipe_page(search_text => E'\tHaRvEsT\n')#>>'{recipes,0,id}',
  'b2000000-0000-0000-0000-000000000001', 'trimmed title search reaches the oldest published row');
select is(public.kitchen_recipe_page(search_text => '100%_')#>>'{recipes,0,id}',
  'b2000000-0000-0000-0000-000000000001', 'percent and underscore are literal search text');
select is(public.kitchen_recipe_page(search_text => 'citRUS')#>>'{recipes,0,tags,0,name}',
  'Rare Citrus', 'partial tag search is case insensitive');
select is(public.kitchen_recipe_page(search_text => U&'CAFE\0301')#>>'{recipes,0,ingredients,1,text}',
  'Café powder', 'ingredient search handles canonical accents and returns ordered ingredients');
select is(jsonb_array_length(public.kitchen_recipe_page(search_text => 'ginGER')->'recipes'), 2,
  'ingredient search finds owner matches without leaking the other owner');
select is(jsonb_array_length(public.kitchen_recipe_page(selected_tags => array['rArE citrus','WEEKNIGHT'])->'recipes'), 1,
  'selected tags are case insensitive, exact and ANDed');
select is(public.kitchen_recipe_page(selected_tags => array['citrus'])->'recipes', '[]'::jsonb,
  'selected chips do not match tag substrings');
select is(public.kitchen_recipe_page(search_text => 'ginger', selected_tags => array['rare citrus','weeknight'])#>>'{recipes,0,id}',
  'b2000000-0000-0000-0000-000000000001', 'text and all selected chips combine');
select is(public.kitchen_recipe_page(search_text => 'private')->'recipes', '[]'::jsonb,
  'a foreign title, tag and ingredient cannot produce a match');
select is(public.kitchen_recipe_page(folder_id => 'b3000000-0000-0000-0000-000000000001')#>'{recipes,1,recipe_folders}',
  '[{"folder_id":"b3000000-0000-0000-0000-000000000001"}]'::jsonb, 'late folder contains the old match and hides foreign membership');
select is(jsonb_array_length(public.kitchen_recipe_page(folder_id => 'b3000000-0000-0000-0000-000000000001')->'recipes'),
  2, 'the folder page excludes linked drafts in published scope');
select is(public.kitchen_recipe_page(folder_id => 'b3000000-0000-0000-0000-000000000003')->'recipes', '[]'::jsonb,
  'a foreign folder ID cannot scope a page even through a misowned link');

select is(public.kitchen_recipe_summary()->'tags',
  '[{"name":"Weeknight","recipe_count":3},{"name":"Rare Citrus","recipe_count":1}]'::jsonb,
  'counts combine case variants and include rare tags beyond page one without counting drafts or the other owner');
select is(public.kitchen_recipe_summary()->'folders',
  '[{"id":"b3000000-0000-0000-0000-000000000002","name":"Empty folder","recipe_count":0},
    {"id":"b3000000-0000-0000-0000-000000000001","name":"Late folder","recipe_count":2}]'::jsonb,
  'folder summaries include late members and owned empty folders, not foreign folders or draft recipes');
select is(public.kitchen_recipe_summary(search_text => 'ginger', selected_tags => array['weeknight'])->'tags',
  '[{"name":"Rare Citrus","recipe_count":1},{"name":"Weeknight","recipe_count":1}]'::jsonb,
  'summary counts use the same text and chip filters before paging');
select is(public.kitchen_recipe_summary(folder_id => 'b3000000-0000-0000-0000-000000000001')#>>'{tags,0,recipe_count}',
  '2', 'the scoped folder count excludes tagged recipes outside the folder');
select is(public.kitchen_recipe_summary(recipe_status => 'draft')#>>'{folders,1,recipe_count}',
  '1', 'folder counts honor draft scope');

insert into public.recipes (id, user_id, title, status, updated_at) values
  ('b2000000-0000-0000-0000-000000000000', 'b1000000-0000-0000-0000-000000000001', 'Inserted ahead', 'published', '2026-03-01');

create temp table k1_walk as
with recursive pages(step, page) as (
  select 1, page from k1_first
  union all
  select step + 1, public.kitchen_recipe_page(
    before_updated_at => (page#>>'{next_cursor,updated_at}')::timestamptz,
    before_id => (page#>>'{next_cursor,id}')::uuid
  ) from pages where page->'next_cursor' <> 'null'::jsonb and step < 30
)
select * from pages;
select is((select count(*) from k1_walk), 21::bigint, '500 existing rows traverse in 21 pages');
select is((select max(jsonb_array_length(page->'recipes')) from k1_walk), 24, 'no traversed page exceeds 24');
select is((select page->'next_cursor' from k1_walk where step = 21), 'null'::jsonb, 'the final page returns no cursor');
select is(
  (select array_agg(item->>'id' order by step, ordinal)
   from k1_walk cross join lateral jsonb_array_elements(page->'recipes') with ordinality as r(item, ordinal)),
  array(select 'b2000000-0000-0000-0000-' || lpad(n::text, 12, '0') from generate_series(500, 1, -1) as n),
  'tied timestamps and an insert ahead cause no skips, repeats or order changes');
select is(public.kitchen_recipe_page()#>>'{recipes,0,title}', 'Inserted ahead', 'refresh sees the insert');

insert into public.recipe_tags (recipe_id, user_id, name) values
  ('b2000000-0000-0000-0000-000000000006', 'b1000000-0000-0000-0000-000000000001', 'Straße'),
  ('b2000000-0000-0000-0000-000000000007', 'b1000000-0000-0000-0000-000000000001', 'STRASSE'),
  ('b2000000-0000-0000-0000-000000000008', 'b1000000-0000-0000-0000-000000000001', 'Strásse'),
  ('b2000000-0000-0000-0000-000000000009', 'b1000000-0000-0000-0000-000000000001', 'Nebenstrasse');

create temp table k1_fold_summary as
select public.kitchen_recipe_summary(search_text => 'Fold fixture')->'tags' as tags;
select is((select jsonb_array_length(tags) from k1_fold_summary), 3,
  'case-fold variants form one chip without grouping accent or substring variants');
select is((select tags->0 from k1_fold_summary), '{"name":"STRASSE","recipe_count":2}'::jsonb,
  'the folded chip counts both recipes and retains a deterministic original spelling');
select is(
  array(select item->>'title' from jsonb_array_elements(public.kitchen_recipe_page(
    selected_tags => array[(select tags#>>'{0,name}' from k1_fold_summary)])->'recipes') as r(item)),
  array['Fold fixture 7', 'Fold fixture 6'], 'selecting the returned chip finds exactly its two recipes');
select is(jsonb_array_length(public.kitchen_recipe_page(selected_tags => array['straße'])->'recipes'), 2,
  'selecting the alternate spelling finds the same recipes');
select is(public.kitchen_recipe_summary(search_text => 'Fold fixture', selected_tags => array['straße'])->'tags',
  '[{"name":"STRASSE","recipe_count":2}]'::jsonb, 'filtered summaries use the same Unicode equality as pages');
select is(
  array(select item->>'title' from jsonb_array_elements(public.kitchen_recipe_page(
    search_text => 'STRASSE')->'recipes') as r(item)),
  array['Fold fixture 9', 'Fold fixture 7', 'Fold fixture 6'],
  'text search folds sharp S and permits substrings but not the accented variant');
select is(kitchen_query.unicode_case_key('ẞ ﬁ ΟΣ'), kitchen_query.unicode_case_key('ss FI οσ'),
  'case keys also fold capital sharp S, ligatures and final sigma');
select is(kitchen_query.unicode_case_key('CAFÉ'), kitchen_query.unicode_case_key(U&'cafe\0301'),
  'case keys unify canonically equivalent accents');
select isnt(kitchen_query.unicode_case_key('ı'), kitchen_query.unicode_case_key('I'),
  'locale-independent tag keys keep dotless i distinct');

insert into public.recipe_tags (recipe_id, user_id, name) values
  ('b2000000-0000-0000-0000-000000000011', 'b1000000-0000-0000-0000-000000000001', 'Fresh Σαλάτες 200%_');

insert into public.recipe_ingredients (recipe_id, user_id, position, text) values
  ('b2000000-0000-0000-0000-000000000012', 'b1000000-0000-0000-0000-000000000001', 0, 'Fresh Σαλάτες 200%_ mix');

select is(
  array(select item->>'id' from jsonb_array_elements(public.kitchen_recipe_page(
    search_text => U&'σαλα\0301τεσ 200%_')->'recipes') as r(item)),
  array['b2000000-0000-0000-0000-000000000012', 'b2000000-0000-0000-0000-000000000011',
    'b2000000-0000-0000-0000-000000000010'],
  'text search folds final sigma in title, tag and ingredient while preserving accents and literal wildcards');
select is(public.kitchen_recipe_summary(search_text => 'σαλάτεσ 200%_')->'tags',
  '[{"name":"Fresh Σαλάτες 200%_","recipe_count":1}]'::jsonb,
  'summary uses the same folded substring search as pages');

set local request.jwt.claim.sub = 'b1000000-0000-0000-0000-000000000002';
select is(jsonb_array_length(public.kitchen_recipe_page()->'recipes'), 1, 'the second owner sees only their recipe');
select is(public.kitchen_recipe_summary()#>>'{folders,0,name}', 'Other Kitchen', 'the second owner sees only their folder');
select is(public.kitchen_recipe_summary()->'tags', '[{"name":"Rare Citrus","recipe_count":1}]'::jsonb,
  'a child row attached to a foreign parent never contributes to a summary');

set local request.jwt.claim.sub = '';
select is(public.kitchen_recipe_page()->'recipes', '[]'::jsonb, 'authenticated role without a subject sees no recipes');
select is(public.kitchen_recipe_summary(), '{"tags":[],"folders":[]}'::jsonb, 'no subject sees no summaries');

set local role anon;
select throws_ok('select public.kitchen_recipe_page()', '42501', null, 'anonymous cannot call the page RPC');
select throws_ok('select public.kitchen_recipe_summary()', '42501', null, 'anonymous cannot call the summary RPC');

set local role service_role;
select throws_ok('select public.kitchen_recipe_page()', '42501', null, 'a service role cannot call the owner page RPC');
select throws_ok('select public.kitchen_recipe_summary()', '42501', null, 'a service role cannot call the owner summary RPC');

select * from finish();
rollback;
