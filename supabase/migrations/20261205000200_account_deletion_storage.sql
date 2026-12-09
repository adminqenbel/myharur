begin;

alter table public.account_deletion_requests
  add column lease_token uuid,
  add column lease_expires_at timestamptz;

create function public.is_account_deletion_due() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.account_deletion_requests
    where user_id = auth.uid() and due_at <= now());
$$;
revoke all on function public.is_account_deletion_due() from public, anon;
grant execute on function public.is_account_deletion_due() to authenticated;
create policy account_deletion_upload_guard on storage.objects
  as restrictive for insert to authenticated
  with check (not public.is_account_deletion_due());

create function public.internal_claim_account_deletions()
returns table(user_id uuid, lease_token uuid)
language plpgsql security definer set search_path = '' as $$
declare target uuid; token uuid;
begin
  for target in select r.user_id from public.account_deletion_requests r
    where r.due_at <= now() and (r.next_attempt_at is null or r.next_attempt_at <= now())
      and (r.lease_expires_at is null or r.lease_expires_at <= now())
    order by r.due_at limit 3 for update skip locked
  loop
    token := gen_random_uuid();
    update public.account_deletion_requests r set lease_token = token,
      lease_expires_at = now() + interval '10 minutes' where r.user_id = target;
    update public.profiles set is_active = false where id = target;
    return query select target, token;
  end loop;
end $$;

create function public.internal_deletion_objects(p_user_id uuid, p_lease uuid)
returns table(id uuid, bucket_id text, path text, keep_public boolean)
language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from public.account_deletion_requests
    where user_id = p_user_id and lease_token = p_lease and lease_expires_at > now() and due_at <= now())
    then raise exception 'invalid_deletion_lease'; end if;
  return query select o.id, o.bucket_id, o.name,
    o.bucket_id = 'content-images' and exists(select 1 from public.alerts a
      where a.status = 'published' and a.deleted_at is null and o.name = any(a.image_paths))
    from storage.objects o
    where o.owner_id = p_user_id::text or o.owner = p_user_id
      or (o.bucket_id = 'content-images' and o.name like p_user_id::text || '/%')
    order by o.id limit 100;
end $$;

create function public.internal_relocate_deletion_image(p_user_id uuid, p_lease uuid, p_object_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare original text; replacement text := 'retained/' || p_object_id::text;
begin
  if not exists(select 1 from public.account_deletion_requests
    where user_id = p_user_id and lease_token = p_lease and lease_expires_at > now() and due_at <= now())
    then raise exception 'invalid_deletion_lease'; end if;
  select name into strict original from storage.objects
    where id = p_object_id and bucket_id = 'content-images'
      and (owner_id = p_user_id::text or owner = p_user_id or name like p_user_id::text || '/%');
  if not exists(select 1 from storage.objects where bucket_id = 'content-images' and name = replacement
    and owner_id is distinct from p_user_id::text and owner is distinct from p_user_id)
    then raise exception 'retained_copy_missing'; end if;
  update public.alerts set image_paths = array_replace(image_paths, original, replacement)
    where status = 'published' and deleted_at is null and original = any(image_paths);
end $$;

create function public.internal_complete_account_deletion(p_user_id uuid, p_lease uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.account_deletion_requests where user_id = p_user_id
    and lease_token = p_lease and lease_expires_at > now() and due_at <= now() for update;
  if not found then raise exception 'invalid_deletion_lease'; end if;
  if exists(select 1 from storage.objects o where o.owner_id = p_user_id::text or o.owner = p_user_id
    or (o.bucket_id = 'content-images' and o.name like p_user_id::text || '/%'))
    then raise exception 'storage_cleanup_incomplete'; end if;
  update public.alerts set created_by_uid = null,
    deleted_at = case when status = 'published' and deleted_at is null then null
      else now() - interval '30 days 1 second' end
    where created_by_uid = p_user_id;
  delete from public.user_roles where uid = p_user_id;
  delete from auth.users where id = p_user_id;
end $$;

create function public.internal_fail_account_deletion(p_user_id uuid, p_lease uuid)
returns void language sql security definer set search_path = '' as $$
  update public.account_deletion_requests
    set failed_attempts = failed_attempts + 1,
        next_attempt_at = now() + least(failed_attempts + 1, 6) * interval '1 hour',
        last_error_code = 'cleanup_failed', lease_token = null, lease_expires_at = null
    where user_id = p_user_id and lease_token = p_lease;
$$;

-- Finalization must follow Storage API cleanup through the leased worker.
create or replace function public.purge_due_accounts() returns void
language plpgsql security definer set search_path = '' as $$
begin raise exception 'use_account_purge_worker'; end $$;

do $$ declare signature text;
begin
  foreach signature in array array[
    'internal_claim_account_deletions()', 'internal_deletion_objects(uuid,uuid)',
    'internal_relocate_deletion_image(uuid,uuid,uuid)',
    'internal_complete_account_deletion(uuid,uuid)', 'internal_fail_account_deletion(uuid,uuid)']
  loop
    execute 'revoke all on function public.' || signature || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || signature || ' to service_role';
  end loop;
end $$;

select cron.schedule('myharur-account-deletion', '*/10 * * * *', $job$
  select net.http_post(
    url := (select rtrim(decrypted_secret, '/') from vault.decrypted_secrets where name = 'myharur_functions_base_url') || '/account-purge',
    headers := jsonb_build_object('Content-Type','application/json',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name = 'myharur_cron_secret')),
    body := '{}'::jsonb, timeout_milliseconds := 60000);
$job$);
commit;
