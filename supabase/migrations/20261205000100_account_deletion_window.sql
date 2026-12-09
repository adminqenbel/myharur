begin;

create table public.account_deletion_requests (
  user_id uuid primary key references auth.users(id) on delete cascade,
  requested_at timestamptz not null,
  due_at timestamptz not null,
  failed_attempts integer not null default 0,
  next_attempt_at timestamptz,
  last_error_code text,
  check (due_at between requested_at + interval '336 hours' and requested_at + interval '720 hours')
);
create index account_deletion_due on public.account_deletion_requests(due_at);
alter table public.account_deletion_requests enable row level security;
revoke all on public.account_deletion_requests from public, anon, authenticated;

create function public.request_account_deletion(p_days integer default 14)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  deadline timestamptz;
begin
  if uid is null then raise exception 'authentication_required'; end if;
  if p_days is null or p_days not between 14 and 30 then raise exception 'invalid_window'; end if;
  insert into public.account_deletion_requests as r (user_id, requested_at, due_at)
    values (uid, now(), now() + p_days * interval '24 hours')
    on conflict (user_id) do update set due_at = r.due_at
    returning due_at into deadline;
  return deadline;
end $$;

-- Older APKs call this exact signature. They must receive the same grace period.
create or replace function public.delete_my_account() returns void
language sql security definer set search_path = '' as $$
  select public.request_account_deletion(14);
$$;

create function public.my_deletion_due_at() returns timestamptz
language sql stable security definer set search_path = '' as $$
  select due_at from public.account_deletion_requests where user_id = auth.uid();
$$;

create function public.cancel_account_deletion() returns boolean
language sql security definer set search_path = '' as $$
  with cancelled as (
    delete from public.account_deletion_requests where user_id = auth.uid() and due_at > now()
    returning user_id
  ) select exists (select 1 from cancelled);
$$;

create function public.purge_due_accounts() returns void
language plpgsql security definer set search_path = '' as $$
declare
  target uuid;
begin
  for target in select user_id from public.account_deletion_requests
    where due_at <= now() and (next_attempt_at is null or next_attempt_at <= now())
    order by due_at limit 50 for update skip locked
  loop
    begin
      update public.alerts set created_by_uid = null where created_by_uid = target;
      delete from public.user_roles where uid = target;
      delete from auth.users where id = target;
    exception when others then
      -- Each account has its own subtransaction so a blocked deletion can retry
      -- without rolling back the other accounts. Store only the SQLSTATE.
      update public.account_deletion_requests
         set failed_attempts = failed_attempts + 1,
             next_attempt_at = now() + least(failed_attempts + 1, 6) * interval '1 hour',
             last_error_code = sqlstate
       where user_id = target;
    end;
  end loop;
end $$;
revoke all on function public.purge_due_accounts() from public, anon, authenticated, service_role;
revoke all on function public.request_account_deletion(integer), public.delete_my_account(),
  public.my_deletion_due_at(), public.cancel_account_deletion() from public, anon;
grant execute on function public.request_account_deletion(integer), public.delete_my_account(),
  public.my_deletion_due_at(), public.cancel_account_deletion() to authenticated;
select cron.schedule('myharur-account-deletion', '*/10 * * * *', 'select public.purge_due_accounts()');
commit;
