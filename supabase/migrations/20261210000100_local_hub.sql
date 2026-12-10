begin;

insert into public.module_flags (module, enabled)
values ('local_hub', false), ('local_push', false)
on conflict (module) do nothing;

create function public.local_hub_available() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.module_flags where module = 'local_hub' and enabled);
$$;
revoke all on function public.local_hub_available() from public;
grant execute on function public.local_hub_available() to anon, authenticated;

create function public.local_account_ready(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.profiles p
    where p.id=p_uid and p.is_active and p.onboarding_state='COMPLETE')
    and not exists(select 1 from public.user_restrictions r where r.user_id=p_uid)
    and not exists(select 1 from public.account_deletion_requests r where r.user_id=p_uid);
$$;
revoke all on function public.local_account_ready(uuid) from public;

create table public.local_places (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('hospital','shop','education','scheme','bus','rail')),
  town text not null check (town in ('Harur','Dharmapuri')),
  title text not null check (length(title) between 2 and 120),
  details text not null default '' check (length(details)<=1200),
  address text check (length(address)<=250),
  phone text check (phone ~ '^\+?[0-9][0-9 ()-]{5,23}$'),
  source_url text not null check (source_url ~ '^https://[A-Za-z0-9.-]+([/?#][^[:space:]]*)?$' and length(source_url)<=800),
  verified_on date not null,
  active boolean not null default true,
  unique(kind,town,title)
);
alter table public.local_places enable row level security;
revoke all on public.local_places from public, anon, authenticated;
grant select on public.local_places to anon, authenticated;
create policy local_places_published on public.local_places for select using (active and public.local_hub_available());

create table public.local_timetable (
  id uuid primary key default gen_random_uuid(),
  mode text not null check (mode in ('bus','rail')),
  origin text not null,
  destination text not null,
  via text not null default '',
  service_days text not null,
  departure time not null,
  service text not null default '',
  source_url text not null check(source_url ~ '^https://[A-Za-z0-9.-]+([/?#][^[:space:]]*)?$'),
  verified_on date not null,
  valid_until date not null check(valid_until>=verified_on),
  unique(mode, origin, destination, service, departure, service_days)
);
create index local_timetable_lookup on public.local_timetable(mode, departure);
alter table public.local_timetable enable row level security;
revoke all on public.local_timetable from public, anon, authenticated;
grant select on public.local_timetable to anon, authenticated;
create policy local_timetable_published on public.local_timetable for select using(public.local_hub_available());

create table public.local_place_suggestions (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  kind text not null check (kind in ('shop','education','scheme')),
  town text not null check (town in ('Harur','Dharmapuri')),
  title text not null check(length(trim(title)) between 2 and 120),
  details text not null check(length(trim(details)) between 5 and 1200),
  address text check(length(address)<=250),
  phone text check(phone ~ '^\+?[0-9][0-9 ()-]{5,23}$'),
  source_url text not null check(source_url ~ '^https://[A-Za-z0-9.-]+([/?#][^[:space:]]*)?$' and length(source_url)<=800),
  status text not null default 'pending' check(status in ('pending','published','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null
);
create index local_suggestion_queue on public.local_place_suggestions(status,created_at);
create index local_suggestion_author on public.local_place_suggestions(author_id,created_at desc);
alter table public.local_place_suggestions enable row level security;
revoke all on public.local_place_suggestions from public, anon, authenticated;
grant select on public.local_place_suggestions to authenticated;
create policy local_suggestion_owner_staff on public.local_place_suggestions for select to authenticated
using (author_id=(select auth.uid()) or (select public.is_staff()));

create function public.local_suggest_place(p_kind text,p_town text,p_title text,p_details text,
  p_source text,p_address text default null,p_phone text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.local_hub_available() or not public.local_account_ready(auth.uid()) then
    raise exception 'account_unavailable' using errcode='42501';
  end if;
  perform public.enforce_rate_limit('local_suggestion', 5, interval '1 day');
  insert into public.local_place_suggestions(kind,town,title,details,source_url,address,phone)
  values(p_kind,p_town,trim(p_title),trim(p_details),trim(p_source),nullif(trim(p_address),''),nullif(trim(p_phone),''));
end;
$$;

create function public.local_review_place(p_id uuid,p_publish boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.local_place_suggestions;
begin
  if not public.is_staff() or p_publish is null then raise exception 'forbidden' using errcode='42501'; end if;
  select * into s from public.local_place_suggestions where id=p_id and status='pending' for update;
  if not found then raise exception 'already_reviewed'; end if;
  if p_publish then
    insert into public.local_places(kind,town,title,details,address,phone,source_url,verified_on)
    values(s.kind,s.town,s.title,s.details,s.address,s.phone,s.source_url,(now() at time zone 'Asia/Kolkata')::date)
    on conflict(kind,town,title) do update set details=excluded.details,address=excluded.address,
      phone=excluded.phone,source_url=excluded.source_url,verified_on=excluded.verified_on,active=true;
  end if;
  update public.local_place_suggestions set status=case when p_publish then 'published' else 'rejected' end,
    reviewed_at=now(),reviewed_by=auth.uid() where id=p_id;
end;
$$;

create table public.local_recruiters (
  user_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default false,
  suspended boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.local_recruiters enable row level security;
revoke all on public.local_recruiters from public, anon, authenticated;

create function public.local_verified_contact(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from auth.users u where u.id=p_uid and
    ((nullif(u.email,'') is not null and u.email_confirmed_at is not null)
     or (nullif(u.phone,'') is not null and u.phone_confirmed_at is not null)));
$$;
revoke all on function public.local_verified_contact(uuid) from public;

create function public.local_recruiter_enabled(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.local_account_ready(p_uid) and public.local_verified_contact(p_uid)
    and exists(select 1 from public.local_recruiters r where r.user_id=p_uid and r.enabled and not r.suspended);
$$;
revoke all on function public.local_recruiter_enabled(uuid) from public;

create function public.my_local_recruitment() returns boolean
language sql stable security definer set search_path = '' as $$
  select public.local_recruiter_enabled(auth.uid());
$$;

create function public.set_local_recruitment(p_enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.local_hub_available() or not public.local_account_ready(auth.uid()) or p_enabled is null then
    raise exception 'account_unavailable' using errcode='42501';
  end if;
  if p_enabled and not public.local_verified_contact(auth.uid()) then
    raise exception 'verified_contact_required' using errcode='42501';
  end if;
  if p_enabled and exists(select 1 from public.local_recruiters where user_id=auth.uid() and suspended) then
    raise exception 'recruitment_suspended' using errcode='42501';
  end if;
  insert into public.local_recruiters(user_id,enabled) values(auth.uid(),p_enabled)
  on conflict(user_id) do update set enabled=excluded.enabled,updated_at=now();
end;
$$;

create function public.local_suspend_recruitment(p_user uuid,p_suspended boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() or p_suspended is null then raise exception 'forbidden' using errcode='42501'; end if;
  update public.local_recruiters set suspended=p_suspended, updated_at=now() where user_id=p_user;
  if not found then raise exception 'no_recruiter'; end if;
  insert into public.crud_audit_logs(user_id,action,table_name,record_id,details)
  values(auth.uid(),'recruitment.suspended','local_recruiters',p_user::text,jsonb_build_object('suspended',p_suspended));
end;
$$;

create function public.local_job_submission_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.kind='job' and auth.uid() is not null and public.local_hub_available()
    and not public.local_recruiter_enabled(auth.uid()) then
      raise exception 'recruitment_required' using errcode='42501';
  end if;
  return new;
end;
$$;
revoke all on function public.local_job_submission_guard() from public;
create trigger local_job_submission_guard before insert on public.alerts
for each row execute function public.local_job_submission_guard();

create table public.local_applications (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.alerts(id) on delete cascade,
  applicant_id uuid not null references auth.users(id) on delete cascade,
  contact_email text,
  contact_phone text,
  note text not null default '' check(length(note)<=1000),
  status text not null default 'submitted' check(status in ('submitted','reviewed','contacted','withdrawn')),
  created_at timestamptz not null default now(),
  unique(job_id,applicant_id)
);
create index local_application_applicant on public.local_applications(applicant_id,created_at desc);
alter table public.local_applications enable row level security;
revoke all on public.local_applications from public, anon, authenticated;
grant select on public.local_applications to authenticated;

create function public.local_may_read_application(p_job uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.local_hub_available() and public.local_recruiter_enabled(auth.uid())
    and exists(select 1 from public.alerts a where a.id=p_job and a.kind='job'
      and a.created_by_uid=auth.uid() and a.deleted_at is null);
$$;
revoke all on function public.local_may_read_application(uuid) from public;
grant execute on function public.local_may_read_application(uuid) to authenticated;
create policy local_application_participants on public.local_applications for select to authenticated
using(applicant_id=(select auth.uid()) or (status<>'withdrawn' and public.local_may_read_application(job_id)));

create function public.my_local_contact() returns table(email text,phone text)
language sql stable security definer set search_path = '' as $$
  select case when u.email_confirmed_at is not null then nullif(u.email,'') end,
         case when u.phone_confirmed_at is not null then nullif(u.phone,'') end
  from auth.users u where u.id=auth.uid();
$$;

create function public.local_apply(p_job uuid,p_share_email boolean,p_share_phone boolean,p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare j public.alerts; c record;
begin
  if not public.local_hub_available() or not public.local_account_ready(auth.uid()) then
    raise exception 'account_unavailable' using errcode='42501';
  end if;
  select * into j from public.alerts where id=p_job and kind='job' and status='published' and deleted_at is null
    and (ends_at is null or ends_at>now()) and (expires_at is null or expires_at>now())
    and not public.author_blocked(created_by_uid) for share;
  if not found or j.created_by_uid is null or j.created_by_uid=auth.uid() or not public.local_recruiter_enabled(j.created_by_uid) then
    raise exception 'job_closed';
  end if;
  select * into c from public.my_local_contact();
  if not (coalesce(p_share_email,false) and c.email is not null)
     and not (coalesce(p_share_phone,false) and c.phone is not null) then
    raise exception 'choose_verified_contact';
  end if;
  perform public.enforce_rate_limit('local_application', 20, interval '1 day');
  insert into public.local_applications(job_id,applicant_id,contact_email,contact_phone,note)
  values(p_job,auth.uid(),case when p_share_email then c.email end,
    case when p_share_phone then c.phone end,trim(coalesce(p_note,'')));
end;
$$;

create table public.local_registrations (
  event_id uuid not null references public.alerts(id) on delete cascade,
  attendee_id uuid not null references auth.users(id) on delete cascade,
  attendee_name text not null,
  created_at timestamptz not null default now(),
  primary key(event_id,attendee_id)
);
create index local_registration_attendee on public.local_registrations(attendee_id,created_at desc);
alter table public.local_registrations enable row level security;
revoke all on public.local_registrations from public, anon, authenticated;
grant select on public.local_registrations to authenticated;
create policy local_registration_participants on public.local_registrations for select to authenticated
using(attendee_id=(select auth.uid()) or exists(select 1 from public.alerts a where a.id=event_id
  and a.created_by_uid=(select auth.uid()) and a.kind='event' and a.deleted_at is null));

create function public.local_register_event(p_event uuid,p_join boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.alerts; v_name text;
begin
  if auth.uid() is null or p_join is null then raise exception 'authentication_required' using errcode='42501'; end if;
  if not p_join then
    delete from public.local_registrations where event_id=p_event and attendee_id=auth.uid();
    return;
  end if;
  if not public.local_hub_available() or not public.local_account_ready(auth.uid()) then
    raise exception 'account_unavailable' using errcode='42501';
  end if;
  select * into e from public.alerts where id=p_event and kind='event' and status='published' and deleted_at is null
    and coalesce(ends_at,starts_at)>now() and (expires_at is null or expires_at>now())
    and not public.author_blocked(created_by_uid) for share;
  if not found or e.created_by_uid=auth.uid() then raise exception 'event_closed'; end if;
  select coalesce(nullif(trim(full_name),''),'MyHarur member') into v_name from public.profiles where id=auth.uid();
  perform public.enforce_rate_limit('local_event_join', 20, interval '1 day');
  insert into public.local_registrations(event_id,attendee_id,attendee_name) values(p_event,auth.uid(),v_name)
  on conflict(event_id,attendee_id) do nothing;
end;
$$;

create table public.local_notification_inbox (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check(kind in ('job','event','news','weather','events')),
  item_id uuid,
  town text check(town in ('harur','dharmapuri')),
  title text not null,
  title_ta text not null,
  body text not null default '',
  body_ta text not null default '',
  dedupe_key text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  unique(user_id,dedupe_key)
);
create index local_notification_recent on public.local_notification_inbox(user_id,created_at desc);
alter table public.local_notification_inbox enable row level security;
revoke all on public.local_notification_inbox from public, anon, authenticated;
grant select,update(read_at) on public.local_notification_inbox to authenticated;
create policy local_inbox_read on public.local_notification_inbox for select to authenticated using(user_id=(select auth.uid()));
create policy local_inbox_mark on public.local_notification_inbox for update to authenticated
using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));

create function public.local_application_event() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_owner uuid;
begin
  if tg_op='INSERT' then
    select created_by_uid into v_owner from public.alerts where id=new.job_id;
    if v_owner is not null then
      insert into public.local_notification_inbox(user_id,kind,item_id,title,title_ta,body,body_ta,dedupe_key)
      values(v_owner,'job',new.job_id,'New job application','புதிய வேலை விண்ணப்பம்',
        'Open MyHarur to review the application.','விண்ணப்பத்தைப் பார்க்க MyHarur-ஐத் திறக்கவும்.',new.id::text||':submitted');
    end if;
  elsif old.status is distinct from new.status and new.status in ('reviewed','contacted') then
    insert into public.local_notification_inbox(user_id,kind,item_id,title,title_ta,body,body_ta,dedupe_key)
    values(new.applicant_id,'job',new.job_id,'Job application update','வேலை விண்ணப்ப நிலை',
      'Open MyHarur to see your application status.','விண்ணப்ப நிலையைப் பார்க்க MyHarur-ஐத் திறக்கவும்.',new.id::text||':'||new.status)
    on conflict(user_id,dedupe_key) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function public.local_application_event() from public;
create trigger local_application_event after insert or update on public.local_applications
for each row execute function public.local_application_event();

create function public.local_application_status(p_id uuid,p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.local_applications;
begin
  select * into a from public.local_applications where id=p_id for update;
  if not found or auth.uid() is null then raise exception 'forbidden' using errcode='42501'; end if;
  if a.applicant_id=auth.uid() and p_status='withdrawn' then
    update public.local_applications set status='withdrawn',contact_email=null,contact_phone=null,note='' where id=p_id;
  elsif public.local_may_read_application(a.job_id) and
    ((a.status='submitted' and p_status='reviewed') or (a.status in ('submitted','reviewed') and p_status='contacted')) then
    update public.local_applications set status=p_status where id=p_id;
  else
    raise exception 'forbidden' using errcode='42501';
  end if;
end;
$$;

revoke all on function public.local_suggest_place(text,text,text,text,text,text,text), public.local_review_place(uuid,boolean),
  public.my_local_recruitment(), public.set_local_recruitment(boolean), public.local_suspend_recruitment(uuid,boolean),
  public.my_local_contact(), public.local_apply(uuid,boolean,boolean,text), public.local_register_event(uuid,boolean),
  public.local_application_status(uuid,text) from public, anon;
grant execute on function public.local_suggest_place(text,text,text,text,text,text,text), public.local_review_place(uuid,boolean),
  public.my_local_recruitment(), public.set_local_recruitment(boolean), public.local_suspend_recruitment(uuid,boolean),
  public.my_local_contact(), public.local_apply(uuid,boolean,boolean,text), public.local_register_event(uuid,boolean),
  public.local_application_status(uuid,text) to authenticated;

insert into public.local_places(kind,town,title,details,address,phone,source_url,verified_on) values
('hospital','Dharmapuri','Government Medical College and Hospital','Government hospital with an official directory contact.','Salem Main Road, Dharmapuri 636701','04342-233600','https://dharmapuri.nic.in/public-utility/government-medical-college-and-hospital-dharmapuri/','2026-12-10'),
('hospital','Harur','Government Hospital Harur','Listed by the Dharmapuri District Health Department. Direct hospital phone is awaiting verification.','Harur, Dharmapuri',null,'https://dharmapuri.nic.in/health/','2026-12-10'),
('shop','Harur','Harur Agricultural Producers Cooperative Marketing Society','Cooperative marketing and retail enquiries. Call for outlet hours.','Salem Main Road, Harur 636903','04346-222028','https://rcs.tn.gov.in/mpd_cooperative_3.php','2026-12-10'),
('shop','Dharmapuri','Dharmapuri District Consumer Cooperative Wholesale Store','District consumer cooperative store listed by the Registrar of Cooperative Societies.','5/16-A, Agro Service, Senthil Nagar, Dharmapuri',null,'https://www.rcs.tn.gov.in/consumer_cooperative.php','2026-12-10'),
('education','Harur','Government Arts and Science College, Harur','See the affiliated-college directory for the official college contact.','Harur, Dharmapuri 636903','04346-222212','https://www.periyaruniversity.ac.in/centre/CompCentre/css/Affiliated_Colleges.php','2026-12-10'),
('education','Dharmapuri','Government Medical College, Dharmapuri','See the government institution listing for its official website.','Salem Main Road, Dharmapuri 636701',null,'https://dharmapuri.nic.in/public-utility/government-medical-college-and-hospital-dharmapuri/','2026-12-10'),
('scheme','Harur','Government schemes finder','Find government schemes and see how to apply on the official portal.',null,null,'https://www.myscheme.gov.in/','2026-12-10'),
('scheme','Dharmapuri','Government schemes finder','Find government schemes and see how to apply on the official portal.',null,null,'https://www.myscheme.gov.in/','2026-12-10'),
('bus','Harur','TNSTC bus enquiry','Use the official enquiry for routes and dates. Local departures may need confirmation with the bus stand.',null,null,'https://www.tnstc.in/OTRSOnline/','2026-12-10'),
('bus','Dharmapuri','TNSTC bus enquiry','Use the official enquiry for routes and dates. Local departures may need confirmation with the bus stand.',null,null,'https://www.tnstc.in/OTRSOnline/','2026-12-10'),
('bus','Harur','Harur bus stand','Public contact listed by TNSTC. Call to confirm departures.','Harur Bus Stand, Harur','9489900779','https://www.tnstc.in/Tamil_2025/inner_pages_2025_Tamil/pdf/History-of-TNSTC-Salem.pdf#page=6','2026-12-10'),
('bus','Dharmapuri','Dharmapuri mofussil bus stand','Public contact listed by TNSTC. Call to confirm departures.','Dharmapuri Mofussil Bus Stand','9489900792','https://www.tnstc.in/Tamil_2025/inner_pages_2025_Tamil/pdf/History-of-TNSTC-Salem.pdf#page=6','2026-12-10'),
('bus','Harur','Dharmapuri to Harur via Morappur','Government College of Engineering lists 266A, 260D and 240A among buses on this route. Confirm your stop and departure with TNSTC.',null,'9489900779','https://gcedpi.edu.in/map-gcedpi-0','2026-12-10'),
('bus','Dharmapuri','Dharmapuri to Harur via Morappur','Government College of Engineering lists 266A, 260D and 240A among buses on this route. Confirm your stop and departure with TNSTC.',null,'9489900792','https://gcedpi.edu.in/map-gcedpi-0','2026-12-10'),
('bus','Dharmapuri','Dharmapuri to Bommidi','Government College of Engineering lists 140A, 143A and 143B among buses on this route. Confirm your stop and departure with TNSTC.',null,'9489900792','https://gcedpi.edu.in/map-gcedpi-0','2026-12-10'),
('rail','Harur','Morappur (MAP)','Search MAP in Indian Railways NTES to check the train schedule.','Morappur Railway Station',null,'https://enquiry.indianrail.gov.in/mntes/','2026-12-10'),
('rail','Harur','Bommidi (BQI)','Search BQI in Indian Railways NTES to check the train schedule.','Bommidi Railway Station',null,'https://enquiry.indianrail.gov.in/mntes/','2026-12-10'),
('rail','Dharmapuri','Dharmapuri (DPJ)','Search DPJ in Indian Railways NTES to check the train schedule.','Dharmapuri Railway Station',null,'https://enquiry.indianrail.gov.in/mntes/','2026-12-10');

commit;
