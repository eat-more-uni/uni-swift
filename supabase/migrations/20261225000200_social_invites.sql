create table uni_social_private.invites (
  id uuid primary key default gen_random_uuid(),
  inviter_id uuid not null references public.social_profiles(id) on delete cascade,
  token_hash bytea not null unique,
  expires_at timestamptz not null,
  redeemed_by uuid references public.social_profiles(id) on delete set null,
  redeemed_at timestamptz,
  created_at timestamptz not null default now(),
  check ((redeemed_at is null) or (redeemed_at >= created_at))
);
create index invites_inviter_idx on uni_social_private.invites (inviter_id, expires_at)
  where redeemed_at is null;

alter table uni_social_private.invites enable row level security;
revoke all on table uni_social_private.invites from public, anon, authenticated, service_role;

create function uni_social_private.invite_hash(invite_token text)
returns bytea language sql immutable set search_path = '' as $$
  select pg_catalog.sha256(pg_catalog.convert_to(invite_token, 'UTF8'));
$$;

create function public.create_social_invite()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  issued text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  expiry timestamptz := now() + interval '7 days';
begin
  perform uni_social_private.lock_relationship(viewer, viewer);
  if (select count(*) from uni_social_private.invites
      where inviter_id = viewer and redeemed_at is null and expires_at > now()) >= 10 then
    raise sqlstate 'PT429' using message = 'Too many open invites';
  end if;
  insert into uni_social_private.invites (inviter_id, token_hash, expires_at)
    values (viewer, uni_social_private.invite_hash(issued), expiry);
  return jsonb_build_object('token', issued, 'expires_at', expiry);
end;
$$;

create function public.preview_social_invite(invite_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  result jsonb;
begin
  perform uni_social_private.charge_relationship_rate(viewer, 'lookup', 30, interval '1 minute');
  select jsonb_build_object('handle', p.handle, 'display_name', p.display_name)
    into result
    from uni_social_private.invites i
    join public.social_profiles p on p.id = i.inviter_id
    where i.token_hash = uni_social_private.invite_hash(invite_token)
      and i.redeemed_at is null and i.expires_at > now() and i.inviter_id <> viewer
      and uni_social_private.can_read_social_as(viewer, i.inviter_id, 'public');
  return result;
end;
$$;

create function public.redeem_social_invite(invite_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  viewer uuid := uni_social_private.require_social_viewer();
  invite uni_social_private.invites%rowtype;
  edge uni_social_private.relationships%rowtype;
  inviter_handle text;
begin
  perform uni_social_private.charge_relationship_rate(viewer, 'lookup', 30, interval '1 minute');
  select * into invite from uni_social_private.invites
    where token_hash = uni_social_private.invite_hash(invite_token) for update;
  if not found or invite.redeemed_at is not null or invite.expires_at <= now()
      or invite.inviter_id = viewer
      or not uni_social_private.can_read_social_as(viewer, invite.inviter_id, 'public') then
    raise no_data_found using message = 'Invite is unavailable';
  end if;

  perform uni_social_private.lock_relationship(viewer, invite.inviter_id);
  if uni_social_private.require_social_viewer() is distinct from viewer then
    raise insufficient_privilege using message = 'Social access is unavailable';
  end if;
  select * into edge from uni_social_private.relationships
    where low_id = least(viewer, invite.inviter_id) and high_id = greatest(viewer, invite.inviter_id);
  if edge.request_id is null then
    perform uni_social_private.charge_relationship_rate(viewer, 'request', 10, interval '1 hour');
    if (select count(*) from uni_social_private.relationships r
        where r.requester_id = viewer and not r.accepted and r.request_id is not null) >= 10 then
      raise sqlstate 'PT429' using message = 'Too many pending requests';
    end if;
    insert into uni_social_private.relationships (low_id, high_id, requester_id, request_id)
      values (least(viewer, invite.inviter_id), greatest(viewer, invite.inviter_id), viewer, gen_random_uuid())
      returning * into edge;
  end if;

  update uni_social_private.invites set redeemed_by = viewer, redeemed_at = now() where id = invite.id;
  select handle into inviter_handle from public.social_profiles where id = invite.inviter_id;
  return jsonb_build_object('state', uni_social_private.relationship_state(edge, viewer),
    'request_id', edge.request_id, 'handle', inviter_handle);
end;
$$;

revoke all on function uni_social_private.invite_hash(text),
  public.create_social_invite(), public.preview_social_invite(text), public.redeem_social_invite(text)
  from public, anon, authenticated, service_role;
grant execute on function public.create_social_invite(), public.preview_social_invite(text),
  public.redeem_social_invite(text) to authenticated;
