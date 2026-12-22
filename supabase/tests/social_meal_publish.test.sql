begin;
select no_plan();

-- Small, readable IDs for this transaction's fixtures.
create function pg_temp.meal_test_id(n int) returns uuid language sql immutable
as $$ select ('10000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.post_meal(actor int, meal int, shared int, kitchen int, caption text default null,
  ratio real default 1, preview jsonb default '{"title":"Lunch","ingredients":["Bread","Tomatoes"],"instructions":["Toast.","Serve."]}')
returns uuid language sql as $$
  select public.publish_social_meal(pg_temp.meal_test_id(actor), pg_temp.meal_test_id(meal),
    pg_temp.meal_test_id(shared), pg_temp.meal_test_id(kitchen), caption, ratio,
    case when kitchen is not null then preview end)
$$;

insert into auth.users (id, email) values
  (pg_temp.meal_test_id(1), 'meal-a@example.invalid'), (pg_temp.meal_test_id(2), 'meal-b@example.invalid'),
  (pg_temp.meal_test_id(3), 'meal-uninvited@example.invalid');
update uni_social_private.rollout set mode = 'open', rules_version = 1;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at) values
  (pg_temp.meal_test_id(11), pg_temp.meal_test_id(1), 'meal_a', 'Meal A', 1, now()),
  (pg_temp.meal_test_id(12), pg_temp.meal_test_id(2), 'meal_b', 'Meal B', 1, now());
insert into public.recipes (id, user_id, title, notes, status) values
  (pg_temp.meal_test_id(21), pg_temp.meal_test_id(1), 'Lunch', 'Private note', 'published'),
  (pg_temp.meal_test_id(22), pg_temp.meal_test_id(2), 'Other kitchen', null, 'published'),
  (pg_temp.meal_test_id(23), pg_temp.meal_test_id(1), 'Incomplete recipe', null, 'published'),
  (pg_temp.meal_test_id(24), pg_temp.meal_test_id(1), 'Draft', null, 'draft');
insert into public.recipe_ingredients (recipe_id, user_id, position, text) values
  (pg_temp.meal_test_id(21), pg_temp.meal_test_id(1), 1, ' Tomatoes '),
  (pg_temp.meal_test_id(21), pg_temp.meal_test_id(1), 0, ' Bread '),
  (pg_temp.meal_test_id(21), pg_temp.meal_test_id(1), 2, ' '),
  (pg_temp.meal_test_id(21), pg_temp.meal_test_id(2), 3, 'Not the owner');
insert into public.recipe_instructions (recipe_id, user_id, position, text) values
  (pg_temp.meal_test_id(21), pg_temp.meal_test_id(1), 1, ' Serve. '),
  (pg_temp.meal_test_id(21), pg_temp.meal_test_id(1), 0, ' Toast. ');
insert into storage.objects (bucket_id, name) select 'social-meals', pg_temp.meal_test_id(n)::text || '.jpg'
from generate_series(31, 35) n;

set local role anon;
select is((select count(*) from storage.objects where bucket_id = 'social-meals'), 0::bigint, 'pending photos are not public');
select throws_ok('select pg_temp.post_meal(1,31,null,21)', '42501', null, 'anonymous caller cannot invoke publisher');
select throws_ok('select public.social_meal_recipe_preview(pg_temp.meal_test_id(1), pg_temp.meal_test_id(21))',
  '42501', null, 'anonymous caller cannot run the private projection');
reset role;
set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000001';
select throws_ok('select pg_temp.post_meal(1,31,null,21)', '42501', null, 'authenticated app cannot invoke the service publisher');
select throws_ok('select public.social_meal_recipe_preview(pg_temp.meal_test_id(1), pg_temp.meal_test_id(21))',
  '42501', null, 'authenticated client cannot run the service projection');
reset role;

set local role service_role;
select is(public.social_meal_recipe_preview(pg_temp.meal_test_id(1), pg_temp.meal_test_id(21)),
  '{"title":"Lunch","ingredients":["Bread","Tomatoes"],"instructions":["Toast.","Serve."]}'::jsonb,
  'preview contains only the owner’s trim-normalized ordered public fields');
select is(public.social_meal_recipe_preview(pg_temp.meal_test_id(2), pg_temp.meal_test_id(21)),
  null::jsonb, 'preview cannot read someone else’s Kitchen');
select throws_ok('select pg_temp.post_meal(3,31,null,21)', '42501', null, 'trusted caller still needs an eligible actor');
select throws_ok('select pg_temp.post_meal(1,31,null,null)', '22023', null, 'cannot publish without a recipe');
select throws_ok('select pg_temp.post_meal(1,31,41,21)', '22023', null, 'cannot supply two recipes');
select throws_ok('select pg_temp.post_meal(1,31,null,21,preview => null)', '22023', null, 'a private recipe requires explicit preview confirmation');
select throws_ok('select pg_temp.post_meal(1,36,null,21)', '22023', null, 'cannot publish without a staged photo');
select throws_ok('select pg_temp.post_meal(2,31,null,21)', 'P0002', null, 'an invite cannot publish another private recipe');
select throws_ok('select pg_temp.post_meal(1,31,null,23)', '23514', null, 'an incomplete recipe cannot be shared');
select throws_ok('select pg_temp.post_meal(1,31,null,24)', 'P0002', null, 'a draft cannot be shared');
select throws_ok('select pg_temp.post_meal(1,31,null,21,null,10)', '23514', null, 'invalid photo geometry fails the whole write');
select throws_ok($$select pg_temp.post_meal(1,34,null,21,preview =>
  '{"title":"Lunch","ingredients":["Bread"],"instructions":["Toast.","Serve."]}')$$,
  '23514', 'The public recipe preview changed; review it again', 'an unconfirmed ingredient change blocks publication');
select is((select count(*) from public.social_recipes), 0::bigint, 'failed meal did not publish a private recipe');
select is(pg_temp.post_meal(1,31,null,21,' Lunch today '), pg_temp.meal_test_id(31), 'a cook can explicitly share a recipe with a meal');
select is(pg_temp.post_meal(1,31,null,21,'Lunch today'), pg_temp.meal_test_id(31), 'a repeated request returns the original meal ID');
select throws_ok($$select pg_temp.post_meal(1,31,null,21,'Lunch today',preview => '{}')$$,
  '23505', null, 'a retry cannot confirm a different preview');
select throws_ok('select pg_temp.post_meal(1,31,null,21,''Changed'')', '23505', null, 'changed submission cannot reuse an existing meal ID');
select throws_ok('select pg_temp.post_meal(2,31,null,22)', '23505', null, 'another cook cannot reuse an existing meal ID');
select throws_ok($$select public.publish_social_meal(pg_temp.meal_test_id(1), pg_temp.meal_test_id(31),
  (select id from public.social_recipes where source_recipe_id = pg_temp.meal_test_id(21)),
  null, 'Lunch today', 1, null)$$, '23505', null, 'a retry cannot switch from Kitchen confirmation to linking');
reset role;
update public.social_recipes set title = 'Lunch updated' where source_recipe_id = pg_temp.meal_test_id(21);
set local role service_role;
select is(public.social_meal_recipe_preview(pg_temp.meal_test_id(1), pg_temp.meal_test_id(21)),
  '{"title":"Lunch updated","ingredients":["Bread","Tomatoes"],"instructions":["Toast.","Serve."]}'::jsonb,
  'an already-shared Kitchen recipe previews the current public snapshot, not the private original');
select lives_ok('select pg_temp.post_meal(1,31,null,21,''Lunch today'')',
  'a lost response can be retried after the public recipe changes');
select throws_ok($$select pg_temp.post_meal(1,31,null,21,'Lunch today',preview =>
  '{"title":"Lunch updated","ingredients":["Bread","Tomatoes"],"instructions":["Toast.","Serve."]}')$$,
  '23505', null, 'a retry cannot replace the original confirmation with the edited public recipe');
reset role;
update public.social_recipes set title = 'Lunch' where source_recipe_id = pg_temp.meal_test_id(21);
set local role service_role;
select throws_ok('select pg_temp.post_meal(2,32,21,null)', '23503', null, 'a private ID is not a shared recipe ID');
set local extra_float_digits = 3;
select is(public.publish_social_meal(pg_temp.meal_test_id(2), pg_temp.meal_test_id(32),
  (select id from public.social_recipes where source_recipe_id = pg_temp.meal_test_id(21)),
  null, ' ', 0.75342167, null), pg_temp.meal_test_id(32), 'another cook can link the shared original');
set local extra_float_digits = 0;
select is(public.publish_social_meal(pg_temp.meal_test_id(2), pg_temp.meal_test_id(32),
  (select id from public.social_recipes where source_recipe_id = pg_temp.meal_test_id(21)),
  null, null, 0.75342167, null), pg_temp.meal_test_id(32), 'replay is independent of session float formatting');
reset extra_float_digits;
select throws_ok($$select public.publish_social_meal(pg_temp.meal_test_id(1), pg_temp.meal_test_id(32),
  (select id from public.social_recipes where source_recipe_id = pg_temp.meal_test_id(21)),
  null, null, 0.75342167, null)$$, '23505', null, 'identical replay inputs cannot be reused by a different cook');
select throws_ok($$select public.publish_social_meal(pg_temp.meal_test_id(2), pg_temp.meal_test_id(32),
  (select id from public.social_recipes where source_recipe_id = pg_temp.meal_test_id(21)),
  null, null, 1, null)$$, '23505', null, 'a retry cannot change photo geometry');
select throws_ok($$select pg_temp.post_meal(1,33,null,21,preview =>
  '{"title":"A newer version","ingredients":["Bread","Tomatoes"],"instructions":["Toast.","Serve."]}')$$,
  '23514', 'The public recipe preview changed; review it again', 'existing shared original cannot silently replace a different confirmed preview');
select is(pg_temp.post_meal(1,33,null,21), pg_temp.meal_test_id(33), 'another meal can reuse the same original');
select is((select count(*) from public.social_recipes), 1::bigint, 'linking and reposting did not create copies');
reset role;

set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000001';
set local storage.operation = 'storage.object.get_authenticated';
select throws_ok('select request_digest from public.social_meal_submissions', '42501', null,
  'the cook cannot access submission metadata through the app');
select results_eq('select title, ingredients, instructions from public.social_recipes',
  $$values ('Lunch'::text, array['Bread','Tomatoes'], array['Toast.','Serve.'])$$,
  'public snapshot includes only valid, ordered lines owned by the original cook');
select is((select caption from public.social_meals where id = pg_temp.meal_test_id(32)), null::text, 'caption is optional, not the recipe');
select is((select count(*) from public.social_meals), 3::bigint, 'retry did not create a second post');
select is((select count(*) from storage.objects where bucket_id = 'social-meals'), 3::bigint, 'only posted meal photos become public');
reset role;

delete from public.social_recipes where source_recipe_id = pg_temp.meal_test_id(21);
set local role service_role;
select throws_ok('select pg_temp.post_meal(1,31,null,21,''Lunch today'')', '23505', null,
  'a replay does not republish a meal after its recipe is withdrawn');
reset role;

select * from finish();
rollback;
