create or replace function public.social_access()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('status', decision.status, 'rules_version', case
    when decision.status in ('needs_enrollment', 'eligible') then
      (select rules_version from uni_social_private.rollout where singleton)
    end) || coalesce((
      select jsonb_build_object('existing_identity', jsonb_build_object('handle', p.handle, 'display_name', p.display_name))
      from public.social_profiles p
      where p.user_id = (select auth.uid()) and decision.status = 'needs_enrollment'
    ), '{}'::jsonb)
  from (select uni_social_private.access_for(auth.uid()) as status) decision;
$$;

create function uni_social_private.viewer_can_stage_avatar()
returns boolean language sql stable security definer set search_path = '' as $$
  select uni_social_private.access_for(auth.uid()) = 'needs_enrollment';
$$;
revoke all on function uni_social_private.viewer_can_stage_avatar() from public, anon, authenticated, service_role;
grant execute on function uni_social_private.viewer_can_stage_avatar() to authenticated;

create policy social_avatar_stage on storage.objects for insert to authenticated
  with check (bucket_id = 'social-avatars'
    and owner_id = (select auth.uid())::text
    and name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$'
    and storage.operation() in ('storage.object.create', 'object.create')
    and (select uni_social_private.viewer_can_stage_avatar()));
