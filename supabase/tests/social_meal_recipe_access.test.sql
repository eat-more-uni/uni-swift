begin;
select no_plan();

create function pg_temp.m1_id(kind integer, n integer) returns uuid language sql immutable as $$
  select ('b1' || lpad(kind::text, 6, '0') || '-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.m1_viewer(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub', pg_temp.m1_id(1, n)::text, true);
$$;

insert into auth.users (id, email) select pg_temp.m1_id(1, n), 'm1-' || n || '@example.invalid' from generate_series(1, 4) n;
update uni_social_private.rollout set mode = 'open', rules_version = 1;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at)
  select pg_temp.m1_id(2, n), pg_temp.m1_id(1, n), 'm1_cook_' || n, 'M1 Cook ' || n, 1, now() from generate_series(1, 4) n;
insert into uni_social_private.relationships (low_id, high_id, requester_id, request_id, accepted)
  values (pg_temp.m1_id(2, 1), pg_temp.m1_id(2, 2), pg_temp.m1_id(2, 2), pg_temp.m1_id(9, 1), true);
insert into public.recipes (id, user_id, title, status)
  select pg_temp.m1_id(3, n), pg_temp.m1_id(1, 1), 'M1 kitchen ' || n, 'published' from generate_series(1, 4) n;
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions, is_public)
  select pg_temp.m1_id(4, n), pg_temp.m1_id(2, 1), pg_temp.m1_id(1, 1), pg_temp.m1_id(3, n), 'M1 recipe ' || n,
    array['Salt'], array['Stir'], n = 1 from generate_series(1, 4) n;
select set_config('uni.new_social_recipes', '', true);
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio, audience, recipe_title_disclosed)
  values (pg_temp.m1_id(5, 1), pg_temp.m1_id(2, 1), pg_temp.m1_id(4, 1), 1, 'public', false),
    (pg_temp.m1_id(5, 2), pg_temp.m1_id(2, 1), pg_temp.m1_id(4, 2), 1, 'public', false),
    (pg_temp.m1_id(5, 3), pg_temp.m1_id(2, 1), pg_temp.m1_id(4, 3), 1, 'friends', true),
    (pg_temp.m1_id(5, 4), pg_temp.m1_id(2, 1), pg_temp.m1_id(4, 4), 1, 'friends', false);
insert into storage.objects (bucket_id, name) select 'social-meals', pg_temp.m1_id(5, n)::text || '.jpg' from generate_series(1, 4) n;

select is((select count(*) from public.social_meals where published_with_recipe), 0::bigint, 'meals linked to earlier recipes are not marked simultaneous');
insert into public.recipes (id, user_id, title, status) values (pg_temp.m1_id(3, 5), pg_temp.m1_id(1, 1), 'M1 kitchen 5', 'published');
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions)
  values (pg_temp.m1_id(4, 5), pg_temp.m1_id(2, 1), pg_temp.m1_id(1, 1), pg_temp.m1_id(3, 5), 'M1 recipe 5', array['Salt'], array['Stir']);
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio) values (pg_temp.m1_id(5, 5), pg_temp.m1_id(2, 1), pg_temp.m1_id(4, 5), 1);
select is((select published_with_recipe from public.social_meals where id = pg_temp.m1_id(5, 5)), true, 'a recipe created in the same transaction marks the meal');
select is((select count(*) from public.social_meals where published_with_recipe), 1::bigint, 'only the simultaneous meal is marked');
insert into storage.objects (bucket_id, name) values ('social-meals', pg_temp.m1_id(5, 5)::text || '.jpg');

insert into uni_social_private.relationships (low_id, high_id, requester_id, request_id, accepted)
  values (pg_temp.m1_id(2, 2), pg_temp.m1_id(2, 3), pg_temp.m1_id(2, 3), pg_temp.m1_id(9, 2), true);
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio, audience, recipe_title_disclosed)
  values (pg_temp.m1_id(5, 6), pg_temp.m1_id(2, 2), pg_temp.m1_id(4, 4), 1, 'friends', true);
insert into public.recipes (id, user_id, title, status, origin, source_url, credit_name, credit_url)
  values (pg_temp.m1_id(3, 6), pg_temp.m1_id(1, 1), 'M1 kitchen 6', 'published', 'import',
    'https://www.example.invalid/m1', 'Example', 'https://www.example.invalid/m1');
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions, is_public)
  values (pg_temp.m1_id(4, 6), pg_temp.m1_id(2, 1), pg_temp.m1_id(1, 1), pg_temp.m1_id(3, 6), 'M1 recipe 6', array['Salt'], array['Stir'], false);
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio, audience)
  values (pg_temp.m1_id(5, 7), pg_temp.m1_id(2, 1), pg_temp.m1_id(4, 6), 1, 'friends'),
    (pg_temp.m1_id(5, 8), pg_temp.m1_id(2, 1), pg_temp.m1_id(4, 6), 1, 'public');

set local role authenticated;
set local storage.operation = 'storage.object.get_authenticated';

select pg_temp.m1_viewer(3);
select throws_ok($$select recipe_id from public.social_meals$$, '42501', null, 'a stranger cannot read recipe IDs from the meal table');
select throws_ok($$select recipe_id from public.social_meals where id = pg_temp.m1_id(5, 2)$$, '42501', null, 'a stranger cannot read a hidden recipe ID from its meal');
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 8)), 'readable', 'a tagged imported recipe is readable on a public meal');
select is((select recipe_id from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 8)), pg_temp.m1_id(4, 6), 'a tagged imported recipe exposes its ID');
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 6)), 'unavailable', 'another author''s disclosed title stays hidden');
select is((select title from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 6)), null::text, 'another author''s private title is not shown');
select pg_temp.m1_viewer(2);
select throws_ok($$select recipe_id from public.social_meals where id = pg_temp.m1_id(5, 3)$$, '42501', null, 'a friend cannot read a title-only recipe ID from its meal');
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 7)), 'readable', 'a tagged imported recipe is readable on a Friends meal');
select throws_ok($$select public.set_social_meal_title_disclosure(pg_temp.m1_id(5, 6), true)$$, 'P0002', null, 'a cook cannot disclose another author''s recipe title');
select pg_temp.m1_viewer(3);
select is((select count(*) from public.social_meals where id in (pg_temp.m1_id(5, 1), pg_temp.m1_id(5, 2))), 2::bigint, 'a stranger sees public meals even when a recipe is private');
select is_empty($$select id from public.social_meals where id in (pg_temp.m1_id(5, 3), pg_temp.m1_id(5, 4))$$, 'a stranger cannot read Friends meals');
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 1)), 'readable', 'a public recipe is readable');
select is((select recipe_id from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 1)), pg_temp.m1_id(4, 1), 'a readable recipe exposes its ID');
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 2)), 'unavailable', 'a private recipe is unavailable to a stranger');
select is((select recipe_id from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 2)), null::uuid, 'a hidden recipe leaks no ID');
select is((select title from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 2)), null::text, 'a hidden recipe leaks no title');
select is_empty($$select id from public.social_recipes where id = pg_temp.m1_id(4, 2)$$, 'the private recipe is not directly readable');
select is_empty($$select meal_id from public.social_meal_recipes where meal_id in (pg_temp.m1_id(5, 3), pg_temp.m1_id(5, 4))$$, 'a stranger gets no label for Friends meals');
select is((select count(*) from storage.objects where name = pg_temp.m1_id(5, 2)::text || '.jpg'), 1::bigint, 'a public meal photo is readable while its recipe is private');
select is_empty($$select name from storage.objects where name = pg_temp.m1_id(5, 3)::text || '.jpg'$$, 'a stranger cannot fetch Friends media');
select throws_ok($$select public.set_social_meal_title_disclosure(pg_temp.m1_id(5, 2), true)$$, 'P0002', null, 'only the cook can change disclosure');

select pg_temp.m1_viewer(2);
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 3)), 'title_only', 'a friend sees an explicitly disclosed title only');
select is((select title from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 3)), 'M1 recipe 3', 'the disclosed title is shown');
select is((select recipe_id from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 3)), null::uuid, 'a title-only recipe exposes no ID');
select is_empty($$select id from public.social_recipes where id = pg_temp.m1_id(4, 3)$$, 'a title-only recipe is not directly readable');
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 4)), 'unavailable', 'an undisclosed private recipe is unavailable to a friend');
select is((select title from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 4)), null::text, 'an undisclosed title is hidden');
select is((select count(*) from storage.objects where name = pg_temp.m1_id(5, 4)::text || '.jpg'), 1::bigint, 'a friend can fetch Friends media');

select pg_temp.m1_viewer(1);
select lives_ok($$select public.set_social_meal_title_disclosure(pg_temp.m1_id(5, 4), true)$$, 'the cook can disclose a title');
select pg_temp.m1_viewer(2);
select is((select title from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 4)), 'M1 recipe 4', 'the new disclosure applies at once');
select pg_temp.m1_viewer(1);
select lives_ok($$select public.set_social_meal_title_disclosure(pg_temp.m1_id(5, 4), false)$$, 'the cook can withdraw disclosure');
select pg_temp.m1_viewer(2);
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 4)), 'unavailable', 'withdrawn disclosure hides the title');

reset role;
update public.social_recipes set is_public = false where id = pg_temp.m1_id(4, 1);
set local role authenticated;
select pg_temp.m1_viewer(3);
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 1)), 'unavailable', 'a recipe that goes private becomes unavailable');
select is((select count(*) from public.social_meals where id = pg_temp.m1_id(5, 1)), 1::bigint, 'the meal stays visible after its recipe goes private');

reset role;
delete from public.social_recipes where id = pg_temp.m1_id(4, 2);
set local role authenticated;
select pg_temp.m1_viewer(3);
select is((select state from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 2)), 'unavailable', 'a deleted recipe leaves an unavailable label');
select is((select count(*) from public.social_meals where id = pg_temp.m1_id(5, 2)), 1::bigint, 'the meal survives recipe deletion');

reset role;
delete from public.social_meals where id = pg_temp.m1_id(5, 5);
set local role authenticated;
select pg_temp.m1_viewer(1);
select is((select count(*) from public.social_recipes where id = pg_temp.m1_id(4, 5)), 1::bigint, 'deleting a meal leaves the recipe visible on its own profile');

reset role;
delete from uni_social_private.relationships where low_id = pg_temp.m1_id(2, 1);
set local role authenticated;
set local storage.operation = 'storage.object.get_authenticated';
select pg_temp.m1_viewer(2);
select is_empty($$select id from public.social_meals where id = pg_temp.m1_id(5, 3)$$, 'unfriending hides the Friends meal');
select is_empty($$select meal_id from public.social_meal_recipes where meal_id = pg_temp.m1_id(5, 3)$$, 'unfriending removes the title label');
select is_empty($$select name from storage.objects where name = pg_temp.m1_id(5, 3)::text || '.jpg'$$, 'unfriending denies the photo');

reset role;
insert into uni_social_private.relationships (low_id, high_id, low_blocks)
  values (pg_temp.m1_id(2, 1), pg_temp.m1_id(2, 4), true) on conflict do nothing;
set local role authenticated;
select pg_temp.m1_viewer(4);
select is_empty($$select id from public.social_meals where id = pg_temp.m1_id(5, 1)$$, 'a blocked viewer cannot read a public meal');
select is_empty($$select name from storage.objects where name = pg_temp.m1_id(5, 1)::text || '.jpg'$$, 'a blocked viewer cannot fetch its photo');

select * from finish();
rollback;
