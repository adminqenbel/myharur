-- Schema 2 channel. Schema 1 remains available unchanged to build 15.
begin;
create function public.ui_runtime_screen_valid(p_name text, p_screen jsonb)
returns boolean language plpgsql immutable set search_path = pg_catalog as $$
declare allowed text[]; optional_blocks text[]; text_keys text[]; block text; pair record; translation record; lim int;
begin
  case p_name
    when 'login' then allowed := array['brand','intro','methods','guest','notice','footer']; optional_blocks := array['brand','intro','notice']; text_keys := array['signin_subtitle','register_title','register_subtitle','email_title','phone_title','notice_title','notice_body'];
    when 'onboarding' then allowed := array['heading','notice','form']; optional_blocks := array['notice']; text_keys := array['username_title','username_subtitle','password_title','password_subtitle','profile_title','profile_subtitle','occupation_title','occupation_subtitle','notice_title','notice_body'];
    when 'account' then allowed := array['identity','privacy','staff','profile','preferences','signin','safety','support','switcher','session','notice','footer']; optional_blocks := array['notice','footer']; text_keys := array['title','profile_title','preferences_title','signin_title','safety_title','support_title','notice_title','notice_body'];
    else return false;
  end case;
  if jsonb_typeof(p_screen) is distinct from 'object'
     or exists(select 1 from jsonb_object_keys(p_screen) k where k not in ('order','hidden','density','surface','alignment','accent','copy','method_order'))
     or jsonb_typeof(p_screen->'order') is distinct from 'array'
     or jsonb_typeof(p_screen->'hidden') is distinct from 'array'
     or jsonb_typeof(p_screen->'copy') is distinct from 'object'
     or coalesce(p_screen->>'density','') not in ('compact','comfortable')
     or coalesce(p_screen->>'surface','') not in ('plain','outlined')
     or coalesce(p_screen->>'alignment','') not in ('start','center')
     or coalesce(p_screen->>'accent','') not in ('blue','indigo','teal') then return false; end if;
  if jsonb_array_length(p_screen->'order') <> cardinality(allowed)
     or exists(select 1 from jsonb_array_elements_text(p_screen->'order') k where not k = any(allowed))
     or (select count(*) <> count(distinct k) from jsonb_array_elements_text(p_screen->'order') k)
     or exists(select 1 from jsonb_array_elements_text(p_screen->'hidden') k where not k = any(optional_blocks))
     or (select count(*) <> count(distinct k) from jsonb_array_elements_text(p_screen->'hidden') k) then return false; end if;
  if p_name = 'login' then
    if jsonb_typeof(p_screen->'method_order') is distinct from 'array'
       or jsonb_array_length(p_screen->'method_order') <> 3
       or exists(select 1 from jsonb_array_elements_text(p_screen->'method_order') k where k not in ('google','email','other'))
       or (select count(*) <> count(distinct k) from jsonb_array_elements_text(p_screen->'method_order') k) then return false; end if;
  elsif p_screen ? 'method_order' then return false;
  end if;
  for pair in select * from jsonb_each(p_screen->'copy') loop
    if not pair.key = any(text_keys) or jsonb_typeof(pair.value) <> 'object' then return false; end if;
    lim := case when pair.key = 'notice_body' then 600 when pair.key like '%subtitle' then 240 else 80 end;
    for translation in select * from jsonb_each(pair.value) loop
      if translation.key not in ('en','ta') or jsonb_typeof(translation.value) <> 'string'
         or char_length(translation.value #>> '{}') > lim
         or (translation.value #>> '{}') ~ '[\x01-\x08\x0B\x0C\x0E-\x1F]' then return false; end if;
    end loop;
  end loop;
  return true;
exception when others then return false;
end $$;
create function public.ui_runtime_document_v2_valid(p_document jsonb)
returns boolean language plpgsql immutable set search_path = pg_catalog as $$
begin
  if jsonb_typeof(p_document) is distinct from 'object' or octet_length(p_document::text) > 32768
     or p_document->'schema' is distinct from '2'::jsonb
     or exists(select 1 from jsonb_object_keys(p_document) k where k not in ('schema','density','blocks','screens'))
     or jsonb_typeof(p_document->'screens') is distinct from 'object'
     or (select count(*) from jsonb_object_keys(p_document->'screens')) <> 3
     or exists(select 1 from jsonb_object_keys(p_document->'screens') k where k not in ('login','onboarding','account')) then return false; end if;
  return public.ui_runtime_document_valid(jsonb_build_object('schema',1,'density',p_document->'density','blocks',p_document->'blocks'))
    and public.ui_runtime_screen_valid('login',p_document->'screens'->'login')
    and public.ui_runtime_screen_valid('onboarding',p_document->'screens'->'onboarding')
    and public.ui_runtime_screen_valid('account',p_document->'screens'->'account');
exception when others then return false;
end $$;
create table public.ui_runtime_config_v2 (
  id smallint primary key check (id = 1),
  revision bigint not null check (revision > 0),
  min_build int not null default 16 check (min_build >= 16),
  document jsonb not null check (public.ui_runtime_document_v2_valid(document)),
  updated_at timestamptz not null default now()
);
create table public.ui_runtime_history_v2 (
  revision bigint primary key,
  document jsonb not null check (public.ui_runtime_document_v2_valid(document)),
  note text not null check (char_length(note) <= 160),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null
);
alter table public.ui_runtime_config_v2 enable row level security;
alter table public.ui_runtime_history_v2 enable row level security;
revoke all on public.ui_runtime_config_v2, public.ui_runtime_history_v2 from anon, authenticated;
grant select on public.ui_runtime_config_v2 to anon, authenticated;
grant select on public.ui_runtime_history_v2 to authenticated;
grant all on public.ui_runtime_config_v2, public.ui_runtime_history_v2 to service_role;
create policy "Public read published UI" on public.ui_runtime_config_v2 for select to anon, authenticated using (true);
create policy "Super admin UI history" on public.ui_runtime_history_v2 for select to authenticated
  using (public.is_superadmin() and coalesce(auth.jwt()->>'aal','aal1') = 'aal2');

insert into public.ui_runtime_config_v2(id,revision,min_build,document) select 1,1,16,document || jsonb_build_object('schema',2,'screens','{"login": {"order": ["brand", "intro", "methods", "guest", "notice", "footer"], "hidden": ["notice"], "density": "comfortable", "surface": "plain", "alignment": "start", "accent": "blue", "copy": {}, "method_order": ["google", "email", "other"]}, "onboarding": {"order": ["heading", "notice", "form"], "hidden": ["notice"], "density": "comfortable", "surface": "plain", "alignment": "start", "accent": "blue", "copy": {}}, "account": {"order": ["identity", "privacy", "staff", "profile", "preferences", "signin", "safety", "support", "switcher", "session", "notice", "footer"], "hidden": ["notice"], "density": "comfortable", "surface": "plain", "alignment": "start", "accent": "blue", "copy": {}}}'::jsonb) from public.ui_runtime_config where id=1;
insert into public.ui_runtime_history_v2(revision,document,note) select revision,document,'Schema 2: preserve current home and native screen defaults' from public.ui_runtime_config_v2;
create function public.publish_ui_runtime_v2(
  p_expected_revision bigint, p_document jsonb, p_note text default ''
) returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare current_revision bigint; next_revision bigint;
begin
  if coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' then
    raise exception 'aal2_required' using errcode = '42501'; end if;
  if not public.is_superadmin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if not public.ui_runtime_document_v2_valid(p_document) or p_note is null or char_length(p_note) > 160 then
    raise exception 'invalid_ui_document' using errcode = '22023'; end if;
  select revision into current_revision from public.ui_runtime_config_v2 where id = 1 for update;
  if current_revision is distinct from p_expected_revision then
    raise exception 'revision_conflict' using errcode = '40001'; end if;
  next_revision := current_revision + 1;
  insert into public.ui_runtime_history_v2(revision, document, note, created_by)
    values (next_revision, p_document, p_note, auth.uid());
  update public.ui_runtime_config_v2 set revision = next_revision, document = p_document, updated_at = now() where id = 1;
  insert into public.crud_audit_logs(user_id, action, table_name, record_id, details)
    values (auth.uid(), 'ui.publish', 'ui_runtime_config_v2', '1', jsonb_build_object('revision', next_revision, 'note', p_note));
  return next_revision;
end $$;
revoke all on function public.publish_ui_runtime_v2(bigint, jsonb, text) from public, anon;
grant execute on function public.publish_ui_runtime_v2(bigint, jsonb, text) to authenticated;
revoke all on function public.ui_runtime_screen_valid(text,jsonb) from public;
grant execute on function public.ui_runtime_screen_valid(text,jsonb) to service_role;
revoke all on function public.ui_runtime_document_v2_valid(jsonb) from public;
grant execute on function public.ui_runtime_document_v2_valid(jsonb) to service_role;
commit;
