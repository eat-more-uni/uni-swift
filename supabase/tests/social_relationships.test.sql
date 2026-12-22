begin;
select no_plan();

create function pg_temp.f1_user(n integer) returns uuid language sql immutable as $$
  select ('f1010000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.f1_cook(n integer) returns uuid language sql immutable as $$
  select ('f1020000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.f1_recipe(n integer) returns uuid language sql immutable as $$
  select ('f1040000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.f1_meal(n integer) returns uuid language sql immutable as $$
  select ('f1050000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.f1_viewer(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub', pg_temp.f1_user(n)::text, true);
$$;

insert into auth.users (id, email)
  select pg_temp.f1_user(n), 'f1-' || n || '@example.invalid' from generate_series(1, 3) n;
update uni_social_private.rollout set mode = 'open', rules_version = 1;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at, avatar_path)
  select pg_temp.f1_cook(n), pg_temp.f1_user(n), 'f1_cook_' || n, 'F1 Cook ' || n, 1, now(), pg_temp.f1_cook(n)::text || '.jpg'
  from generate_series(1, 3) n;
insert into public.recipes (id, user_id, title)
  select ('f1030000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, pg_temp.f1_user(n), 'F1 private kitchen ' || n
  from generate_series(1, 2) n;
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions)
  select pg_temp.f1_recipe(n), pg_temp.f1_cook(n), pg_temp.f1_user(n), id, 'F1 public recipe ' || n, array['Salt'], array['Stir']
  from generate_series(1, 2) n join public.recipes r on r.user_id = pg_temp.f1_user(n);
insert into public.social_meals (id, profile_id, recipe_id, photo_ratio, audience)
  values (pg_temp.f1_meal(1), pg_temp.f1_cook(1), pg_temp.f1_recipe(1), 1, 'public'),
    (pg_temp.f1_meal(2), pg_temp.f1_cook(1), pg_temp.f1_recipe(1), 1, 'friends'),
    (pg_temp.f1_meal(3), pg_temp.f1_cook(2), pg_temp.f1_recipe(2), 1, 'public'),
    (pg_temp.f1_meal(4), pg_temp.f1_cook(2), pg_temp.f1_recipe(2), 1, 'friends');
insert into storage.objects (bucket_id, name)
  select 'social-meals', pg_temp.f1_meal(n)::text || '.jpg' from generate_series(1, 4) n
  union all select 'social-avatars', pg_temp.f1_cook(n)::text || '.jpg' from generate_series(1, 3) n;

set local role anon;
select throws_ok($$select public.lookup_social_handle('f1_cook_1')$$, '42501', null, 'anon cannot look up cooks');
select throws_ok($$select public.list_social_connections('incoming')$$, '42501', null, 'anon cannot list pending requests');
select throws_ok($$select public.change_social_relationship(pg_temp.f1_cook(1), 'request')$$, '42501', null, 'anon cannot request');
select throws_ok('select id from public.social_meals', '42501', null, 'anon cannot read meals directly');
select is_empty($$select name from storage.objects where bucket_id like 'social-%'$$, 'anon cannot read social media');
reset role;

set local role authenticated;
set local storage.operation = 'storage.object.get_authenticated';
select pg_temp.f1_viewer(2);
select is(public.lookup_social_handle('  F1_COOK_1  ')->>'handle', 'f1_cook_1', 'lookup trims and normalizes exact handles');
select is(public.lookup_social_handle('f1_cook'), null::jsonb, 'prefix is not a match');
select is(public.lookup_social_handle('f1_cook_%'), null::jsonb, 'wildcards are not a match');
select is(public.lookup_social_handle('f1_cook_3')->>'state', 'none', 'exact lookup can find a cook without posts');
select is_empty('select id from public.social_profiles where id = pg_temp.f1_cook(3)', 'the attribution table does not enumerate empty stranger profiles');
select is((select count(*) from storage.objects where name = pg_temp.f1_cook(3)::text || '.jpg'), 1::bigint, 'exact lookup can display an unpublished cook avatar');
select is((select count(*) from public.social_meals where id = pg_temp.f1_meal(1)), 1::bigint, 'eligible stranger can see a public meal');
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(2)', 'stranger cannot fetch a Friends meal by ID');
select is_empty($$select name from storage.objects where name = pg_temp.f1_meal(2)::text || '.jpg'$$, 'stranger cannot fetch Friends media');
select throws_ok('select * from uni_social_private.relationships', '42501', null, 'authenticated cannot read the graph directly');
select throws_ok('insert into uni_social_private.relationships default values', '42501', null, 'authenticated cannot write the graph directly');
select throws_ok('select * from uni_social_private.relationship_rate', '42501', null, 'authenticated cannot read rate state');
select throws_ok($$select public.change_social_relationship(pg_temp.f1_cook(2), 'request')$$, '22023', null, 'self request is invalid');
select throws_ok($$select public.change_social_relationship(pg_temp.f1_cook(1), 'friend')$$, '22023', null, 'unknown transition is invalid');
insert into public.social_bookmarks (user_id, recipe_id) values (pg_temp.f1_user(2), pg_temp.f1_recipe(1));

select pg_temp.f1_viewer(1);
select is((select count(*) from public.social_meals where id = pg_temp.f1_meal(2)), 1::bigint, 'an eligible owner can read their own Friends meal');
select public.change_social_relationship(pg_temp.f1_cook(2), 'request')->>'request_id' as first_request \gset
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'request')->>'request_id', :'first_request', 'repeating a request preserves its token');
select throws_ok(format($$select public.change_social_relationship(pg_temp.f1_cook(2), 'accept', %L)$$, :'first_request'), '22023', null, 'sender cannot accept their own request');

select pg_temp.f1_viewer(3);
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'request')->>'state', 'outgoing', 'unverified I1 redeemer can only create a pending request');
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(4)', 'unverified I1 pending request grants no access to the inviter’s Friends meal');
select is((public.list_social_connections('outgoing')->'items'->0)->>'id', pg_temp.f1_cook(2)::text, 'outgoing list includes the pending target');
select pg_temp.f1_viewer(2);
select is(public.list_social_connections('incoming')->>'incoming_count', '2', 'badge counts both incoming requests');
select is(jsonb_array_length(public.list_social_connections('incoming')->'items'), 2, 'incoming list contains both requests');
select is((public.list_social_connections('incoming', 1)->'items'->0)->>'id', pg_temp.f1_cook(3)::text, 'offset advances in profile ID order');
select is(public.list_social_connections('incoming', 1)->>'incoming_count', '2', 'badge is independent of offset');
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(2)', 'pending request grants no Friends reads');
select is(public.change_social_relationship(pg_temp.f1_cook(1), 'request'),
  jsonb_build_object('state', 'incoming', 'request_id', :'first_request'::uuid), 'crossing returns the original incoming request without auto-accepting');
select is(public.list_social_connections('incoming')->>'incoming_count', '2', 'crossing does not duplicate or clear the badge');
select throws_ok(format($$select public.change_social_relationship(pg_temp.f1_cook(1), 'cancel', %L)$$, :'first_request'), '22023', null, 'receiver cannot cancel an incoming request');
select is(public.change_social_relationship(pg_temp.f1_cook(1), 'accept', :'first_request')->>'state', 'friends', 'receiver explicitly accepts');
select is(public.change_social_relationship(pg_temp.f1_cook(1), 'accept', :'first_request')->>'state', 'friends', 'confirmation retry is idempotent');
select is(public.list_social_connections('incoming')->>'incoming_count', '1', 'accept clears only the matching badge entry');
select is((public.list_social_connections('friends')->'items'->0)->>'id', pg_temp.f1_cook(1)::text, 'accepted peer appears in friends list');
select is((select count(*) from public.social_meals where id = pg_temp.f1_meal(2)), 1::bigint, 'friend can directly read a Friends meal');
select is((select count(*) from storage.objects where name = pg_temp.f1_meal(2)::text || '.jpg'), 1::bigint, 'friend can directly read Friends media');
set local storage.operation = 'storage.object.sign';
select is_empty($$select name from storage.objects where bucket_id like 'social-%'$$, 'friends cannot mint signed social URLs');
set local storage.operation = 'storage.object.get_authenticated';

select pg_temp.f1_viewer(1);
select is((public.list_social_connections('friends')->'items'->0)->>'id', pg_temp.f1_cook(2)::text, 'friendship is mutual');
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'remove', :'first_request')->>'state', 'none', 'either friend can remove');
select pg_temp.f1_viewer(2);
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(2)', 'unfriending revokes Friends immediately');
select is_empty($$select name from storage.objects where name = pg_temp.f1_meal(2)::text || '.jpg'$$, 'unfriending revokes Friends media');
select public.change_social_relationship(pg_temp.f1_cook(1), 'request')->>'request_id' as second_request \gset
select isnt(:'second_request'::uuid, :'first_request'::uuid, 'a new edge has a different request ID');
select pg_temp.f1_viewer(1);
select throws_ok(format($$select public.change_social_relationship(pg_temp.f1_cook(2), 'accept', %L)$$, :'first_request'), '22023', null, 'stale acceptance cannot approve a newer request');
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'decline', :'second_request')->>'state', 'none', 'receiver may decline');
select public.change_social_relationship(pg_temp.f1_cook(2), 'request')->>'request_id' as cancelled_request \gset
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'cancel', :'cancelled_request')->>'state', 'none', 'sender may cancel');
select public.change_social_relationship(pg_temp.f1_cook(2), 'request')->>'request_id' as blocked_request \gset
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'block')->>'state', 'blocked', 'block clears the pending edge');
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'block')->>'state', 'blocked', 'block retry is idempotent');
select is(public.lookup_social_handle('f1_cook_2'), null::jsonb, 'blocker cannot look up the blocked cook');
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(3)', 'blocker cannot read other cook public meal');
select pg_temp.f1_viewer(2);
select is(public.lookup_social_handle('f1_cook_1'), null::jsonb, 'blocked cook sees the same null as no exact match');
select is_empty('select id from public.social_profiles where id = pg_temp.f1_cook(1)', 'blocked cook cannot fetch profile directly');
select is_empty('select id from public.social_recipes where id = pg_temp.f1_recipe(1)', 'blocked cook cannot fetch recipe directly');
select is_empty('select id from public.social_meals where id in (pg_temp.f1_meal(1), pg_temp.f1_meal(2))', 'blocked cook cannot fetch either audience directly');
select is_empty($$select name from storage.objects where name in (pg_temp.f1_cook(1)::text || '.jpg', pg_temp.f1_meal(1)::text || '.jpg', pg_temp.f1_meal(2)::text || '.jpg')$$, 'block denies underlying avatar and photo reads');
select is_empty('select recipe_id from public.social_bookmarks where recipe_id = pg_temp.f1_recipe(1)', 'block denies the old bookmark read');
select throws_ok($$insert into public.social_bookmarks (user_id, recipe_id) values (pg_temp.f1_user(2), pg_temp.f1_recipe(1))$$,
  '42501', null, 'blocked cook cannot save the inaccessible recipe');
select is(public.list_social_connections('incoming')->>'incoming_count', '1', 'block removes only the affected incoming request');
select is(public.list_social_connections('blocked')->'items', '[]'::jsonb, 'blocked cook cannot enumerate who blocked them');
select throws_ok(format($$select public.change_social_relationship(pg_temp.f1_cook(1), 'accept', %L)$$, :'blocked_request'), 'P0002', null, 'accept rechecks blocks');
select throws_ok($$select public.change_social_relationship(pg_temp.f1_cook(1), 'request')$$, 'P0002', null, 'new requests during a block are unavailable');
select is(public.change_social_relationship(pg_temp.f1_cook(1), 'block')->>'state', 'blocked', 'both cooks can set their own block');
select pg_temp.f1_viewer(1);
select is(public.list_social_connections('blocked')->'items', jsonb_build_array(jsonb_build_object('id', pg_temp.f1_cook(2))), 'own block list returns only own target ID');
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'unblock')->>'state', 'none', 'unblock removes only caller block');
select is(public.lookup_social_handle('f1_cook_2'), null::jsonb, 'reverse block still applies');
select pg_temp.f1_viewer(2);
select is(public.change_social_relationship(pg_temp.f1_cook(1), 'unblock')->>'state', 'none', 'last unblock leaves no tie');
select is(public.lookup_social_handle('f1_cook_1')->>'state', 'none', 'unblock never restores the cleared request');
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(2)', 'unblock only restores otherwise public visibility');
select throws_ok(format($$select public.change_social_relationship(pg_temp.f1_cook(1), 'accept', %L)$$, :'blocked_request'), '22023', null, 'unblock does not restore an old token');

select public.change_social_relationship(pg_temp.f1_cook(1), 'request')->>'request_id' as friendship_request \gset
select pg_temp.f1_viewer(1);
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'accept', :'friendship_request')->>'state', 'friends', 'a fresh request can form a new friendship');
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'block')->>'state', 'blocked', 'block also clears an accepted friendship');
select pg_temp.f1_viewer(3);
select is((select count(*) from public.social_meals where id in (pg_temp.f1_meal(1), pg_temp.f1_meal(3))), 2::bigint, 'third cook public access is unaffected by another pair block');
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(2)', 'third cook still has no Friends access');
reset role;
set local role service_role;
select throws_ok($$select public.publish_social_meal(pg_temp.f1_user(2), pg_temp.f1_meal(1), pg_temp.f1_recipe(1), null, null, 1, null)$$,
  '23503', 'Shared recipe is unavailable', 'trusted publish uses the same block predicate for its explicit actor');
reset role;
set local role authenticated;
select pg_temp.f1_viewer(1);
select is(public.change_social_relationship(pg_temp.f1_cook(2), 'unblock')->>'state', 'none', 'blocker can unblock a former friend');
select is(public.list_social_connections('friends')->'items', '[]'::jsonb, 'unblock does not restore friendship');
select pg_temp.f1_viewer(2);
select is_empty('select id from public.social_meals where id = pg_temp.f1_meal(2)', 'former friend needs new consent after unblock');
select throws_ok(format($$select public.change_social_relationship(pg_temp.f1_cook(1), 'accept', %L)$$, :'friendship_request'), '22023', null, 'accepted-token replay cannot restore a cleared tie');

reset role;
update public.social_profiles set suspended_at = now() where id = pg_temp.f1_cook(3);
set local role authenticated;
select is(public.list_social_connections('incoming')->>'incoming_count', '0', 'ineligible requester is excluded from the badge');
select is(public.lookup_social_handle('f1_cook_3'), null::jsonb, 'ineligible cook is hidden from lookup');
select pg_temp.f1_viewer(3);
select throws_ok($$select public.lookup_social_handle('f1_cook_1')$$, '42501', null, 'ineligible viewer cannot look up cooks');
reset role;
update public.social_profiles set suspended_at = null where id = pg_temp.f1_cook(3);

set local role authenticated;
select pg_temp.f1_viewer(3);
select lives_ok($$select public.lookup_social_handle('f1_missing') from generate_series(1, 30)$$, 'lookup allowance includes exact misses');
select throws_ok($$select public.lookup_social_handle('f1_cook_1')$$, 'PT429', null, 'the next lookup is rate-limited');
select pg_temp.f1_viewer(1);
select is(public.lookup_social_handle('f1_cook_3')->>'handle', 'f1_cook_3', 'lookup limit is per cook');
reset role;
update uni_social_private.relationship_rate set attempts = array[clock_timestamp() - interval '2 minutes']
  where actor_id = pg_temp.f1_cook(3) and operation = 'lookup';
set local role authenticated;
select pg_temp.f1_viewer(3);
select is(public.lookup_social_handle('f1_cook_1')->>'handle', 'f1_cook_1', 'expired lookup window recovers');

select pg_temp.f1_viewer(1);
create function pg_temp.f1_cycle_requests(target uuid, repetitions integer)
returns void language plpgsql as $$
declare
  token uuid;
begin
  for attempt in 1..repetitions loop
    token := (public.change_social_relationship(target, 'request')->>'request_id')::uuid;
    perform public.change_social_relationship(target, 'cancel', token);
  end loop;
end;
$$;
select lives_ok('select pg_temp.f1_cycle_requests(pg_temp.f1_cook(2), 7)', 'cancelling and retrying is allowed within the request limit');
select throws_ok($$select public.change_social_relationship(pg_temp.f1_cook(2), 'request')$$, 'PT429', null, 'cancelling does not bypass the rolling request limit');
reset role;
select is(cardinality((select attempts from uni_social_private.relationship_rate
  where actor_id = pg_temp.f1_cook(1) and operation = 'request')), 10, 'duplicate and crossed calls did not spend another request');
select is((select count(*) from uni_social_private.relationships where request_id is not null and not accepted), 1::bigint,
  'rate denial leaves only the unrelated pending request');

select * from finish();
rollback;
