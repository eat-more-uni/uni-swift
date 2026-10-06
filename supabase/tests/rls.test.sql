begin;
select plan(57);

insert into auth.users (id, email)
values
  ('11111111-1111-1111-1111-111111111111', 'user-a@example.com'),
  ('22222222-2222-2222-2222-222222222222', 'user-b@example.com');

insert into recipes (id, user_id, title)
values (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  '11111111-1111-1111-1111-111111111111',
  'User A recipe'
);

insert into recipe_ingredients (id, recipe_id, user_id, position, text)
values (
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  '11111111-1111-1111-1111-111111111111',
  0,
  'User A ingredient'
);

insert into recipe_instructions (id, recipe_id, user_id, position, text)
values (
  'cccccccc-cccc-cccc-cccc-ccccccccccc1',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  '11111111-1111-1111-1111-111111111111',
  0,
  'User A instruction'
);

insert into recipe_tags (recipe_id, user_id, name)
values (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  '11111111-1111-1111-1111-111111111111',
  'Weeknight'
);

insert into instruction_annotations (
  id, user_id, recipe_id, instruction_id, kind, origin,
  start_utf16, length_utf16, surface_text, ingredient_id
)
values (
  'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1',
  '11111111-1111-1111-1111-111111111111',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  'cccccccc-cccc-cccc-cccc-ccccccccccc1',
  'ingredient',
  'manual',
  0,
  6,
  'User A',
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1'
);

insert into folders (id, user_id, name)
values (
  'dddddddd-dddd-dddd-dddd-ddddddddddd1',
  '11111111-1111-1111-1111-111111111111',
  'User A folder'
);

insert into recipe_folders (recipe_id, folder_id, user_id)
values (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
  'dddddddd-dddd-dddd-dddd-ddddddddddd1',
  '11111111-1111-1111-1111-111111111111'
);

set local role anon;

select throws_ok(
  $$select * from recipes$$,
  '42501',
  null,
  'anonymous users cannot read recipes'
);
select throws_ok(
  $$select * from recipe_ingredients$$,
  '42501',
  null,
  'anonymous users cannot read recipe ingredients'
);
select throws_ok(
  $$select * from recipe_instructions$$,
  '42501',
  null,
  'anonymous users cannot read recipe instructions'
);
select throws_ok(
  $$select * from recipe_tags$$,
  '42501',
  null,
  'anonymous users cannot read recipe tags'
);
select throws_ok(
  $$select * from folders$$,
  '42501',
  null,
  'anonymous users cannot read folders'
);
select throws_ok(
  $$select * from recipe_folders$$,
  '42501',
  null,
  'anonymous users cannot read recipe folders'
);

select throws_ok(
  $$insert into recipes (user_id, title)
    values ('11111111-1111-1111-1111-111111111111', 'Anonymous recipe')$$,
  '42501',
  null,
  'anonymous users cannot insert recipes'
);
select throws_ok(
  $$insert into recipe_ingredients (recipe_id, user_id, position, text)
    values (
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
      '11111111-1111-1111-1111-111111111111',
      1,
      'Anonymous ingredient'
    )$$,
  '42501',
  null,
  'anonymous users cannot insert recipe ingredients'
);
select throws_ok(
  $$insert into recipe_instructions (recipe_id, user_id, position, text)
    values (
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
      '11111111-1111-1111-1111-111111111111',
      1,
      'Anonymous instruction'
    )$$,
  '42501',
  null,
  'anonymous users cannot insert recipe instructions'
);
select throws_ok(
  $$insert into recipe_tags (recipe_id, user_id, name)
    values (
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
      '11111111-1111-1111-1111-111111111111',
      'Anonymous tag'
    )$$,
  '42501',
  null,
  'anonymous users cannot insert recipe tags'
);
select throws_ok(
  $$insert into folders (user_id, name)
    values ('11111111-1111-1111-1111-111111111111', 'Anonymous folder')$$,
  '42501',
  null,
  'anonymous users cannot insert folders'
);
select throws_ok(
  $$insert into recipe_folders (recipe_id, folder_id, user_id)
    values (
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
      'dddddddd-dddd-dddd-dddd-ddddddddddd1',
      '11111111-1111-1111-1111-111111111111'
    )$$,
  '42501',
  null,
  'anonymous users cannot insert recipe folders'
);

select throws_ok(
  $$update recipes set title = 'Anonymous update'$$,
  '42501',
  null,
  'anonymous users cannot update recipes'
);
select throws_ok(
  $$update recipe_ingredients set text = 'Anonymous update'$$,
  '42501',
  null,
  'anonymous users cannot update recipe ingredients'
);
select throws_ok(
  $$update recipe_instructions set text = 'Anonymous update'$$,
  '42501',
  null,
  'anonymous users cannot update recipe instructions'
);
select throws_ok(
  $$update recipe_tags set name = 'Anonymous update'$$,
  '42501',
  null,
  'anonymous users cannot update recipe tags'
);
select throws_ok(
  $$update folders set name = 'Anonymous update'$$,
  '42501',
  null,
  'anonymous users cannot update folders'
);
select throws_ok(
  $$update recipe_folders set user_id = '22222222-2222-2222-2222-222222222222'$$,
  '42501',
  null,
  'anonymous users cannot update recipe folders'
);

select throws_ok(
  $$delete from recipes$$,
  '42501',
  null,
  'anonymous users cannot delete recipes'
);
select throws_ok(
  $$delete from recipe_ingredients$$,
  '42501',
  null,
  'anonymous users cannot delete recipe ingredients'
);
select throws_ok(
  $$delete from recipe_instructions$$,
  '42501',
  null,
  'anonymous users cannot delete recipe instructions'
);
select throws_ok(
  $$delete from recipe_tags$$,
  '42501',
  null,
  'anonymous users cannot delete recipe tags'
);
select throws_ok(
  $$delete from folders$$,
  '42501',
  null,
  'anonymous users cannot delete folders'
);
select throws_ok(
  $$delete from recipe_folders$$,
  '42501',
  null,
  'anonymous users cannot delete recipe folders'
);

select throws_ok(
  $$select * from instruction_annotations$$,
  '42501',
  null,
  'anonymous users cannot read instruction annotations'
);
select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text, minimum_seconds, maximum_seconds
    )
    values (
      'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee2',
      '11111111-1111-1111-1111-111111111111',
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
      'cccccccc-cccc-cccc-cccc-ccccccccccc1',
      'timer', 'manual', 7, 11, 'instruction', 60, 60
    )$$,
  '42501',
  null,
  'anonymous users cannot insert instruction annotations'
);
select throws_ok(
  $$update instruction_annotations set surface_text = 'Anonymous update'$$,
  '42501',
  null,
  'anonymous users cannot update instruction annotations'
);
select throws_ok(
  $$delete from instruction_annotations$$,
  '42501',
  null,
  'anonymous users cannot delete instruction annotations'
);

set local role authenticated;
set local request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';

select is_empty(
  $$select id from recipes where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'$$,
  'user B cannot read user A recipes'
);
select is_empty(
  $$select id from recipe_ingredients where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1'$$,
  'user B cannot read user A recipe ingredients'
);
select is_empty(
  $$select id from recipe_instructions where id = 'cccccccc-cccc-cccc-cccc-ccccccccccc1'$$,
  'user B cannot read user A recipe instructions'
);
select is_empty(
  $$select name from recipe_tags
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'$$,
  'user B cannot read user A recipe tags'
);
select is_empty(
  $$select id from instruction_annotations where id = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1'$$,
  'user B cannot read user A instruction annotations'
);
select throws_ok(
  $$insert into instruction_annotations (
      id, user_id, recipe_id, instruction_id, kind, origin,
      start_utf16, length_utf16, surface_text, minimum_seconds, maximum_seconds
    )
    values (
      'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee3',
      '11111111-1111-1111-1111-111111111111',
      'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1',
      'cccccccc-cccc-cccc-cccc-ccccccccccc1',
      'timer', 'manual', 7, 11, 'instruction', 60, 60
    )$$,
  '42501',
  null,
  'user B cannot insert annotations into user A instructions'
);
select is_empty(
  $$select id from folders where id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'$$,
  'user B cannot read user A folders'
);
select is_empty(
  $$select recipe_id from recipe_folders
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
      and folder_id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'$$,
  'user B cannot read user A recipe folders'
);

select is_empty(
  $$update recipes set title = 'User B update'
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
    returning id$$,
  'user B cannot update user A recipes'
);
select is_empty(
  $$update recipe_ingredients set text = 'User B update'
    where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1'
    returning id$$,
  'user B cannot update user A recipe ingredients'
);
select is_empty(
  $$update recipe_instructions set text = 'User B update'
    where id = 'cccccccc-cccc-cccc-cccc-ccccccccccc1'
    returning id$$,
  'user B cannot update user A recipe instructions'
);
select is_empty(
  $$update recipe_tags set name = 'User B update'
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
    returning name$$,
  'user B cannot update user A recipe tags'
);
select is_empty(
  $$update instruction_annotations set surface_text = 'User B update'
    where id = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1'
    returning id$$,
  'user B cannot update user A instruction annotations'
);
select is_empty(
  $$update folders set name = 'User B update'
    where id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'
    returning id$$,
  'user B cannot update user A folders'
);
select is_empty(
  $$update recipe_folders set user_id = '22222222-2222-2222-2222-222222222222'
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
      and folder_id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'
    returning recipe_id$$,
  'user B cannot update user A recipe folders'
);

select is_empty(
  $$delete from recipes
    where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
    returning id$$,
  'user B cannot delete user A recipes'
);
select is_empty(
  $$delete from recipe_ingredients
    where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1'
    returning id$$,
  'user B cannot delete user A recipe ingredients'
);
select is_empty(
  $$delete from recipe_instructions
    where id = 'cccccccc-cccc-cccc-cccc-ccccccccccc1'
    returning id$$,
  'user B cannot delete user A recipe instructions'
);
select is_empty(
  $$delete from recipe_tags
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
    returning name$$,
  'user B cannot delete user A recipe tags'
);
select is_empty(
  $$delete from instruction_annotations
    where id = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1'
    returning id$$,
  'user B cannot delete user A instruction annotations'
);
select is_empty(
  $$delete from folders
    where id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'
    returning id$$,
  'user B cannot delete user A folders'
);
select is_empty(
  $$delete from recipe_folders
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
      and folder_id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'
    returning recipe_id$$,
  'user B cannot delete user A recipe folders'
);

set local request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';

select results_eq(
  $$select title from recipes where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'$$,
  array['User A recipe'],
  'the denied writes left user A recipe intact'
);
select results_eq(
  $$select text from recipe_ingredients where id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1'$$,
  array['User A ingredient'],
  'the denied writes left user A recipe ingredient intact'
);
select results_eq(
  $$select text from recipe_instructions where id = 'cccccccc-cccc-cccc-cccc-ccccccccccc1'$$,
  array['User A instruction'],
  'the denied writes left user A recipe instruction intact'
);
select results_eq(
  $$select name::text from recipe_tags
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'$$,
  array['Weeknight'],
  'the denied writes left user A recipe tag intact'
);
select results_eq(
  $$select surface_text from instruction_annotations where id = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1'$$,
  array['User A'],
  'the denied writes left user A instruction annotation intact'
);
select results_eq(
  $$select name from folders where id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'$$,
  array['User A folder'],
  'the denied writes left user A folder intact'
);
select results_eq(
  $$select count(*)::bigint from recipe_folders
    where recipe_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'
      and folder_id = 'dddddddd-dddd-dddd-dddd-ddddddddddd1'$$,
  $$values (1::bigint)$$,
  'the denied writes left user A recipe folder intact'
);

select * from finish();
rollback;
