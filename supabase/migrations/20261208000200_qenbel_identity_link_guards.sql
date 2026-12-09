begin;
create function public.guard_qenbel_identity_link() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.provider <> 'custom:qenbel' then return new; end if;
  if exists(select 1 from public.profiles where id = new.user_id
    and qenbel_uid is not null and qenbel_uid <> new.provider_id::uuid)
    or exists(select 1 from auth.identities where user_id = new.user_id
      and provider = 'custom:qenbel' and id <> new.id and provider_id <> new.provider_id) then
    raise exception 'identity_already_connected';
  end if;
  if new.identity_data ->> 'phone_verified' = 'true'
    and nullif(new.identity_data ->> 'phone', '') is not null
    and exists(select 1 from auth.users where phone = new.identity_data ->> 'phone'
      and phone_confirmed_at is not null and id <> new.user_id) then
    raise exception 'qenbel_verified_contact_conflict';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_qenbel_identity_link() from public, anon, authenticated;
create trigger guard_qenbel_identity_link before insert or update on auth.identities
  for each row execute function public.guard_qenbel_identity_link();
commit;
