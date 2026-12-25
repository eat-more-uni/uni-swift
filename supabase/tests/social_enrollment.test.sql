begin;
select no_plan();

insert into auth.users (id, email, is_anonymous) values
  ('a1000000-0000-0000-0000-000000000001', 's1-first@example.invalid', false),
  ('a1000000-0000-0000-0000-000000000002', 's1-second@example.invalid', false),
  ('a1000000-0000-0000-0000-000000000003', 's1-legacy@example.invalid', false),
  ('a1000000-0000-0000-0000-000000000004', null, true);
insert into public.recipes (id, user_id, title) values
  ('a2000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000001', 'Existing Kitchen'),
  ('a2000000-0000-0000-0000-000000000002', 'a1000000-0000-0000-0000-000000000002', 'Staged-out Kitchen');
insert into public.social_profiles (user_id, handle, display_name)
  values ('a1000000-0000-0000-0000-000000000003', 's1_legacy', 'Legacy cook');
insert into storage.objects (bucket_id, name, owner_id) values
  ('social-avatars', 'a3000000-0000-0000-0000-000000000001.jpg', 'a1000000-0000-0000-0000-000000000001'),
  ('social-avatars', 'a3000000-0000-0000-0000-000000000002.jpg', 'a1000000-0000-0000-0000-000000000002');

set local role anon;
set local storage.operation = 'storage.object.get_authenticated';
select throws_ok('select id from public.social_profiles', '42501', null, 'anon cannot select public profile fields');
select throws_ok('select id from public.social_recipes', '42501', null, 'anon cannot select public recipe fields');
select throws_ok('select id from public.social_meals', '42501', null, 'anon cannot select meals');
select throws_ok('select public.social_access()', '42501', null, 'anon cannot query enrollment');
select throws_ok($$select public.enroll_social_member('s1_anon', 'Anon', 1)$$, '42501', null, 'anon cannot enroll');
select is_empty($$select name from storage.objects where bucket_id in ('social-meals', 'social-avatars')$$,
  'anon cannot fetch social photos');
reset role;

set local role authenticated;
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000001';
select is(public.social_access()->>'status', 'needs_enrollment', 'a never-enrolled account can enroll straight after migration');
reset role;
select results_eq('select mode, rules_version from uni_social_private.rollout', $$values ('open'::text, 1)$$, 'migrations open the rollout');
update uni_social_private.rollout set mode = 'disabled';

set local role authenticated;
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000001';
select is(public.social_access()->>'status', 'disabled', 'switching off blocks access');
select throws_ok($$select public.enroll_social_member('s1_first', 'First', 1)$$, '42501', null, 'off blocks enrollment');
select results_eq('select title from public.recipes', $$values ('Existing Kitchen'::text)$$, 'off leaves private Kitchen');
reset role;

update uni_social_private.rollout set mode = 'allowlist', rules_version = 1;
insert into uni_social_private.allowlist (user_id) values ('a1000000-0000-0000-0000-000000000001');
set local role authenticated;
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000002';
select is(public.social_access()->>'status', 'staged_out', 'signed-in outsider is staged out');
select throws_ok($$select public.enroll_social_member('s1_second', 'Second', 1)$$, '42501', null, 'staged-out account cannot enroll');
select results_eq('select title from public.recipes', $$values ('Staged-out Kitchen'::text)$$, 'staging leaves private Kitchen');
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000001';
select is(public.social_access(), '{"status":"needs_enrollment","rules_version":1}'::jsonb, 'staging admits a new account to onboarding');
select is_empty('select id from public.social_profiles', 'onboarding is not read access');
select throws_ok($$select public.set_social_audience_defaults('private', 'friends')$$, '42501', null, 'incomplete account cannot set defaults');
select throws_ok($$select public.enroll_social_member('s1_first', 'First', null)$$, '22023', null, 'acceptance is required');
select throws_ok($$select public.enroll_social_member('s1_first', 'First', 2)$$, '22023', null, 'acceptance must name the presented version');
select throws_ok($$select public.enroll_social_member('bad handle', 'First', 1)$$, '23514', null, 'invalid handle rejected');
select throws_ok($$select public.enroll_social_member('s1_first', '   ', 1)$$, '23514', null, 'empty display name rejected');
select throws_ok($$select public.enroll_social_member('s1_first', 'First', 1, 'a3000000-0000-0000-0000-000000000002.jpg')$$,
  '22023', null, 'a different account’s avatar cannot be claimed');
select lives_ok($$select public.enroll_social_member(' S1_First ', ' First Cook ', 1, 'a3000000-0000-0000-0000-000000000001.jpg')$$,
  'allowlisted cook enrolls without an invitation');
select is(public.social_access()->>'status', 'eligible', 'acceptance grants access');
select results_eq('select handle, display_name, avatar_path, recipe_audience_default, meal_audience_default from public.my_social_profile',
  $$values ('s1_first'::text, 'First Cook'::text, 'a3000000-0000-0000-0000-000000000001.jpg'::text, 'public'::text, 'public'::text)$$,
  'enrollment trims identity, attaches only the owned avatar and defaults to Public/Public');
select results_eq($$select name from storage.objects where bucket_id = 'social-avatars'$$,
  $$values ('a3000000-0000-0000-0000-000000000001.jpg'::text)$$, 'only the linked avatar is downloadable');
set local storage.operation = 'storage.object.sign';
select is_empty($$select name from storage.objects where bucket_id = 'social-avatars'$$, 'members cannot mint avatar URLs');
set local storage.operation = 'storage.object.sign_many';
select is_empty($$select name from storage.objects where bucket_id = 'social-avatars'$$, 'members cannot mint avatar URLs in bulk');
select throws_ok($$select public.set_social_audience_defaults('friends', 'private')$$, '23514', null, 'each audience has its own domain');
select lives_ok($$select public.set_social_audience_defaults('private', 'friends')$$, 'member edits future defaults');
select is(public.enroll_social_member('different', 'Different', 1), (select id from public.my_social_profile), 'retry returns the original member');
reset role;
set local request.jwt.claim.sub = '';
set local role authenticated;
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000001';
select results_eq('select handle, recipe_audience_default, meal_audience_default from public.my_social_profile',
  $$values ('s1_first'::text, 'private'::text, 'friends'::text)$$, 'defaults and identity survive re-authentication and replay');
reset role;
select is_empty('select id from public.social_recipes', 'enrollment and defaults never publish existing Kitchen items');
select is_empty('select id from public.social_meals', 'enrollment and defaults never create posts');

update uni_social_private.rollout set mode = 'open';
set local role authenticated;
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000004';
select is(public.social_access()->>'status', 'signed_out', 'Supabase guest auth is not membership');
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000003';
select is(public.social_access()->>'status', 'needs_enrollment', 'legacy invite profile is not rules acceptance');
select is_empty('select id from public.my_social_profile', 'old clients do not read legacy profiles as admission');
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000002';
select throws_ok($$select public.enroll_social_member('S1_FIRST', 'Second', 1)$$, '23505', null, 'the normalized handle is globally unique');
select lives_ok($$select public.enroll_social_member('s1_second', 'Second', 1)$$, 'open rollout supports self-enrollment without an avatar');
reset role;

update public.social_profiles set suspended_at = now() where handle = 's1_first';
set local role authenticated;
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000002';
select results_eq('select handle from public.social_profiles', $$values ('s1_second'::text)$$, 'eligible viewers cannot read suspended or unaccepted authors');
set local storage.operation = 'storage.object.get_authenticated';
select is_empty($$select name from storage.objects where bucket_id = 'social-avatars'$$, 'suspension hides direct avatar downloads');
set local request.jwt.claim.sub = 'a1000000-0000-0000-0000-000000000001';
select is(public.social_access()->>'status', 'suspended', 'suspension takes precedence over an accepted profile');
select throws_ok($$select public.enroll_social_member('s1_first', 'First', 1)$$, '42501', null, 'retry cannot lift suspension');
reset role;
set local role service_role;
select throws_ok($$select public.publish_social_meal('a1000000-0000-0000-0000-000000000001', null, null, null, null, 1, null)$$,
  '42501', null, 'publisher rechecks suspended actor at the DB');
select throws_ok('insert into public.social_meals default values', '42501', null, 'legacy service writes cannot bypass the publisher');
reset role;

update public.social_profiles set suspended_at = null where handle = 's1_first';
update uni_social_private.rollout set rules_version = 2;
set local role authenticated;
select is(public.social_access()->>'status', 'needs_enrollment', 'new rules invalidate old acceptance');
select throws_ok($$select public.enroll_social_member('s1_first', 'First', 1)$$, '22023', null, 'stale retries cannot accept new rules');
select lives_ok($$select public.enroll_social_member('s1_first', 'First', 2)$$, 'existing cook can accept the new version');
select results_eq('select recipe_audience_default, meal_audience_default from public.my_social_profile',
  $$values ('private'::text, 'friends'::text)$$, 'accepting a new rules version retains preferences');
reset role;
update uni_social_private.rollout set mode = 'disabled';
set local role authenticated;
select is_empty('select id from public.my_social_profile', 'switch-off clears even an accepted own profile');
select is_empty('select id from public.social_profiles', 'switch-off hides the social directory');
select is_empty($$select name from storage.objects where bucket_id = 'social-avatars'$$, 'switch-off stops direct avatar downloads');
select results_eq('select title from public.recipes', $$values ('Existing Kitchen'::text)$$, 'switch-off preserves Kitchen after enrollment');
reset role;
set local role service_role;
select is(public.social_meal_recipe_preview('a1000000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000001'),
  null::jsonb, 'switch-off closes the old service preview');
select throws_ok($$select public.publish_social_meal('a1000000-0000-0000-0000-000000000001', null, null, null, null, 1, null)$$,
  '42501', null, 'switch-off closes the old service publisher');
reset role;
select * from finish();
rollback;
