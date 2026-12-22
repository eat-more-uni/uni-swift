begin;
select no_plan();

insert into auth.users (id, email, is_anonymous) values
  ('b1000000-0000-0000-0000-000000000001', 'p1-new@example.invalid', false),
  ('b1000000-0000-0000-0000-000000000002', 'p1-member@example.invalid', false),
  ('b1000000-0000-0000-0000-000000000003', 'p1-out@example.invalid', false);
insert into public.social_profiles (user_id, handle, display_name)
  values ('b1000000-0000-0000-0000-000000000002', 'p1_member', 'Member');

update uni_social_private.rollout set mode = 'allowlist', rules_version = 1;
insert into uni_social_private.allowlist (user_id) values
  ('b1000000-0000-0000-0000-000000000001'),
  ('b1000000-0000-0000-0000-000000000002');

set local role authenticated;
set local storage.operation = 'storage.object.create';

set local request.jwt.claim.sub = 'b1000000-0000-0000-0000-000000000001';
select is(public.social_access()->>'status', 'needs_enrollment', 'new cook needs enrollment');
select is(public.social_access()->'existing_identity', null::jsonb, 'new cook has no existing identity');
select lives_ok($$insert into storage.objects (bucket_id, name, owner_id)
  values ('social-avatars', 'b3000000-0000-0000-0000-000000000001.jpg', 'b1000000-0000-0000-0000-000000000001')$$,
  'needs_enrollment may stage an avatar owned by themselves');
select throws_ok($$insert into storage.objects (bucket_id, name, owner_id)
  values ('social-avatars', 'b3000000-0000-0000-0000-000000000002.jpg', 'b1000000-0000-0000-0000-000000000002')$$,
  '42501', null, 'needs_enrollment cannot stage for another owner');
select throws_ok($$insert into storage.objects (bucket_id, name, owner_id)
  values ('social-avatars', 'not-a-uuid.png', 'b1000000-0000-0000-0000-000000000001')$$,
  '42501', null, 'staged avatar name must be uuid.jpg');

set local request.jwt.claim.sub = 'b1000000-0000-0000-0000-000000000002';
select is(public.social_access()->>'status', 'needs_enrollment', 'legacy profile without acceptance needs enrollment');
select is(public.social_access()->'existing_identity'->>'handle', 'p1_member', 'returning cook sees existing identity');
select lives_ok($$select public.enroll_social_member('p1_member', 'Member', 1)$$,
  'returning cook accepts the rules');
select is(public.social_access()->>'status', 'eligible', 'returning cook is now a member');
select throws_ok($$insert into storage.objects (bucket_id, name, owner_id)
  values ('social-avatars', 'b3000000-0000-0000-0000-000000000004.jpg', 'b1000000-0000-0000-0000-000000000002')$$,
  '42501', null, 'eligible member cannot use onboarding avatar staging');

set local request.jwt.claim.sub = 'b1000000-0000-0000-0000-000000000003';
select is(public.social_access()->>'status', 'staged_out', 'outsider is staged out');
select throws_ok($$insert into storage.objects (bucket_id, name, owner_id)
  values ('social-avatars', 'b3000000-0000-0000-0000-000000000003.jpg', 'b1000000-0000-0000-0000-000000000003')$$,
  '42501', null, 'staged-out user cannot stage an avatar');
reset role;

select * from finish();
rollback;
