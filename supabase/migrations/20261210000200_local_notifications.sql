begin;

alter table public.notification_prefs
  add column local_personal boolean not null default true,
  add column local_news boolean not null default false,
  add column local_daily boolean not null default false,
  add column local_town text not null default 'harur' check(local_town in ('harur','dharmapuri'));

create function public.my_local_notification_prefs()
returns table(local_personal boolean,local_news boolean,local_daily boolean,local_town text)
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null then return; end if;
  insert into public.notification_prefs(user_id) values(auth.uid()) on conflict do nothing;
  return query select p.local_personal,p.local_news,p.local_daily,p.local_town
    from public.notification_prefs p where p.user_id=auth.uid();
end;
$$;
create function public.set_local_notification_prefs(p_personal boolean,p_news boolean,p_daily boolean,p_town text)
returns void language plpgsql security definer set search_path='' as $$
begin
  if not public.local_account_ready(auth.uid()) then raise exception 'forbidden' using errcode='42501'; end if;
  insert into public.notification_prefs(user_id,local_personal,local_news,local_daily,local_town)
  values(auth.uid(),p_personal,p_news,p_daily,p_town)
  on conflict(user_id) do update set local_personal=excluded.local_personal,local_news=excluded.local_news,
    local_daily=excluded.local_daily,local_town=excluded.local_town,updated_at=now();
end;
$$;
revoke all on function public.my_local_notification_prefs(),public.set_local_notification_prefs(boolean,boolean,boolean,text) from public,anon;
grant execute on function public.my_local_notification_prefs(),public.set_local_notification_prefs(boolean,boolean,boolean,text) to authenticated;

create function public.local_registration_notice() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  insert into public.local_notification_inbox(user_id,kind,item_id,title,title_ta,body,body_ta,dedupe_key)
  values(new.attendee_id,'event',new.event_id,'Event registration confirmed','நிகழ்வுப் பதிவு உறுதிசெய்யப்பட்டது',
    'Open MyHarur to see your registration.','உங்கள் பதிவைப் பார்க்க MyHarur-ஐத் திறக்கவும்.',
    'registered:'||new.event_id::text)
  on conflict(user_id,dedupe_key) do nothing;
  return new;
end;
$$;
revoke all on function public.local_registration_notice() from public;
create trigger local_registration_notice after insert on public.local_registrations
for each row execute function public.local_registration_notice();

create table public.local_push_outbox (
  id uuid primary key default gen_random_uuid(),
  inbox_id uuid not null references public.local_notification_inbox(id) on delete cascade,
  token text not null references public.push_tokens(token) on delete cascade,
  attempts integer not null default 0,
  ready_at timestamptz not null default now(),
  sent_at timestamptz,
  unique(inbox_id,token)
);
alter table public.local_push_outbox enable row level security;
revoke all on public.local_push_outbox from public,anon,authenticated;
create index local_push_outbox_ready on public.local_push_outbox(ready_at) where sent_at is null;
create index local_push_outbox_token on public.local_push_outbox(token);
create index local_notification_push_window on public.local_notification_inbox(created_at desc);

create function public.internal_local_prepare(p_weather jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare
  local_now timestamp := now() at time zone 'Asia/Kolkata';
  slot text;
begin
  if not public.local_hub_available() or local_now::time < time '07:00' or local_now::time >= time '22:00'
    or not pg_try_advisory_xact_lock(710249) then return; end if;

  slot := case when local_now::time >= time '08:00' and local_now::time < time '09:00' then 'morning'
               when local_now::time >= time '18:30' and local_now::time < time '19:30' then 'evening' end;
  if slot is not null then
    insert into public.local_notification_inbox(user_id,kind,item_id,town,title,title_ta,body,body_ta,dedupe_key)
    select p.user_id, case when choice.id is null then 'weather' else 'events' end, choice.id, p.local_town,
           case when choice.id is null then 'Local weather' else 'Coming up near you' end,
           case when choice.id is null then 'உள்ளூர் வானிலை' else 'வரவிருக்கும் நிகழ்வு' end,
           coalesce(choice.title, p_weather->p.local_town->>'en',
             case p.local_town when 'harur' then 'Open the Harur forecast in MyHarur.' else 'Open the Dharmapuri forecast in MyHarur.' end),
           coalesce(choice.title, p_weather->p.local_town->>'ta',
             case p.local_town when 'harur' then 'அரூர் வானிலை முன்னறிவிப்பை MyHarur-ல் பாருங்கள்.' else 'தருமபுரி வானிலை முன்னறிவிப்பை MyHarur-ல் பாருங்கள்.' end),
           'daily:'||local_now::date::text||':'||slot
    from public.notification_prefs p
    left join lateral (
      select a.id,a.title from public.alerts a
      where slot='evening' and a.kind='event' and a.status='published' and a.deleted_at is null
        and a.starts_at>now() and a.starts_at<now()+interval '7 days'
        and (a.expires_at is null or a.expires_at>now())
        and lower(coalesce(a.location_text,'')) like '%'||p.local_town||'%'
        and not exists(select 1 from public.user_blocks b where b.blocker=p.user_id and b.blocked=a.created_by_uid)
      order by a.starts_at limit 1
    ) choice on true
    where p.local_daily and public.local_account_ready(p.user_id)
    on conflict(user_id,dedupe_key) do nothing;
  end if;

  -- One current automated headline on an opt-in day, with a two-day gap between news alerts.
  if local_now::time >= time '12:00' and local_now::time < time '13:00' then
    insert into public.local_notification_inbox(user_id,kind,item_id,title,title_ta,body,body_ta,dedupe_key)
    select p.user_id,'news',a.id,'Local news','உள்ளூர் செய்திகள்',a.title,a.title,'news:'||a.id::text
    from public.notification_prefs p
    cross join lateral (
      select n.id,n.title from public.news_articles n
      where n.published_at>now()-interval '16 hours' and n.published_at<=now()
        and n.region in (p.local_town,'both')
      order by n.published_at desc limit 1
    ) a
    where p.local_news and public.local_account_ready(p.user_id)
      and not exists(select 1 from public.local_notification_inbox i where i.user_id=p.user_id
        and i.kind='news' and i.created_at>now()-interval '2 days')
    on conflict(user_id,dedupe_key) do nothing;
  end if;

  if not exists(select 1 from public.module_flags where module='local_push' and enabled) then return; end if;
  insert into public.local_push_outbox(inbox_id,token)
  select i.id,t.token from public.local_notification_inbox i
  join public.notification_prefs p on p.user_id=i.user_id and p.enabled
  join public.push_tokens t on t.user_id=i.user_id and t.platform='android'
  where i.created_at>now()-interval '12 hours' and i.read_at is null
    and public.local_account_ready(i.user_id)
    and case i.kind when 'job' then p.local_personal when 'event' then p.local_personal
      when 'news' then p.local_news else p.local_daily end
  on conflict(inbox_id,token) do nothing;
end;
$$;

create function public.internal_local_claim()
returns table(id uuid,inbox_id uuid,token text,title text,body text)
language plpgsql security definer set search_path='' as $$
declare local_time time := (now() at time zone 'Asia/Kolkata')::time;
begin
  if local_time < time '07:00' or local_time >= time '22:00' or not public.local_hub_available()
    or not exists(select 1 from public.module_flags where module='local_push' and enabled) then return; end if;
  return query
    with eligible as (
      select o.id from public.local_push_outbox o
      join public.local_notification_inbox i on i.id=o.inbox_id
      join public.notification_prefs p on p.user_id=i.user_id and p.enabled
      join public.push_tokens t on t.token=o.token and t.user_id=i.user_id and t.platform='android'
      where o.sent_at is null and o.attempts<5 and o.ready_at<=now()
        and i.created_at>now()-interval '12 hours' and i.read_at is null
        and public.local_account_ready(i.user_id)
        and case i.kind when 'job' then p.local_personal when 'event' then p.local_personal
          when 'news' then p.local_news else p.local_daily end
      order by o.ready_at,o.id limit 80 for update of o skip locked
    ), claimed as (
      update public.local_push_outbox o set attempts=o.attempts+1,
        ready_at=now()+interval '5 minutes'*(o.attempts+1)
      from eligible e where e.id=o.id returning o.*
    )
    select o.id,i.id,o.token,
      case t.lang when 'ta' then i.title_ta else i.title end,
      case t.lang when 'ta' then i.body_ta else i.body end
    from claimed o join public.local_notification_inbox i on i.id=o.inbox_id
      join public.push_tokens t on t.token=o.token and t.user_id=i.user_id;
end;
$$;

create function public.internal_local_complete(p_sent uuid[]) returns void
language sql security definer set search_path='' as $$
  update public.local_push_outbox set sent_at=now() where id=any(p_sent);
$$;

revoke all on function public.internal_local_prepare(jsonb), public.internal_local_claim(), public.internal_local_complete(uuid[]) from public,anon,authenticated;
grant execute on function public.internal_local_prepare(jsonb), public.internal_local_claim(), public.internal_local_complete(uuid[]) to service_role;

do $$
begin
  if to_regnamespace('cron') is null or to_regnamespace('vault') is null or to_regnamespace('net') is null then return; end if;
  perform cron.schedule('myharur-local-notifications','*/5 * * * *',$job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name='myharur_functions_base_url')||'/local-notifications',
      headers := jsonb_build_object('Content-Type','application/json','x-cron-secret',
        (select decrypted_secret from vault.decrypted_secrets where name='myharur_cron_secret')),
      body := '{}'::jsonb, timeout_milliseconds := 55000)
    where public.local_hub_available()
      and (now() at time zone 'Asia/Kolkata')::time between time '07:00' and time '21:59:59.999999'
      and exists(select 1 from vault.decrypted_secrets where name='myharur_functions_base_url')
      and exists(select 1 from vault.decrypted_secrets where name='myharur_cron_secret');
  $job$);
  perform cron.schedule('myharur-local-inbox-prune','45 21 * * *',
    $job$delete from public.local_notification_inbox where created_at<now()-interval '90 days'$job$);
end;
$$;

commit;
