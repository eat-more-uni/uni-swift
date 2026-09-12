drop policy owner_all on public.recipes;
create policy owner_all on public.recipes for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy owner_all on public.recipe_ingredients;
create policy owner_all on public.recipe_ingredients for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy owner_all on public.recipe_instructions;
create policy owner_all on public.recipe_instructions for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy owner_all on public.folders;
create policy owner_all on public.folders for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy owner_all on public.recipe_folders;
create policy owner_all on public.recipe_folders for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy covers_owner on storage.objects;
create policy covers_owner on storage.objects for all to authenticated
  using (
    bucket_id = 'recipe-covers'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'recipe-covers'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
