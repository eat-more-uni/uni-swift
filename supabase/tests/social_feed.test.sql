begin;
select no_plan();

insert into auth.users (id, email) values
  ('10000000-0000-0000-0000-000000000001', 'social-a@example.invalid'),
  ('10000000-0000-0000-0000-000000000002', 'social-b@example.invalid'),
  ('10000000-0000-0000-0000-000000000003', 'social-uninvited@example.invalid');

insert into public.recipes (id, user_id, title, notes) values
  ('20000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'Kitchen A', 'Private note'),
  ('20000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 'Kitchen B', null);

set local role service_role;
insert into public.social_profiles (id, user_id, handle, display_name) values
  ('30000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'cook_a', 'Cook A'),
  ('30000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 'cook_b', 'Cook B');
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions) values
  ('40000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001',
   '10000000-0000-0000-0000-000000000001', '20000000-0000-0000-0000-000000000001',
   'Public salad', array['Lettuce'], array['Toss.']);
select throws_ok($$
  insert into public.social_recipes (profile_id, user_id, source_recipe_id, title, ingredients, instructions)
  values ('30000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001',
          '20000000-0000-0000-0000-000000000002', 'Not owned', array['Lettuce'], array['Toss.'])
$$, '23503', null, 'publication must belong to the owner of the source');
select throws_ok($$
  insert into public.social_meals (profile_id, recipe_id, photo_ratio)
  values ('30000000-0000-0000-0000-000000000002', null, 1)
$$, '23502', null, 'a meal cannot be posted without a shared recipe');
select throws_ok($$
  insert into public.social_meals (profile_id, recipe_id, photo_ratio)
  values ('30000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000001', 1)
$$, '23503', null, 'a private Kitchen ID is not a shared recipe');
select throws_ok($$
  insert into public.social_meals (profile_id, recipe_id, photo_ratio)
  values ('30000000-0000-0000-0000-000000000002', '40000000-0000-0000-0000-000000000001', -1)
$$, '23514', null, 'malformed image geometry is not accepted');
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio) values
  ('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002',
   '40000000-0000-0000-0000-000000000001', 0.75);
reset role;

insert into storage.objects (bucket_id, name) values
  ('social-meals', '50000000-0000-0000-0000-000000000001.jpg'),
  ('social-meals', '50000000-0000-0000-0000-000000000002.jpg'),
  ('recipe-covers', '10000000-0000-0000-0000-000000000001/cover.jpg');

set local role anon;
select results_eq($$
  select cook.display_name, recipe.title, meal.photo_path from public.social_meals meal
  join public.social_profiles cook on cook.id = meal.profile_id
  join public.social_recipes recipe on recipe.id = meal.recipe_id
  where meal.id = '50000000-0000-0000-0000-000000000001'
$$, $$values ('Cook B'::text, 'Public salad'::text, '50000000-0000-0000-0000-000000000001.jpg'::text)$$,
'an anonymous reader can join the meal to its cook and shared recipe');
select results_eq($$
  select cook.display_name, recipe.ingredients from public.social_recipes recipe
  join public.social_profiles cook on cook.id = recipe.profile_id
  where recipe.id = '40000000-0000-0000-0000-000000000001'
$$, $$values ('Cook A'::text, array['Lettuce'])$$, 'the recipe attributes the original cook separately from the meal');
select results_eq($$
  select name from storage.objects where bucket_id in ('recipe-covers', 'social-meals')
$$, $$values ('50000000-0000-0000-0000-000000000001.jpg'::text)$$,
'only the attached public meal photo is readable, not an upload in progress or a Kitchen cover');
select throws_ok('select user_id from public.social_profiles', '42501', null, 'public profiles hide auth IDs');
select throws_ok('select source_recipe_id from public.social_recipes', '42501', null, 'public recipes hide private source IDs');
select throws_ok('select * from public.my_social_profile', '42501', null, 'anonymous readers cannot resolve an account mapping');
select throws_ok('select * from public.recipes', '42501', null, 'public readers cannot access private recipes');
select throws_ok('select * from public.social_bookmarks', '42501', null, 'saved recipes are not public');
reset role;

set local role authenticated;
set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000003';
select is((select count(*) from public.my_social_profile), 0::bigint, 'an uninvited reader has no social profile');
select is((select count(*) from public.social_meals where id = '50000000-0000-0000-0000-000000000001'),
  1::bigint, 'uninvited readers can still browse');
select throws_ok($$
  insert into public.social_profiles (user_id, handle, display_name)
  values ('10000000-0000-0000-0000-000000000003', 'fake', 'Fake')
$$, '42501', null, 'readers cannot invite themselves');
select throws_ok($$
  insert into public.social_bookmarks (user_id, recipe_id)
  values ('10000000-0000-0000-0000-000000000003', '40000000-0000-0000-0000-000000000001')
$$, '23503', null, 'bookmarking is invite gated');

set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000002';
select results_eq('select handle from public.my_social_profile', $$values ('cook_b'::text)$$, 'my profile resolves only the caller');
select is((select count(*) from public.recipes where title = 'Kitchen A'), 0::bigint, 'another cook cannot read the private source');
select throws_ok('update public.social_recipes set title = ''Edited by saver''', '42501', null, 'a saved original cannot be edited');
select throws_ok($$
  insert into public.social_meals (profile_id, recipe_id, photo_ratio)
  values ('30000000-0000-0000-0000-000000000002', '40000000-0000-0000-0000-000000000001', 1)
$$, '42501', null, 'even an invited cook needs the server to publish');
select throws_ok($$
  insert into storage.objects (bucket_id, name) values ('social-meals', 'client.jpg')
$$, '42501', null, 'clients cannot upload directly to the social photo bucket');
select throws_ok($$
  insert into public.social_bookmarks (user_id, recipe_id)
  values ('10000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001')
$$, '42501', null, 'an invite does not permit saving as another account');
insert into public.social_bookmarks (user_id, recipe_id) values
  ('10000000-0000-0000-0000-000000000002', '40000000-0000-0000-0000-000000000001');
insert into public.social_bookmarks (user_id, recipe_id) values
  ('10000000-0000-0000-0000-000000000002', '40000000-0000-0000-0000-000000000001')
  on conflict (user_id, recipe_id) do nothing;
select results_eq($$
  select recipe.title from public.social_bookmarks saved
  join public.social_recipes recipe on recipe.id = saved.recipe_id
  where recipe.id = '40000000-0000-0000-0000-000000000001'
$$, $$values ('Public salad'::text)$$, 'repeating Save references the same original exactly once');
select is((select count(*) from public.recipes where user_id = '10000000-0000-0000-0000-000000000002'),
  1::bigint, 'saving did not make a copy in Kitchen');

set local request.jwt.claim.sub = '10000000-0000-0000-0000-000000000001';
select is((select count(*) from public.social_bookmarks), 0::bigint, 'the original cook cannot see the other cook’s bookmarks');
delete from public.social_bookmarks;
reset role;
select is((select count(*) from public.social_bookmarks), 1::bigint, 'another cook cannot remove the bookmark');

delete from public.recipes where id = '20000000-0000-0000-0000-000000000001';
set local role anon;
select is((select count(*) from public.social_meals where id = '50000000-0000-0000-0000-000000000001'),
  0::bigint, 'a meal cannot remain public when its recipe is gone');
select is((select count(*) from storage.objects where bucket_id = 'social-meals' and name = '50000000-0000-0000-0000-000000000001.jpg'),
  0::bigint, 'an unlinked meal photo stops being readable');
reset role;
select is((select count(*) from public.social_meals where id = '50000000-0000-0000-0000-000000000001' and recipe_id is null),
  1::bigint, 'withdrawing a recipe preserves the other cook’s meal in storage, hidden from the feed');
select is((select count(*) from public.social_bookmarks where recipe_id = '40000000-0000-0000-0000-000000000001'),
  0::bigint, 'the reference cannot outlive its original');
select * from finish();
rollback;
