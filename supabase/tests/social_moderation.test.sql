begin;
select no_plan();

create function pg_temp.t1_id(kind integer, n integer) returns uuid language sql immutable as $$
  select ('c1' || lpad(kind::text, 6, '0') || '-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid;
$$;
create function pg_temp.t1_viewer(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub', pg_temp.t1_id(1, n)::text, true);
$$;

create function pg_temp.t1_case(case_kind text default null, subject uuid default null, case_revision text default null) returns uuid
  language sql security definer set search_path = '' as $$
  select id from uni_social_private.moderation_cases c
  where (case_kind is null or c.kind = case_kind) and (subject is null or c.subject_id = subject)
    and (case_revision is null or c.revision = case_revision)
  order by (c.status = 'open') desc, c.created_at desc limit 1;
$$;
create function pg_temp.t1_rev(subject_kind text, subject uuid) returns text
  language sql security definer set search_path = '' as $$
  select uni_social_private.subject_revision(subject_kind, subject);
$$;

create function pg_temp.t1_suspended(profile uuid) returns boolean
  language sql security definer set search_path = '' as $$
  select suspended_at is not null from public.social_profiles where id = profile;
$$;

insert into auth.users (id, email) select pg_temp.t1_id(1, n), 't1-' || n || '@example.invalid' from generate_series(1, 7) n;
update uni_social_private.rollout set mode = 'open', rules_version = 1;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at)
  select pg_temp.t1_id(2, n), pg_temp.t1_id(1, n), 't1_cook_' || n, 'T1 Cook ' || n, 1, now() from generate_series(1, 3) n;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at, avatar_path)
  values (pg_temp.t1_id(2, 5), pg_temp.t1_id(1, 5), 't1_cook_5', 'T1 Cook 5', 1, now(), pg_temp.t1_id(8, 5)::text || '.jpg');
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at, avatar_path)
  select pg_temp.t1_id(2, n), pg_temp.t1_id(1, n), 't1_cook_' || n, 'T1 Cook ' || n, 1, now(), pg_temp.t1_id(8, n)::text || '.jpg'
  from generate_series(6, 7) n;
insert into uni_social_private.moderators (user_id) values (pg_temp.t1_id(1, 4));
insert into public.recipes (id, user_id, title, status)
  select pg_temp.t1_id(3, n), pg_temp.t1_id(1, case when n = 7 then 5 else 1 end), 'T1 kitchen ' || n, 'published' from generate_series(1, 7) n;
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions, is_public)
  select pg_temp.t1_id(4, n), pg_temp.t1_id(2, case when n = 7 then 5 else 1 end), pg_temp.t1_id(1, case when n = 7 then 5 else 1 end),
    pg_temp.t1_id(3, n), 'T1 recipe ' || n, array['Salt'], array['Stir'], true from generate_series(1, 7) n;
select set_config('uni.new_social_recipes', '', true);
insert into public.social_meals (id, profile_id, recipe_id, caption, photo_ratio, audience)
  select pg_temp.t1_id(5, n), pg_temp.t1_id(2, case when n = 7 then 5 else 1 end), pg_temp.t1_id(4, n), 'T1 meal ' || n, 1, 'public'
  from generate_series(1, 7) n;
insert into storage.objects (bucket_id, name) select 'social-meals', pg_temp.t1_id(5, n)::text || '.jpg' from generate_series(1, 7) n;
insert into storage.objects (bucket_id, name) select 'social-avatars', pg_temp.t1_id(8, n)::text || '.jpg' from generate_series(5, 7) n;
insert into public.recipes (id, user_id, title, status)
  select pg_temp.t1_id(3, n), pg_temp.t1_id(1, case when n = 9 then 5 else 6 end), 'T1 kitchen ' || n, 'published' from generate_series(8, 9) n;
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions, is_public)
  select pg_temp.t1_id(4, n), pg_temp.t1_id(2, case when n = 9 then 5 else 6 end), pg_temp.t1_id(1, case when n = 9 then 5 else 6 end),
    pg_temp.t1_id(3, n), 'T1 recipe ' || n, array['Salt'], array['Stir'], true from generate_series(8, 9) n;
select set_config('uni.new_social_recipes', '', true);
insert into public.social_meals (id, profile_id, recipe_id, caption, photo_ratio, audience)
  select pg_temp.t1_id(5, n), pg_temp.t1_id(2, case when n = 10 then 5 else 6 end), pg_temp.t1_id(4, case when n = 10 then 9 else 8 end), 'T1 meal ' || n, 1, 'public'
  from generate_series(9, 10) n;
insert into storage.objects (bucket_id, name) select 'social-meals', pg_temp.t1_id(5, n)::text || '.jpg' from generate_series(9, 10) n;

insert into uni_social_private.filter_terms (term) values ('zzfiltered');
insert into public.social_meals (id, profile_id, recipe_id, caption, photo_ratio, audience)
  values (pg_temp.t1_id(5, 8), pg_temp.t1_id(2, 1), pg_temp.t1_id(4, 1), 'a zzFiltered caption', 1, 'public');
insert into storage.objects (bucket_id, name) values ('social-meals', pg_temp.t1_id(5, 8)::text || '.jpg');

select is((select count(*) from uni_social_private.moderation_cases where kind = 'hold' and status = 'open'), 1::bigint, 'a filtered caption opens one private hold');
select is((select count(*) from uni_social_private.moderation_cases where kind = 'report'), 0::bigint, 'a hold is not a report');

set local role authenticated;
set local storage.operation = 'storage.object.get_authenticated';

select pg_temp.t1_viewer(2);
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 8)$$, 'a held meal is not readable by a stranger');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(5, 8)::text || '.jpg'$$, 'a held upload cannot be fetched');
select is((select count(*) from public.social_meals where id = pg_temp.t1_id(5, 1)), 1::bigint, 'unflagged meals stay readable');
select pg_temp.t1_viewer(1);
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 8)$$, 'a held meal is not readable by its author');
select throws_ok($$select * from uni_social_private.moderation_cases$$, '42501', null, 'cases are not readable by members');
select throws_ok($$select * from uni_social_private.moderation_reports$$, '42501', null, 'reporter identity is not readable by members');

select pg_temp.t1_viewer(2);
select set_config('t1.case', public.report_social_content('meal', pg_temp.t1_id(5, 1), 'credit_or_ownership', 'synthetic note')::text, true);
select is(current_setting('t1.case')::uuid, pg_temp.t1_case('report', pg_temp.t1_id(5, 1)), 'a report opens a case keyed to the subject');
select is(public.report_social_content('meal', pg_temp.t1_id(5, 1), 'credit_or_ownership')::text, current_setting('t1.case'), 'a duplicate report joins the same case');
select pg_temp.t1_viewer(3);
select lives_ok($$select public.report_social_content('meal', pg_temp.t1_id(5, 1), 'spam')$$, 'a second reporter joins the same case');
select pg_temp.t1_viewer(2);
select is((select count(*) from public.social_meals where id = pg_temp.t1_id(5, 1)), 1::bigint, 'reports never take a post down');
select is((select count(*) from storage.objects where name = pg_temp.t1_id(5, 1)::text || '.jpg'), 1::bigint, 'reports never hide media');
select throws_ok($$select public.report_social_content('meal', pg_temp.t1_id(5, 8), 'spam')$$, 'P0002', null, 'a held meal cannot be reported');
select throws_ok($$select public.report_social_content('meal', pg_temp.t1_id(5, 1), 'unknown')$$, '22023', null, 'a report needs a known reason');
select pg_temp.t1_viewer(1);
select throws_ok($$select public.report_social_content('meal', pg_temp.t1_id(5, 1), 'spam')$$, 'P0002', null, 'a cook cannot report their own post');

select throws_ok($$select public.social_moderation_queue()$$, '42501', null, 'a non-moderator cannot read the queue');
select throws_ok($$select public.decide_social_moderation(gen_random_uuid(), 'dismiss', 'x')$$, '42501', null, 'a non-moderator cannot decide');
select throws_ok($$select public.set_social_suspension(pg_temp.t1_id(2, 5), true)$$, '42501', null, 'a non-moderator cannot suspend');
select throws_ok($$select public.set_social_filter_term('anything', true)$$, '42501', null, 'a non-moderator cannot edit filter terms');

select pg_temp.t1_viewer(4);
select is((select count(*) from jsonb_array_elements(public.social_moderation_queue())), 2::bigint, 'the moderator sees the hold and the report');
select is((select (e->>'report_count')::integer from jsonb_array_elements(public.social_moderation_queue()) e where e->>'kind' = 'report'), 2, 'mass reports collapse into one case with a count');
select is((select strpos(public.social_moderation_queue()::text, pg_temp.t1_id(2, 2)::text)), 0, 'the queue omits reporter identity');
select throws_ok(format($$select public.decide_social_moderation(%L, 'clear', 'stale')$$, pg_temp.t1_case('report')),
  '22023', null, 'clear does not fit a report case');
select throws_ok(format($$select public.decide_social_moderation(%L, 'dismiss', 'stale')$$, pg_temp.t1_case('report')),
  '40001', null, 'a decision against a stale revision is refused');

select is(public.decide_social_moderation(pg_temp.t1_case('report'), 'dismiss',
  pg_temp.t1_rev('meal', pg_temp.t1_id(5, 1))), 'dismissed', 'the moderator dismisses a report');
select is(public.decide_social_moderation(pg_temp.t1_case('hold'), 'clear',
  pg_temp.t1_rev('meal', pg_temp.t1_id(5, 8))), 'cleared', 'the moderator clears a hold');
select throws_ok(format($$select public.decide_social_moderation(%L, 'clear', 'x')$$, pg_temp.t1_case('hold')),
  '55000', null, 'a decided case cannot be decided again');

select pg_temp.t1_viewer(2);
select is((select count(*) from public.social_meals where id in (pg_temp.t1_id(5, 1), pg_temp.t1_id(5, 8))), 2::bigint, 'dismissal preserves the post and clearing releases the hold');
select is((select count(*) from storage.objects where name = pg_temp.t1_id(5, 8)::text || '.jpg'), 1::bigint, 'a cleared upload is fetchable');

select public.report_social_content('meal', pg_temp.t1_id(5, 2), 'objectionable');
reset role;
update public.social_meals set caption = 'T1 meal 2 edited' where id = pg_temp.t1_id(5, 2);
select is((select count(*) from uni_social_private.moderation_cases where subject_id = pg_temp.t1_id(5, 2) and status = 'open'), 1::bigint, 'an edit leaves the report open');
set local role authenticated;
set local storage.operation = 'storage.object.get_authenticated';
select pg_temp.t1_viewer(4);
select is((select (e->>'stale')::boolean from jsonb_array_elements(public.social_moderation_queue()) e where e->>'subject_id' = pg_temp.t1_id(5, 2)::text), true, 'the queue flags the edited subject as stale');
select throws_ok(format($$select public.decide_social_moderation(%L, 'remove', %L)$$,
  pg_temp.t1_case(null, pg_temp.t1_id(5, 2)), 'old'),
  '40001', null, 'removal with an out-of-date revision is refused');
select throws_ok(format($$select public.decide_social_moderation(%L, 'remove', %L)$$,
  pg_temp.t1_case(null, pg_temp.t1_id(5, 2)),
  pg_temp.t1_rev('meal', pg_temp.t1_id(5, 2))),
  '40001', null, 'removal of a revision that was not reported is refused');
select pg_temp.t1_viewer(3);
select public.report_social_content('meal', pg_temp.t1_id(5, 2), 'objectionable');
select pg_temp.t1_viewer(4);
select is(public.decide_social_moderation(pg_temp.t1_case(null, pg_temp.t1_id(5, 2), pg_temp.t1_rev('meal', pg_temp.t1_id(5, 2))), 'remove',
  pg_temp.t1_rev('meal', pg_temp.t1_id(5, 2))), 'removed', 'removal of the current reported revision is approved');

select pg_temp.t1_viewer(2);
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 2)$$, 'an approved removal denies the meal read');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, null, 'feed') -> 'items') item where item ->> 'id' = pg_temp.t1_id(5, 2)::text$$, 'an approved removal denies the feed read');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(5, 2)::text || '.jpg'$$, 'an approved removal denies the photo fetch');
select is_empty($$select meal_id from public.social_meal_recipes where meal_id = pg_temp.t1_id(5, 2)$$, 'an approved removal denies the meal recipe label');
select pg_temp.t1_viewer(1);
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 2)$$, 'the author cannot read a removed post');

reset role;
update public.social_meals set caption = 'zzfiltered again' where id = pg_temp.t1_id(5, 8);
select is((select count(*) from uni_social_private.moderation_cases where subject_id = pg_temp.t1_id(5, 8) and kind = 'hold' and status = 'open'), 1::bigint, 'an edit that trips the filter holds a cleared meal again');
update public.social_recipes set title = 'T1 zzfiltered title' where id = pg_temp.t1_id(4, 3);
select is((select count(*) from uni_social_private.moderation_cases where subject_id = pg_temp.t1_id(4, 3) and kind = 'hold' and status = 'open'), 1::bigint, 'a filtered recipe edit opens a hold');
update public.social_profiles set display_name = 'zzfiltered cook' where id = pg_temp.t1_id(2, 3);
select is((select count(*) from uni_social_private.moderation_cases where subject_id = pg_temp.t1_id(2, 3) and kind = 'hold' and status = 'open'), 1::bigint, 'a filtered profile name opens a hold');

set local role authenticated;
set local storage.operation = 'storage.object.get_authenticated';
select pg_temp.t1_viewer(2);
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 3)$$, 'a held recipe hides the meals that tag it');
select is((select count(*) from storage.objects where name = pg_temp.t1_id(8, 5)::text || '.jpg'), 1::bigint, 'an unflagged avatar is fetchable');

select pg_temp.t1_viewer(4);
select lives_ok($$select public.set_social_suspension(pg_temp.t1_id(2, 5), true)$$, 'the moderator suspends a cook');
select is((pg_temp.t1_suspended(pg_temp.t1_id(2, 5))), true, 'suspension is recorded');
select pg_temp.t1_viewer(2);
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 7)$$, 'a suspended cook''s meals are hidden');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(5, 7)::text || '.jpg'$$, 'a suspended cook''s photos are hidden');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(8, 5)::text || '.jpg'$$, 'a suspended cook''s avatar is hidden');
select pg_temp.t1_viewer(5);
select is(public.social_access() ->> 'status', 'suspended', 'a suspended cook sees suspended access');
select throws_ok($$select public.report_social_content('meal', pg_temp.t1_id(5, 1), 'spam')$$, '42501', null, 'a suspended cook cannot report');
select pg_temp.t1_viewer(4);
select lives_ok($$select public.set_social_suspension(pg_temp.t1_id(2, 5), false)$$, 'the moderator lifts a suspension');
select pg_temp.t1_viewer(2);
select is((select count(*) from public.social_meals where id = pg_temp.t1_id(5, 7)), 1::bigint, 'lifting a suspension restores reads');

reset role;
insert into uni_social_private.relationships (low_id, high_id, requester_id, request_id, accepted) values
  (pg_temp.t1_id(2, 1), pg_temp.t1_id(2, 2), pg_temp.t1_id(2, 1), pg_temp.t1_id(9, 11), true),
  (pg_temp.t1_id(2, 2), pg_temp.t1_id(2, 3), pg_temp.t1_id(2, 3), pg_temp.t1_id(9, 12), false),
  (pg_temp.t1_id(2, 2), pg_temp.t1_id(2, 5), pg_temp.t1_id(2, 5), pg_temp.t1_id(9, 13), false),
  (pg_temp.t1_id(2, 2), pg_temp.t1_id(2, 7), pg_temp.t1_id(2, 7), pg_temp.t1_id(9, 14), true);
select uni_social_private.hold_if_filtered('profile', pg_temp.t1_id(2, 3), 'zzfiltered cook');
select uni_social_private.hold_if_filtered('recipe', pg_temp.t1_id(4, 6), 'zzfiltered recipe');
insert into public.social_bookmarks (user_id, recipe_id) values (pg_temp.t1_id(1, 2), pg_temp.t1_id(4, 6)), (pg_temp.t1_id(1, 1), pg_temp.t1_id(4, 9));
select uni_social_private.hold_if_filtered('profile', pg_temp.t1_id(2, 6), 'zzfiltered cook');
insert into uni_social_private.moderation_cases (kind, subject_kind, subject_id, revision, status, reason, decided_at) values
  ('report', 'profile', pg_temp.t1_id(2, 7), uni_social_private.subject_revision('profile', pg_temp.t1_id(2, 7)), 'removed', 'other', now()),
  ('report', 'recipe', pg_temp.t1_id(4, 9), uni_social_private.subject_revision('recipe', pg_temp.t1_id(4, 9)), 'removed', 'other', now());
set local role authenticated;
set local storage.operation = 'storage.object.get_authenticated';

select pg_temp.t1_viewer(2);
select is_empty($$select id from public.social_profiles where id = pg_temp.t1_id(2, 3)$$, 'a held profile is not readable by a stranger');
select is(public.lookup_social_handle('t1_cook_3'), null::jsonb, 'a held profile cannot be found by handle');
select is((select count(*) from jsonb_array_elements(public.list_social_connections('friends') -> 'items') item where item ->> 'id' = pg_temp.t1_id(2, 1)::text), 1::bigint, 'an unheld friend is listed');
select is((select count(*) from jsonb_array_elements(public.list_social_connections('incoming') -> 'items') item where item ->> 'id' = pg_temp.t1_id(2, 3)::text), 0::bigint, 'a held profile is not listed as an incoming request');
select is((public.list_social_connections('incoming') ->> 'incoming_count')::integer, 1, 'a held profile is not counted among incoming requests');
select is((select count(*) from public.saved_social_recipes() where title = 'T1 recipe 6'), 0::bigint, 'a held recipe title is not listed as saved to the bookmark owner');
select is((select count(*) from public.saved_social_recipes() where recipe_id is null and title is null), 1::bigint, 'a held recipe stays bookmarked as a placeholder with no id or title');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, null, 'recipes') -> 'items') item where item ->> 'id' = pg_temp.t1_id(4, 6)::text$$, 'a held recipe is not in the feed page');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50, null, null, 'recipes') -> 'items') item where item ->> 'id' = pg_temp.t1_id(4, 1)::text), 1::bigint, 'an unheld recipe is in the feed page');
select throws_ok(format($$select public.save_kitchen_recipe(null, null, jsonb_build_object('status', 'published', 'title', 'Copy',
  'ingredients', jsonb_build_array(jsonb_build_object('id', %L, 'text', 'Grain')),
  'instructions', jsonb_build_array(jsonb_build_object('id', %L, 'text', 'Fold.')), 'copied_from_recipe_id', %L))$$,
  pg_temp.t1_id(6, 1), pg_temp.t1_id(6, 2), pg_temp.t1_id(4, 6)), 'P0002', 'Shared recipe is unavailable', 'a held recipe cannot be copied into a kitchen');
select throws_ok(format($$insert into public.social_bookmarks (user_id, recipe_id) values (%L, %L)$$, pg_temp.t1_id(1, 2), pg_temp.t1_id(4, 6)),
  '42501', null, 'a held recipe cannot be bookmarked');
select is_empty($$select id from public.social_recipes where id = pg_temp.t1_id(4, 6)$$, 'a held recipe is not readable by a stranger');
select is(public.lookup_social_handle('t1_cook_7'), null::jsonb, 'a removed profile cannot be found by handle');
select is((select count(*) from jsonb_array_elements(public.list_social_connections('friends') -> 'items') item where item ->> 'id' = pg_temp.t1_id(2, 7)::text), 0::bigint, 'a removed profile is not listed as a friend');
select is_empty($$select id from public.social_profiles where id = pg_temp.t1_id(2, 7)$$, 'a removed profile is not readable');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(8, 7)::text || '.jpg'$$, 'a removed profile avatar cannot be fetched');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(8, 6)::text || '.jpg'$$, 'a held profile avatar cannot be fetched');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(5, 3)::text || '.jpg'$$, 'a photo of a meal whose recipe is held cannot be fetched');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(5, 9)::text || '.jpg'$$, 'a photo of a held cook''s meal cannot be fetched');
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 9)$$, 'a held cook''s meal is not readable by a stranger');

select pg_temp.t1_viewer(1);
select is_empty($$select id from public.social_recipes where id = pg_temp.t1_id(4, 9)$$, 'a removed recipe is not readable');
select is_empty($$select meal_id from public.social_meal_recipes where meal_id = pg_temp.t1_id(5, 10)$$, 'a removed recipe hides the meal recipe label');
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 10)$$, 'a removed recipe hides the meals that tag it');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, null, 'recipes') -> 'items') item where item ->> 'id' = pg_temp.t1_id(4, 9)::text$$, 'a removed recipe is not in the recipe feed');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, null, 'meals') -> 'items') item where item ->> 'id' = pg_temp.t1_id(5, 10)::text$$, 'a meal of a removed recipe is not in the meal feed');
select is((select count(*) from public.saved_social_recipes() where title = 'T1 recipe 9'), 0::bigint, 'a removed recipe title is not listed as saved');
select is((select count(*) from public.saved_social_recipes() where recipe_id is null and title is null), 1::bigint, 'a removed recipe stays bookmarked as a placeholder');
select throws_ok(format($$select public.save_kitchen_recipe(null, null, jsonb_build_object('status', 'published', 'title', 'Copy',
  'ingredients', jsonb_build_array(jsonb_build_object('id', %L, 'text', 'Grain')),
  'instructions', jsonb_build_array(jsonb_build_object('id', %L, 'text', 'Fold.')), 'copied_from_recipe_id', %L))$$,
  pg_temp.t1_id(6, 3), pg_temp.t1_id(6, 4), pg_temp.t1_id(4, 9)), 'P0002', 'Shared recipe is unavailable', 'a removed recipe cannot be copied into a kitchen');
select throws_ok(format($$insert into public.social_bookmarks (user_id, recipe_id) values (%L, %L)$$, pg_temp.t1_id(1, 1), pg_temp.t1_id(4, 9)),
  '42501', null, 'a removed recipe cannot be bookmarked');

select pg_temp.t1_viewer(3);
select is(public.lookup_social_handle('t1_cook_3') ->> 'id', pg_temp.t1_id(2, 3)::text, 'a held cook can still find themselves');
select is_empty($$select id from public.social_profiles where id = pg_temp.t1_id(2, 3)$$, 'a held cook cannot read their own profile row');

select pg_temp.t1_viewer(6);
select is_empty($$select id from public.social_profiles where id = pg_temp.t1_id(2, 6)$$, 'a held cook cannot read their own profile embed');
select is_empty($$select id from public.social_meals where id = pg_temp.t1_id(5, 9)$$, 'a held cook cannot read their own meal');
select is_empty($$select id from public.social_recipes where id = pg_temp.t1_id(4, 8)$$, 'a held cook cannot read their own recipe');
select is_empty($$select meal_id from public.social_meal_recipes where meal_id = pg_temp.t1_id(5, 9)$$, 'a held cook cannot read their own meal recipe label');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(5, 9)::text || '.jpg'$$, 'a held cook cannot fetch their own meal photo');
select is_empty($$select name from storage.objects where name = pg_temp.t1_id(8, 6)::text || '.jpg'$$, 'a held cook cannot fetch their own avatar');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, null, 'feed') -> 'items') item where item ->> 'profile_id' = pg_temp.t1_id(2, 6)::text$$, 'a held cook''s own items are not in their feed');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, pg_temp.t1_id(2, 6), 'feed') -> 'items') item$$, 'a held cook''s author page is empty');

reset role;
insert into public.recipes (id, user_id, title, status, origin, source_url, credit_name, credit_url)
  select pg_temp.t1_id(3, n), pg_temp.t1_id(1, 1), 'T1 kitchen ' || n, 'published', 'import',
    'https://www.example.invalid/t1-' || n, 'Example', 'https://www.example.invalid/t1-' || n from generate_series(11, 13) n;
insert into public.recipes (id, user_id, title, status)
  values (pg_temp.t1_id(3, 14), pg_temp.t1_id(1, 1), 'T1 kitchen 14', 'published');
insert into public.social_recipes (id, profile_id, user_id, source_recipe_id, title, ingredients, instructions, is_public)
  select pg_temp.t1_id(4, n), pg_temp.t1_id(2, 1), pg_temp.t1_id(1, 1), pg_temp.t1_id(3, n),
    'T1 recipe ' || n, array['Salt'], array['Stir'], n = 14 from generate_series(11, 14) n;
insert into public.social_meals (id, profile_id, recipe_id, caption, photo_ratio, audience)
  select pg_temp.t1_id(5, n), pg_temp.t1_id(2, 1), pg_temp.t1_id(4, n), 'T1 meal ' || n, 1, 'public' from generate_series(11, 14) n
  union all select pg_temp.t1_id(5, 15), pg_temp.t1_id(2, 1), pg_temp.t1_id(4, 13), 'T1 meal 15', 1, 'public';

set local role authenticated;
select pg_temp.t1_viewer(2);
select is((select count(*) from public.social_meals where id in (pg_temp.t1_id(5, 11), pg_temp.t1_id(5, 12))), 2::bigint, 'undenied meals tagging private imports are readable');
select is((select count(*) from public.social_recipes where id in (pg_temp.t1_id(4, 11), pg_temp.t1_id(4, 12))), 2::bigint, 'private imports tagged by undenied meals are readable');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50, null, null, 'feed') -> 'items') item where item ->> 'id' = pg_temp.t1_id(5, 14)::text), 1::bigint, 'an undenied paired meal is in the feed');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, null, 'feed') -> 'items') item where item ->> 'id' = pg_temp.t1_id(4, 14)::text$$, 'an undenied paired meal stands in for its public recipe in the feed');

reset role;
select uni_social_private.hold_if_filtered('meal', pg_temp.t1_id(5, n), 'zzfiltered meal') from unnest(array[11, 13, 14]) n;
insert into uni_social_private.moderation_cases (kind, subject_kind, subject_id, revision, status, reason, decided_at) values
  ('report', 'meal', pg_temp.t1_id(5, 12), uni_social_private.subject_revision('meal', pg_temp.t1_id(5, 12)), 'removed', 'other', now());

set local role authenticated;
select pg_temp.t1_viewer(2);
select is_empty($$select id from public.social_recipes where id = pg_temp.t1_id(4, 11)$$, 'a private import tagged only by a held meal is not readable');
select is_empty($$select id from public.social_recipes where id = pg_temp.t1_id(4, 12)$$, 'a private import tagged only by a removed meal is not readable');
select is((select count(*) from public.social_recipes where id = pg_temp.t1_id(4, 13)), 1::bigint, 'a private import tagged by a held meal and an undenied meal stays readable');
select is_empty($$select 1 from jsonb_array_elements(public.social_feed_page(50, null, null, 'feed') -> 'items') item where item ->> 'id' = pg_temp.t1_id(5, 14)::text$$, 'a held paired meal is not in the feed');
select is((select count(*) from jsonb_array_elements(public.social_feed_page(50, null, null, 'feed') -> 'items') item where item ->> 'id' = pg_temp.t1_id(4, 14)::text), 1::bigint, 'a held paired meal does not hide its public recipe from the feed');

select * from finish();
rollback;
