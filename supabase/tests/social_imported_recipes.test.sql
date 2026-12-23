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
  (pg_temp.r3_id(3), 'r3-outsider@example.invalid');
update uni_social_private.rollout set mode = 'open', rules_version = 1 where singleton;
insert into public.social_profiles (id, user_id, handle, display_name, accepted_rules_version, rules_accepted_at)
  select pg_temp.r3_id(n + 10), pg_temp.r3_id(n), 'r3_cook_' || n, 'R3 Cook ' || n, 1, now() from generate_series(1, 2) n;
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

select throws_ok($$select public.save_kitchen_recipe(null, null, pg_temp.r3_payload('Linked public', 50,
  '{"source_url":"https://www.example.invalid/public","social_audience":"public"}'))$$,
  '23514', 'An imported recipe stays private', 'an imported recipe cannot be made public');
select is(pg_temp.r3_public_count(array['Linked', 'Linked public']), 0::bigint, 'no public recipe exists for imports');

reset role;
select public.publish_social_meal(pg_temp.r3_id(1), pg_temp.r3_id(60), null,
  (select id from public.recipes where title = 'Linked'), 'Tonight', 1,
  uni_social_private.social_meal_recipe_preview(pg_temp.r3_id(1), (select id from public.recipes where title = 'Linked')));
select is((select count(*) from public.social_recipes s join public.recipes r on r.id = s.source_recipe_id
  where r.title = 'Linked' and s.is_public), 0::bigint, 'tagging an import creates no public recipe');

set local role authenticated;
select set_config('request.jwt.claim.sub', pg_temp.r3_id(2)::text, true);
select is(public.social_meal_imported_recipe(pg_temp.r3_id(60))->>'title', 'Linked', 'a permitted viewer reads the tagged import');
select is(public.social_meal_imported_recipe(pg_temp.r3_id(60))->>'credit_url', 'https://www.example.invalid/linked', 'the original link is shown');
select is(jsonb_array_length(public.social_meal_imported_recipe(pg_temp.r3_id(60))->'ingredients'), 1, 'ingredients are shown');
select ok(not (public.social_meal_imported_recipe(pg_temp.r3_id(60)) ? 'cover_path'), 'the imported image is never exposed');

select set_config('request.jwt.claim.sub', pg_temp.r3_id(3)::text, true);
select is(public.social_meal_imported_recipe(pg_temp.r3_id(60)), null, 'an outsider reads nothing');

reset role;
delete from public.social_meals where id = pg_temp.r3_id(60);
set local role authenticated;
select set_config('request.jwt.claim.sub', pg_temp.r3_id(2)::text, true);
select is(public.social_meal_imported_recipe(pg_temp.r3_id(60)), null, 'deleting the meal removes access');

select * from finish();
rollback;
