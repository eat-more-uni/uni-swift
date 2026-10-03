begin;
select plan(9);

insert into auth.users (id, email)
values ('11111111-1111-1111-1111-111111111111', 'cook@example.com');

insert into recipes (id, user_id, title)
values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', '11111111-1111-1111-1111-111111111111', 'Bread'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2', '11111111-1111-1111-1111-111111111111', 'Soup');

insert into recipe_ingredients (id, recipe_id, user_id, position, text)
values
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
   '11111111-1111-1111-1111-111111111111', 0, 'flour'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
   '11111111-1111-1111-1111-111111111111', 1, 'salt'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb3', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2',
   '11111111-1111-1111-1111-111111111111', 0, 'stock');

insert into recipe_instructions (id, recipe_id, user_id, position, text)
values
  ('cccccccc-cccc-cccc-cccc-ccccccccccc1', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
   '11111111-1111-1111-1111-111111111111', 0, 'Mix flour and salt, rest 10 minutes.'),
  ('cccccccc-cccc-cccc-cccc-ccccccccccc2', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2',
   '11111111-1111-1111-1111-111111111111', 0, 'Simmer the stock.');

insert into instruction_annotations (
  id, user_id, recipe_id, instruction_id, kind, origin,
  start_utf16, length_utf16, surface_text, ingredient_id, minimum_seconds, maximum_seconds
)
values
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1', '11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', 'cccccccc-cccc-cccc-cccc-ccccccccccc1',
   'ingredient', 'manual', 4, 5, 'flour', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1', null, null),
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee2', '11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', 'cccccccc-cccc-cccc-cccc-ccccccccccc1',
   'ingredient', 'automatic', 14, 4, 'salt', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', null, null),
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee3', '11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', 'cccccccc-cccc-cccc-cccc-ccccccccccc1',
   'timer', 'automatic', 25, 10, '10 minutes', null, 600, 600);

-- Annotation rows the checks below try to write, differing only in the
-- column under test.
create temporary table attempt as
select
  'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee9'::uuid as id,
  '11111111-1111-1111-1111-111111111111'::uuid as user_id,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'::uuid as recipe_id,
  'cccccccc-cccc-cccc-cccc-ccccccccccc1'::uuid as instruction_id;

select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text, ingredient_id
    )
    select id, user_id, recipe_id, instruction_id, 'ingredient', 'manual',
      0, 3, 'Mix', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb3'
    from attempt$$,
  '23503',
  null,
  'an annotation cannot link an ingredient from another recipe'
);

select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text, minimum_seconds, maximum_seconds
    )
    select id, user_id, recipe_id, 'cccccccc-cccc-cccc-cccc-ccccccccccc2', 'timer', 'manual',
      0, 3, 'Sim', 60, 60
    from attempt$$,
  '23503',
  null,
  'an annotation cannot sit on an instruction from another recipe'
);

select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text
    )
    select id, user_id, recipe_id, instruction_id, 'ingredient', 'manual', 0, 3, 'Mix'
    from attempt$$,
  '23514',
  null,
  'an ingredient annotation needs an ingredient'
);

select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text, ingredient_id, minimum_seconds, maximum_seconds
    )
    select id, user_id, recipe_id, instruction_id, 'timer', 'manual',
      0, 3, 'Mix', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1', 60, 60
    from attempt$$,
  '23514',
  null,
  'a timer annotation cannot link an ingredient'
);

select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text, minimum_seconds, maximum_seconds
    )
    select id, user_id, recipe_id, instruction_id, 'timer', 'manual', 0, 3, 'Mix', 120, 60
    from attempt$$,
  '23514',
  null,
  'a timer range cannot end before it starts'
);

select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text, minimum_seconds, maximum_seconds
    )
    select id, user_id, recipe_id, instruction_id, 'timer', 'manual', 0, 0, 'Mix', 60, 60
    from attempt$$,
  '23514',
  null,
  'an annotation covers at least one code unit'
);

delete from recipe_ingredients where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1';

select results_eq(
  $$select id::text from instruction_annotations order by start_utf16$$,
  array['eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee2', 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee3'],
  'deleting an ingredient deletes only the annotations that link it'
);

select results_eq(
  $$select text from recipe_instructions where id = 'cccccccc-cccc-cccc-cccc-ccccccccccc1'$$,
  array['Mix flour and salt, rest 10 minutes.'],
  'deleting an ingredient leaves the instruction text alone'
);

delete from recipe_instructions where id = 'cccccccc-cccc-cccc-cccc-ccccccccccc1';

select is_empty(
  $$select id from instruction_annotations$$,
  'deleting an instruction deletes its annotations'
);

select * from finish();
rollback;
