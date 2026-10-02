begin;
select plan(2);

insert into auth.users (id, email)
values ('11111111-1111-1111-1111-111111111111', 'cook@example.com');

insert into recipes (id, user_id, title)
values (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  '11111111-1111-1111-1111-111111111111',
  'Bread'
);

insert into recipe_ingredients (id, recipe_id, user_id, position, text)
values
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
   '11111111-1111-1111-1111-111111111111', 0, 'flour'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
   '11111111-1111-1111-1111-111111111111', 1, 'salt');

-- The API reorders children with one upsert on id. Positions are unique per
-- recipe but deferred, so swapping them in one statement must succeed.
select lives_ok(
  $$insert into recipe_ingredients (id, recipe_id, user_id, position, text)
    values
      ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
       '11111111-1111-1111-1111-111111111111', 0, 'salt'),
      ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
       '11111111-1111-1111-1111-111111111111', 1, 'flour')
    on conflict (id) do update
      set position = excluded.position, text = excluded.text$$,
  'one upsert swaps two children''s positions'
);

select results_eq(
  $$select id::text from recipe_ingredients
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
    order by position$$,
  array['bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1'],
  'the swapped children keep their ids'
);

select * from finish();
rollback;
