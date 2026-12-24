begin;
select no_plan();

create function pg_temp.i1_user(n integer) returns uuid language sql immutable as $$
  select ('e1010000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.i1_cook(n integer) returns uuid language sql immutable as $$
  select ('e1020000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.i1_viewer(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub', pg_temp.i1_user(n)::text, true);
$$;

insert into auth.users (id, email)
  select pg_temp.i1_user(n), 'i1-' || n || '@example.invalid' from generate_series(1, 6) n;
update uni_social_private.rollout set mode = 'open', rules_version = 1;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at)
  select pg_temp.i1_cook(n), pg_temp.i1_user(n), 'i1_cook_' || n, 'I1 Cook ' || n, 1, now()
  from generate_series(1, 6) n;
insert into public.recipes (id, user_id, title)
  values ('e1030000-0000-0000-0000-000000000001', pg_temp.i1_user(1), 'I1 private kitchen');
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions)
  values ('e1040000-0000-0000-0000-000000000001', pg_temp.i1_cook(1), pg_temp.i1_user(1),
    'e1030000-0000-0000-0000-000000000001', 'I1 public recipe', array['Salt'], array['Stir']);
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio, audience)
  values ('e1050000-0000-0000-0000-000000000001', pg_temp.i1_cook(1), 'e1040000-0000-0000-0000-000000000001', 1, 'friends');

set local role anon;
select throws_ok($$select public.create_social_invite()$$, '42501', null, 'anon cannot create invites');
select throws_ok($$select public.preview_social_invite('abc')$$, '42501', null, 'anon cannot preview invites');
select throws_ok($$select public.redeem_social_invite('abc')$$, '42501', null, 'anon cannot redeem invites');
reset role;

set local role authenticated;
select throws_ok('select * from uni_social_private.invites', '42501', null, 'authenticated cannot read invites directly');
select throws_ok('insert into uni_social_private.invites default values', '42501', null, 'authenticated cannot write invites directly');

select pg_temp.i1_viewer(1);
select public.create_social_invite()->>'token' as good_token \gset
select is(length(:'good_token'), 64, 'token is 64 characters');
select public.create_social_invite()->>'token' as expiring_token \gset
select public.create_social_invite()->>'token' as self_token \gset
select is(public.preview_social_invite(:'self_token'), null::jsonb, 'inviter previews nothing from their own link');
select throws_ok(format($$select public.redeem_social_invite(%L)$$, :'self_token'), 'P0002', null, 'self redemption is unavailable');

reset role;
select is((select count(*) from uni_social_private.invites where token_hash = uni_social_private.invite_hash(:'good_token')), 1::bigint, 'stored by hash');
select is((select count(*) from uni_social_private.invites where encode(token_hash, 'hex') = :'good_token'), 0::bigint, 'plain token is not stored');
update uni_social_private.invites set expires_at = now() - interval '1 second', created_at = now() - interval '1 day'
  where token_hash = uni_social_private.invite_hash(:'expiring_token');
set local role authenticated;

select pg_temp.i1_viewer(2);
select is(public.preview_social_invite(:'good_token'), jsonb_build_object('handle', 'i1_cook_1', 'display_name', 'I1 Cook 1'), 'preview shows only the inviter name');
select is(public.preview_social_invite(:'good_token'), jsonb_build_object('handle', 'i1_cook_1', 'display_name', 'I1 Cook 1'), 'preview can repeat');
reset role;
select is((select count(*) from uni_social_private.relationships where low_id in (pg_temp.i1_cook(1), pg_temp.i1_cook(2)) and high_id in (pg_temp.i1_cook(1), pg_temp.i1_cook(2))), 0::bigint, 'preview creates no relationship');
select is((select count(*) from uni_social_private.invites where redeemed_at is not null), 0::bigint, 'preview does not spend the invite');
set local role authenticated;
select pg_temp.i1_viewer(2);
select is(public.preview_social_invite('does-not-exist'), null::jsonb, 'unknown token previews nothing');
select is(public.preview_social_invite(:'expiring_token'), null::jsonb, 'expired token previews nothing');
select throws_ok(format($$select public.redeem_social_invite(%L)$$, :'expiring_token'), 'P0002', null, 'expired token cannot be redeemed');
select throws_ok($$select public.redeem_social_invite('does-not-exist')$$, 'P0002', null, 'unknown token cannot be redeemed');

select is(public.redeem_social_invite(:'good_token')->>'state', 'outgoing', 'unverified redeemer only creates a pending request');
select throws_ok(format($$select public.redeem_social_invite(%L)$$, :'good_token'), 'P0002', null, 'replay is unavailable');
select is_empty('select id from public.social_meals', 'pending redeemer cannot read Friends meals');

select pg_temp.i1_viewer(3);
select throws_ok(format($$select public.redeem_social_invite(%L)$$, :'good_token'), 'P0002', null, 'a forwarded second redeemer cannot reuse a spent link');
select is(public.preview_social_invite(:'good_token'), null::jsonb, 'spent link previews nothing');
select is_empty('select id from public.social_meals', 'forwarded recipient cannot read Friends meals');

select pg_temp.i1_viewer(1);
select is(public.list_social_connections('incoming')->>'incoming_count', '1', 'inviter sees one ordinary incoming request');
select is((public.list_social_connections('incoming')->'items'->0)->>'id', pg_temp.i1_cook(2)::text, 'request is from the redeemer');
select is_empty('select id from public.social_meals where profile_id = pg_temp.i1_cook(2)', 'inviter reads nothing extra before confirming');

select pg_temp.i1_viewer(2);
select is_empty('select id from public.social_meals where audience = ''friends''', 'friends media stays hidden until the inviter accepts');
select pg_temp.i1_viewer(1);
select (public.list_social_connections('incoming')->'items'->0)->>'request_id' as pending_request \gset
select is(public.change_social_relationship(pg_temp.i1_cook(2), 'accept', :'pending_request'::uuid)->>'state', 'friends', 'inviter confirms through the ordinary request');
select pg_temp.i1_viewer(2);
select is((select count(*) from public.social_meals where audience = 'friends'), 1::bigint, 'Friends meal is readable after the inviter accepts');

select pg_temp.i1_viewer(1);
select public.create_social_invite()->>'token' as race_token \gset
select public.create_social_invite()->>'token' as friend_token \gset
select pg_temp.i1_viewer(2);
select is(public.redeem_social_invite(:'friend_token')->>'state', 'friends', 'an existing friend keeps the friends state and spends the invite');

select pg_temp.i1_viewer(4);
select public.change_social_relationship(pg_temp.i1_cook(1), 'block');
select is(public.preview_social_invite(:'race_token'), null::jsonb, 'a blocker sees no preview');
select pg_temp.i1_viewer(4);
select throws_ok(format($$select public.redeem_social_invite(%L)$$, :'race_token'), 'P0002', null, 'a blocked pair cannot redeem');
select pg_temp.i1_viewer(5);
select is(public.redeem_social_invite(:'race_token')->>'state', 'outgoing', 'a failed block redemption did not spend the invite');

select pg_temp.i1_viewer(1);
select public.change_social_relationship(pg_temp.i1_cook(6), 'request');
select public.create_social_invite()->>'token' as crossed_token \gset
select pg_temp.i1_viewer(6);
select is(public.redeem_social_invite(:'crossed_token')->>'state', 'incoming', 'an inviter who already requested is reported as incoming');
select throws_ok(format($$select public.redeem_social_invite(%L)$$, :'crossed_token'), 'P0002', null, 'the incoming outcome spent the invite');

select pg_temp.i1_viewer(1);
create function pg_temp.i1_fill(n integer) returns void language plpgsql as $$
begin
  for i in 1..n loop
    perform public.create_social_invite();
  end loop;
end;
$$;
select throws_ok($$select pg_temp.i1_fill(12)$$, 'PT429', null, 'open invites are capped');

reset role;
select * from finish();
rollback;
