begin;
create unique index if not exists profiles_qenbel_uid_unique on public.profiles(qenbel_uid)
  where qenbel_uid is not null;

-- A verified phone may already belong to a legacy account. Require proof of
-- that legacy session and supported identity linking instead of a duplicate.
create function public.guard_qenbel_phone_signup() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_phone text := new.raw_user_meta_data ->> 'phone';
begin
  if new.raw_app_meta_data ->> 'provider' = 'custom:qenbel'
     and new.raw_user_meta_data ->> 'phone_verified' = 'true'
     and nullif(v_phone, '') is not null
     and exists(select 1 from auth.users where phone = v_phone and phone_confirmed_at is not null) then
    raise exception 'qenbel_existing_phone_requires_link';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_qenbel_phone_signup() from public, anon, authenticated;
create trigger guard_qenbel_phone_signup before insert on auth.users
  for each row execute function public.guard_qenbel_phone_signup();

create function public.sync_qenbel_identity() returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  who uuid := auth.uid();
  ident auth.identities;
  central_id uuid;
  old_bypass text := current_setting('myharur.profile_guard_bypass', true);
begin
  if who is null then raise exception 'authentication_required' using errcode = '42501'; end if;
  select * into ident from auth.identities where user_id = who and provider = 'custom:qenbel';
  if not found then raise exception 'qenbel_identity_required' using errcode = '42501'; end if;
  central_id := ident.provider_id::uuid;
  if exists(select 1 from public.profiles where id = who
    and qenbel_uid is not null and qenbel_uid <> central_id) then
    raise exception 'identity_already_connected';
  end if;
  perform set_config('myharur.profile_guard_bypass', 'on', true);
  update public.profiles set qenbel_uid = central_id,
    phone = case when ident.identity_data ->> 'phone_verified' = 'true'
      then coalesce(nullif(ident.identity_data ->> 'phone', ''), phone) else phone end,
    phone_verified = phone_verified or (ident.identity_data ->> 'phone_verified' = 'true')
    where id = who;
  perform set_config('myharur.profile_guard_bypass', coalesce(old_bypass, ''), true);
  return central_id;
end;
$$;
revoke all on function public.sync_qenbel_identity() from public, anon, authenticated;
grant execute on function public.sync_qenbel_identity() to authenticated;

create function public.internal_qenbel_login_target(p_central uuid, p_phone text)
returns uuid language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select user_id from auth.identities where provider = 'custom:qenbel' and provider_id = p_central::text),
    (select id from auth.users where phone = p_phone and phone_confirmed_at is not null
      and nullif(p_phone, '') is not null)
  );
$$;
revoke all on function public.internal_qenbel_login_target(uuid, text) from public, anon, authenticated;
grant execute on function public.internal_qenbel_login_target(uuid, text) to service_role;

-- Supabase's native manual link flow tries to confirm an email even for a
-- phone-only legacy user. This narrow migration attaches only a matching,
-- already-verified phone identity after the server validates central Auth.
-- Session minting and subsequent login still use the managed OIDC grant.
create function public.internal_link_qenbel_verified_phone(p_central uuid, p_product uuid, p_phone text)
returns void language plpgsql security definer set search_path = '' as $$
declare existing_id uuid;
begin
  if nullif(p_phone, '') is null then raise exception 'verified_phone_required'; end if;
  perform 1 from auth.users where id = p_product and phone = p_phone
    and phone_confirmed_at is not null for update;
  if not found then raise exception 'verified_phone_mismatch'; end if;
  select user_id into existing_id from auth.identities
    where provider = 'custom:qenbel' and provider_id = p_central::text;
  if existing_id is not null and existing_id <> p_product then raise exception 'identity_already_connected'; end if;
  if exists(select 1 from auth.identities where user_id = p_product
    and provider = 'custom:qenbel' and provider_id <> p_central::text) then
    raise exception 'identity_already_connected';
  end if;
  if exists(select 1 from public.profiles where id = p_product and qenbel_uid is not null and qenbel_uid <> p_central) then
    raise exception 'identity_already_connected';
  end if;
  insert into auth.identities(id, provider, provider_id, user_id, identity_data, created_at, updated_at)
    values (gen_random_uuid(), 'custom:qenbel', p_central::text, p_product,
      jsonb_build_object('sub', p_central::text, 'provider_id', p_central::text,
        'phone', p_phone, 'phone_verified', true, 'email_verified', false), now(), now())
    on conflict (provider_id, provider) do nothing;
end;
$$;
revoke all on function public.internal_link_qenbel_verified_phone(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.internal_link_qenbel_verified_phone(uuid, uuid, text) to service_role;
commit;
