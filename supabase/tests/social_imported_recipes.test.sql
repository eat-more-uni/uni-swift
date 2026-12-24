begin;
select no_plan();

create function pg_temp.r3_id(n integer) returns uuid language sql immutable as $$
  select ('96c7e81d-c74a-476a-9300-' || lpad(n::text, 12, '0'))::uuid;
$$;

create function pg_temp.r3_payload(title text, n integer, extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('status', 'published', 'title', title,
    'ingredients', jsonb_build_array(jsonb_build_object('id', pg_temp.r3_id(n), 'text', 'Grain')),
    'instructions', jsonb_build_array(jsonb_build_object('id', pg_temp.r3_id(n + 1), 'text', 'Fold.'))) || extra;
$$;

create function pg_temp.r3_public_count(titles text[]) returns bigint language sql security definer set search_path = '' as $$
  select count(*) from public.social_recipes where is_public and (titles is null or title = any(titles));
$$;

insert into auth.users (id, email) values
  (pg_temp.r3_id(1), 'r3-cook@example.invalid'), (pg_temp.r3_id(2), 'r3-viewer@example.invalid'),
  (pg_temp.r3_id(3), 'r3-stranger@example.invalid'), (pg_temp.r3_id(4), 'r3-blocked@example.invalid'),
  (pg_temp.r3_id(5), 'r3-outsider@example.invalid');
update uni_social_private.rollout set mode = 'open', rules_version = 1 where singleton;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at)
  select pg_temp.r3_id(n + 10), pg_temp.r3_id(n), 'r3_cook_' || n, 'R3 Cook ' || n, 1, now() from generate_series(1, 4) n;
insert into uni_social_private.relationships (low_id, high_id, requester_id, request_id, accepted)
  values (pg_temp.r3_id(11), pg_temp.r3_id(12), pg_temp.r3_id(12), pg_temp.r3_id(90), true);
insert into uni_social_private.relationships (low_id, high_id, low_blocks)
  values (pg_temp.r3_id(11), pg_temp.r3_id(14), true);
insert into storage.objects (bucket_id, name) select 'social-meals', pg_temp.r3_id(n)::text || '.jpg' from generate_series(60, 63) n;

set local role authenticated;
select set_config('request.jwt.claim.sub', pg_temp.r3_id(1)::text, true);

select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Linked', 20,
  '{"origin":"import","source_url":"https://www.example.invalid/linked","source_name":"Example"}'))$$, 'a link import saves privately');
select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Pasted', 30,
  '{"origin":"import","social_audience":"public"}'))$$, 'pasted text with no link is an ordinary recipe and can be public');
select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Grandma', 40,
  '{"source_name":"Grandma","social_audience":"public"}'))$$, 'a typed source name with no link stays ordinary and can be public');
select is(pg_temp.r3_public_count(null), 2::bigint, 'only ordinary recipes are public');
select is((select origin from public.recipes where title = 'Pasted'), 'original', 'pasted text is not imported');
select is((select origin from public.recipes where title = 'Linked'), 'import', 'a link import is imported');

select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Declared original', 80,
  '{"origin":"original","source_url":"https://www.example.invalid/mine","social_audience":"public"}'))$$,
  'a declared original with a Source URL can be public');
select is((select origin from public.recipes where title = 'Declared original'), 'original', 'a declared original is not reclassified by its link');
select is(pg_temp.r3_public_count(array['Declared original']), 1::bigint, 'a declared original with a link is public');

select throws_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Linked public', 50,
  '{"source_url":"https://www.example.invalid/public","social_audience":"public"}'))$$,
  '23514', 'An imported recipe stays private', 'an imported recipe cannot be made public');
select is(pg_temp.r3_public_count(array['Linked', 'Linked public']), 0::bigint, 'no public recipe exists for imports');

select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Odd link', 70,
  '{"origin":"import","source_url":"https://192.168.0.1/odd"}'))$$, 'an import whose link yields no credit URL saves');
select is((select credit_url from public.recipes where title = 'Odd link'), null, 'the odd link has no credit URL');
select throws_ok($$select public.save_kitchen_recipe((select id from public.recipes where title = 'Odd link'),
  (select version from public.recipes where title = 'Odd link'),
  pg_temp.r3_payload('Odd link', 70, '{"source_url":null,"social_audience":"public"}'))$$,
  '23514', 'An imported recipe stays private', 'clearing the link does not make an import public');
select lives_ok($$update public.recipes set source_url = null where title = 'Odd link'$$, 'a client may clear the link directly');
select throws_ok($$select public.save_kitchen_recipe((select id from public.recipes where title = 'Odd link'),
  (select version from public.recipes where title = 'Odd link'),
  pg_temp.r3_payload('Odd link', 70, '{"social_audience":"public"}'))$$,
  '23514', 'An imported recipe stays private', 'a directly cleared link does not make an import public');

select lives_ok($$insert into public.recipes (user_id, title, source_url)
  values (pg_temp.r3_id(1), 'Direct link', 'https://www.example.invalid/direct')$$, 'a client may insert a linked recipe directly');
select is((select origin from public.recipes where title = 'Direct link'), 'import', 'a direct insert with a link is imported');
update public.recipes set source_url = null where title = 'Direct link';
select throws_ok($$select public.save_kitchen_recipe((select id from public.recipes where title = 'Direct link'),
  (select version from public.recipes where title = 'Direct link'),
  pg_temp.r3_payload('Direct link', 100, '{"social_audience":"public"}'))$$,
  '23514', 'An imported recipe stays private', 'clearing the link after a direct insert does not make it public');

reset role;
select public.publish_social_meal(pg_temp.r3_id(1), pg_temp.r3_id(60), null,
  (select id from public.recipes where title = 'Linked'), 'Tonight', 1,
  uni_social_private.social_meal_recipe_preview(pg_temp.r3_id(1), (select id from public.recipes where title = 'Linked')));
select public.publish_social_meal(pg_temp.r3_id(1), pg_temp.r3_id(61), null,
  (select id from public.recipes where title = 'Linked'), 'Friends only', 1,
  uni_social_private.social_meal_recipe_preview(pg_temp.r3_id(1), (select id from public.recipes where title = 'Linked')));
update public.social_meals set audience = 'friends' where id = pg_temp.r3_id(61);
select is((select count(*) from public.social_recipes s join public.recipes r on r.id = s.source_recipe_id
  where r.title = 'Linked' and s.is_public), 0::bigint, 'tagging an import creates no public recipe');

set local role authenticated;
select set_config('request.jwt.claim.sub', pg_temp.r3_id(3)::text, true);
select is((select count(*) from public.social_meals where id = pg_temp.r3_id(60)), 1::bigint, 'an eligible stranger sees the public meal');
select is((select count(*) from public.social_recipes where title = 'Linked'), 1::bigint, 'an eligible stranger reads the tagged import');
select is((select source_url from public.social_recipes where title = 'Linked'), 'https://www.example.invalid/linked', 'the original link is shown');
select is((select cardinality(ingredients) from public.social_recipes where title = 'Linked'), 1, 'ingredients are shown');
select is((select count(*) from public.social_meals where id = pg_temp.r3_id(61)), 0::bigint, 'an eligible non-friend cannot see the Friends meal');
select is((select count(*) from public.social_recipes where title = 'Odd link'), 0::bigint, 'an untagged private import stays hidden');
select lives_ok(format($$insert into public.social_bookmarks (user_id, recipe_id) values (%L, %L)$$, pg_temp.r3_id(3),
  (select id from public.social_recipes where title = 'Pasted')), 'a public recipe can be bookmarked');
select throws_ok(format($$insert into public.social_bookmarks (user_id, recipe_id) values (%L, %L)$$, pg_temp.r3_id(3),
  (select id from public.social_recipes where title = 'Linked')), '42501', null, 'a tagged import cannot be bookmarked');

select set_config('request.jwt.claim.sub', pg_temp.r3_id(2)::text, true);
select is((select count(*) from public.social_meals where id = pg_temp.r3_id(61)), 1::bigint, 'a friend sees the Friends meal');
select is((select count(*) from public.social_recipes where title = 'Linked'), 1::bigint, 'a friend reads the tagged import');

select set_config('request.jwt.claim.sub', pg_temp.r3_id(4)::text, true);
select is((select count(*) from public.social_meals where id in (pg_temp.r3_id(60), pg_temp.r3_id(61))), 0::bigint, 'a blocked viewer sees no meal');
select is((select count(*) from public.social_recipes where title = 'Linked'), 0::bigint, 'a blocked viewer reads no tagged import');

select set_config('request.jwt.claim.sub', pg_temp.r3_id(5)::text, true);
select is((select count(*) from public.social_recipes where title = 'Linked'), 0::bigint, 'a user with no social profile reads nothing');

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', pg_temp.r3_id(1)::text, true);
select lives_ok($$select public.save_kitchen_recipe((select id from public.recipes where title = 'Linked'),
  (select version from public.recipes where title = 'Linked'),
  pg_temp.r3_payload('Linked revised', 20, '{"source_url":"https://www.example.invalid/linked","source_name":"Example"}'))$$,
  'a tagged import can be edited');
select set_config('request.jwt.claim.sub', pg_temp.r3_id(2)::text, true);
select is((select title from public.social_recipes where source_url like '%/linked'), 'Linked revised',
  'viewers of a tagged meal read the edited recipe');
select is((select instructions from public.social_recipes where source_url like '%/linked'), array['Fold.'],
  'viewers of a tagged import read its steps');
select is((select source_name from public.social_recipes where source_url like '%/linked'), 'Example',
  'viewers of a tagged import get its credit');
select throws_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Stolen', 110,
  jsonb_build_object('copied_from_recipe_id', (select id from public.social_recipes where title = 'Linked revised'))))$$,
  'P0002', 'Shared recipe is unavailable', 'a tagged import cannot be copied');

reset role;
delete from public.social_meals where id in (pg_temp.r3_id(60), pg_temp.r3_id(61));
set local role authenticated;
select set_config('request.jwt.claim.sub', pg_temp.r3_id(2)::text, true);
select is((select count(*) from public.social_recipes where title = 'Linked revised'), 0::bigint, 'deleting the meals removes access');

reset role;
select set_config('request.jwt.claim.sub', pg_temp.r3_id(1)::text, true);
set local role authenticated;
select lives_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Legacy', 120, '{"social_audience":"public"}'))$$,
  'a recipe published before this rule');
reset role;
update public.recipes set source_url = 'not a web link', origin = null where title = 'Legacy';
select is(pg_temp.r3_public_count(array['Legacy']), 1::bigint, 'the legacy publication starts public');
select uni_social_private.backfill_imported_recipes();
select is((select origin from public.recipes where title = 'Legacy'), 'import', 'the backfill classifies a legacy link');
select is(pg_temp.r3_public_count(array['Legacy']), 0::bigint, 'the backfill makes it private even without a credit link');
update public.recipes set origin = 'copy', credit_url = null where title = 'Legacy';
select ok((select uni_social_private.kitchen_recipe_imported(r) from public.recipes r where title = 'Legacy'),
  'a copy that carries a link stays imported without a credit link');

select * from finish();
rollback;
