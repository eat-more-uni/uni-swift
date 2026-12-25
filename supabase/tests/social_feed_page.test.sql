begin;
select no_plan();

create function pg_temp.g1_id(kind integer, n integer) returns uuid language sql immutable as $$
  select ('c1' || lpad(kind::text, 6, '0') || '-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.g1_t(hour integer) returns timestamptz language sql immutable as $$
  select timestamptz '2026-01-01 00:00:00+00' + make_interval(hours => hour);
$$;
create function pg_temp.g1_viewer(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub', pg_temp.g1_id(1, n)::text, true);
$$;
create function pg_temp.g1_keys(page jsonb) returns text language sql as $$
  select coalesce(string_agg(i->>'kind' || ':' || right(i->>'id', 2) || ':' || (i->>'tier'), ',' order by ord), '')
  from jsonb_array_elements(page->'items') with ordinality t(i, ord);
$$;
create function pg_temp.g1_shared_recipe(n integer, cook integer, hour integer) returns void language sql as $$
  insert into public.recipes (id, user_id, title, status) values (pg_temp.g1_id(3, n), pg_temp.g1_id(1, cook), 'G1 kitchen ' || n, 'published');
  insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions, published_at)
  values (pg_temp.g1_id(4, n), pg_temp.g1_id(2, cook), pg_temp.g1_id(1, cook), pg_temp.g1_id(3, n), 'G1 recipe ' || n,
    array['Salt'], array['Stir'], pg_temp.g1_t(hour));
$$;
create function pg_temp.g1_meal(n integer, cook integer, recipe integer, hour integer, audience text) returns void language sql as $$
  insert into public.social_meals (id, profile_id, recipe_id, photo_ratio, audience, posted_at)
  values (pg_temp.g1_id(5, n), pg_temp.g1_id(2, cook), pg_temp.g1_id(4, recipe), 1, audience, pg_temp.g1_t(hour));
$$;

insert into auth.users (id, email) select pg_temp.g1_id(1, n), 'g1-' || n || '@example.invalid' from generate_series(1, 5) n;
update uni_social_private.rollout set mode = 'open', rules_version = 1;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at)
  select pg_temp.g1_id(2, n), pg_temp.g1_id(1, n), 'g1_cook_' || n, 'G1 Cook ' || n, 1, now() from generate_series(1, 5) n;
insert into uni_social_private.relationships (low_id, high_id, requester_id, request_id, accepted)
  values (pg_temp.g1_id(2, 1), pg_temp.g1_id(2, 2), pg_temp.g1_id(2, 2), pg_temp.g1_id(9, 1), true);
insert into uni_social_private.relationships (low_id, high_id, low_blocks) values (pg_temp.g1_id(2, 2), pg_temp.g1_id(2, 4), true);

select set_config('uni.new_social_recipes', '', true);
select pg_temp.g1_shared_recipe(1, 1, 10);
select pg_temp.g1_meal(1, 1, 1, 10, 'public');

select set_config('uni.new_social_recipes', '', true);
select pg_temp.g1_shared_recipe(2, 1, 9);
select pg_temp.g1_shared_recipe(4, 3, 12);
select pg_temp.g1_shared_recipe(5, 3, 8);
select pg_temp.g1_shared_recipe(6, 3, 13);
select pg_temp.g1_shared_recipe(7, 4, 14);
select set_config('uni.new_social_recipes', '', true);
select pg_temp.g1_meal(3, 1, 2, 11, 'friends');
select pg_temp.g1_meal(5, 3, 5, 12, 'public');
select pg_temp.g1_meal(6, 3, 6, 13, 'friends');
select pg_temp.g1_meal(7, 4, 7, 14, 'public');

select is((select published_with_recipe from public.social_meals where id = pg_temp.g1_id(5, 1)), true, 'the paired meal is marked by the server');
select is((select count(*) from public.social_meals where published_with_recipe), 1::bigint, 'later meals using an existing recipe are not paired');

set local role authenticated;
select pg_temp.g1_viewer(2);

select throws_ok($$select public.social_feed_page(0)$$, '22023', null, 'a page needs a positive size');
select throws_ok($$select public.social_feed_page(51)$$, '22023', null, 'a page has a size cap');
select throws_ok($$select public.social_feed_page(5, '{"tier":9}'::jsonb)$$, '22023', null, 'a malformed cursor is rejected');
select throws_ok(format($f$select public.social_feed_page(5, '{"as_of":"2026-01-01T00:00:00Z","t":"2026-01-01T00:00:00Z","id":"%s"}'::jsonb)$f$, pg_temp.g1_id(5, 1)), '22023', null, 'a cursor without tier and kind is rejected');
select throws_ok($$select public.social_feed_page(5, null, null, 'bogus')$$, '22023', null, 'an unknown feed mode is rejected');

create temp table g1_pages (n integer primary key, page jsonb);
grant all on g1_pages to authenticated;
insert into g1_pages select 1, public.social_feed_page(2);
select is(pg_temp.g1_keys((select page from g1_pages where n = 1)), 'meal:03:friends,meal:01:friends', 'friends first by event time; the paired recipe is not a second tile');
insert into g1_pages select 2, public.social_feed_page(2, (select page->'next_cursor' from g1_pages where n = 1));
select is(pg_temp.g1_keys((select page from g1_pages where n = 2)), 'recipe:02:friends,recipe:06:public', 'the page crosses the friend and public boundary');
insert into g1_pages select 3, public.social_feed_page(2, (select page->'next_cursor' from g1_pages where n = 2));
select is(pg_temp.g1_keys((select page from g1_pages where n = 3)), 'meal:05:public,recipe:04:public', 'ties on event time break by kind then id; a meal does not suppress an earlier recipe of another post');
insert into g1_pages select 4, public.social_feed_page(2, (select page->'next_cursor' from g1_pages where n = 3));
select is(pg_temp.g1_keys((select page from g1_pages where n = 4)), 'recipe:05:public', 'the final page holds the remaining recipe');
select is((select page->'next_cursor' from g1_pages where n = 4), 'null'::jsonb, 'the last page has no cursor');

select is(pg_temp.g1_keys(public.social_feed_page(50)),
  'meal:03:friends,meal:01:friends,recipe:02:friends,recipe:06:public,meal:05:public,recipe:04:public,recipe:05:public',
  'one page holds the same items in the same order, once each');
select is(pg_temp.g1_keys(public.social_feed_page(50, 'null'::jsonb)), pg_temp.g1_keys(public.social_feed_page(50)), 'a JSON null cursor reads the first page');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(4, 1)::text), 0::bigint, 'the paired recipe is never a standalone card');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' in (pg_temp.g1_id(5, 6)::text, pg_temp.g1_id(5, 7)::text, pg_temp.g1_id(4, 7)::text)), 0::bigint, 'a friends-only meal of a non-friend and a blocked cook are hidden');
select is((select i->'recipe'->>'state' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 3)::text), 'readable', 'the meal card carries its recipe link state');

select is(pg_temp.g1_keys(public.social_feed_page(50, null, pg_temp.g1_id(2, 1), 'recipes')), 'recipe:01:friends,recipe:02:friends', 'profile Recipes keeps the paired original');
select is(pg_temp.g1_keys(public.social_feed_page(50, null, pg_temp.g1_id(2, 1), 'meals')), 'meal:03:friends,meal:01:friends', 'profile Meals lists only meals');
select is(pg_temp.g1_keys(public.social_feed_page(50, null, pg_temp.g1_id(2, 3), 'feed')), 'recipe:06:public,meal:05:public,recipe:04:public,recipe:05:public', 'an author filter stays within one cook');

reset role;
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio, audience, posted_at)
  values (pg_temp.g1_id(5, 8), pg_temp.g1_id(2, 1), pg_temp.g1_id(4, 1), 1, 'public', clock_timestamp());
set local role authenticated;
select pg_temp.g1_viewer(2);
select is(pg_temp.g1_keys(public.social_feed_page(1)), 'meal:08:friends', 'a fresh insert appears at the top of a new first page');
select is(pg_temp.g1_keys(public.social_feed_page(50, jsonb_set((select page->'next_cursor' from g1_pages where n = 1), '{t}', '"2030-01-01T00:00:00Z"'))),
  'meal:03:friends,meal:01:friends,recipe:02:friends,recipe:06:public,meal:05:public,recipe:04:public,recipe:05:public',
  'a continued page keeps its refresh boundary; the later meal is excluded');

reset role;
select pg_temp.g1_meal(9, 3, 5, 6, 'public');
update public.social_meals set audience = 'friends' where id = pg_temp.g1_id(5, 5);
set local role authenticated;
select pg_temp.g1_viewer(2);
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 5)::text), 0::bigint, 'narrowing an audience removes the meal from a nonfriend feed');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 9)::text), 1::bigint, 'another public meal using the same recipe is listed');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(4, 5)::text), 1::bigint, 'a standalone public recipe stays visible while any meal uses it');

reset role;
select set_config('uni.new_social_recipes', '', true);
select pg_temp.g1_shared_recipe(11, 3, 15);
select pg_temp.g1_meal(13, 3, 11, 15, 'public');
select set_config('uni.new_social_recipes', '', true);
select pg_temp.g1_shared_recipe(8, 3, 3);
select pg_temp.g1_shared_recipe(9, 1, 2);
select pg_temp.g1_shared_recipe(10, 1, 1);
update public.social_recipes set is_public = false where id in (pg_temp.g1_id(4, 8), pg_temp.g1_id(4, 9), pg_temp.g1_id(4, 10));
select pg_temp.g1_meal(10, 3, 8, 4, 'public');
select pg_temp.g1_meal(11, 1, 9, 5, 'friends');
select pg_temp.g1_meal(12, 1, 10, 7, 'friends');
update public.social_meals set recipe_title_disclosed = true where id = pg_temp.g1_id(5, 11);
set local role authenticated;
select pg_temp.g1_viewer(2);

select is((select i->'recipe'->>'state' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 10)::text), 'unavailable', 'a private recipe on a public meal is unavailable on the feed card');
select is((select i->'recipe'->>'id' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 10)::text), null::text, 'an unavailable feed card leaks no recipe id');
select is((select i->'recipe'->>'title' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 10)::text), null::text, 'an unavailable feed card leaks no recipe title');
select is((select i->'recipe'->>'state' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 11)::text), 'title_only', 'a disclosed private title is title-only on the feed card');
select is((select i->'recipe'->>'title' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 11)::text), 'G1 recipe 9', 'the disclosed title is shown on the feed card');
select is((select i->'recipe'->>'id' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 11)::text), null::text, 'a title-only feed card leaks no recipe id');
select is((select i->'recipe'->>'state' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 12)::text), 'unavailable', 'an undisclosed private recipe is unavailable to a friend on the feed card');
select is((select i->'recipe'->>'title' from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' = pg_temp.g1_id(5, 12)::text), null::text, 'an undisclosed title stays hidden on the feed card');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'id' in (pg_temp.g1_id(4, 8)::text, pg_temp.g1_id(4, 9)::text, pg_temp.g1_id(4, 10)::text)), 0::bigint, 'private recipes are never standalone cards');

select is(pg_temp.g1_keys(public.social_feed_page(50, null, null, 'shelf')), 'recipe:06:public,recipe:04:public,recipe:05:public', 'the shelf holds only public nonfriend recipes that are not paired with a meal');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50, null, null, 'shelf')->'items') i where i->>'id' = pg_temp.g1_id(4, 11)::text), 0::bigint, 'the shelf excludes a paired recipe');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50, null, null, 'shelf')->'items') i where i->>'kind' = 'meal' or i->>'tier' = 'friends'), 0::bigint, 'the shelf has no meals and no friend posts');
insert into g1_pages select 5, public.social_feed_page(2, null, null, 'shelf');
select is(pg_temp.g1_keys((select page from g1_pages where n = 5)), 'recipe:06:public,recipe:04:public', 'the shelf pages from its first request');
select is(pg_temp.g1_keys(public.social_feed_page(2, (select page->'next_cursor' from g1_pages where n = 5), null, 'shelf')), 'recipe:05:public', 'the shelf continues with its cursor');

select pg_temp.g1_viewer(5);
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items') i where i->>'tier' = 'friends'), 0::bigint, 'a viewer with no friends sees only the public tier');
select cmp_ok((select count(*) from jsonb_array_elements(public.social_feed_page(50)->'items')), '>', 0::bigint, 'the public tier is not empty');

select pg_temp.g1_viewer(2);
set local role anon;
select throws_ok($$select public.social_feed_page(5)$$, '42501', null, 'signed-out callers cannot page the feed');
reset role;
update uni_social_private.rollout set mode = 'disabled';
set local role authenticated;
select pg_temp.g1_viewer(2);
select throws_ok($$select public.social_feed_page(5)$$, '42501', null, 'ineligible members cannot page the feed');

select * from finish();
rollback;
