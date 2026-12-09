-- Declarative, bounded presentation config. No auth/update/permission settings.
begin;

create or replace function public.ui_runtime_document_valid(p_document jsonb)
returns boolean language plpgsql immutable set search_path = pg_catalog as $$
declare
  b jsonb; pair record; k text; t text; ids text[] := '{}'; native_types text[] := '{}';
  main_visible boolean := false; field text; text_limit int;
begin
  if jsonb_typeof(p_document) is distinct from 'object'
     or octet_length(p_document::text) > 32768
     or p_document->'schema' is distinct from '1'::jsonb
     or coalesce(p_document->>'density', '') not in ('comfortable', 'compact')
     or jsonb_typeof(p_document->'blocks') is distinct from 'array' then return false; end if;
  if exists (select 1 from jsonb_object_keys(p_document) v where v not in ('schema','density','blocks'))
     or jsonb_array_length(p_document->'blocks') not between 1 and 12 then return false; end if;
  for b in select value from jsonb_array_elements(p_document->'blocks') loop
    if jsonb_typeof(b) is distinct from 'object' then return false; end if;
    if exists (select 1 from jsonb_object_keys(b) v
        where v not in ('id','type','visible','title','body','tone','action','shortcuts')) then return false; end if;
    k := b->>'id'; t := b->>'type';
    if jsonb_typeof(b->'id') is distinct from 'string' or k !~ '^[a-z][a-z0-9_]{0,39}$'
       or k = any(ids) or coalesce(t, '') not in ('weather','reports','sponsored','events','jobs','news','notice','shortcuts')
       or jsonb_typeof(b->'visible') is distinct from 'boolean' then return false; end if;
    ids := array_append(ids, k);
    if t not in ('notice','shortcuts') then
      if t = any(native_types) then return false; end if;
      native_types := array_append(native_types, t);
    end if;
    if t in ('weather','reports','news') and (b->>'visible')::boolean then main_visible := true; end if;
    foreach field in array array['title','body'] loop
      if b ? field then
        if jsonb_typeof(b->field) is distinct from 'object' then return false; end if;
        text_limit := case when field = 'title' then 80 else 600 end;
        for pair in select * from jsonb_each(b->field) loop
          if pair.key not in ('en','ta') or jsonb_typeof(pair.value) <> 'string'
             or char_length(pair.value #>> '{}') > text_limit
             or (pair.value #>> '{}') ~ '[\x01-\x08\x0B\x0C\x0E-\x1F]' then return false; end if;
        end loop;
      end if;
    end loop;
    if t = 'notice' and coalesce(btrim(b->'title'->>'en'), '') = '' then return false; end if;
    if coalesce(b->>'tone','info') not in ('info','success','warning') then return false; end if;
    if b ? 'tone' and jsonb_typeof(b->'tone') <> 'string' then return false; end if;
    if b ? 'action' and b->'action' <> 'null'::jsonb then
      if coalesce(b->>'action','') not in ('home','news','weather','reports','account') then return false; end if;
    end if;
    if b ? 'shortcuts' then
      if jsonb_typeof(b->'shortcuts') is distinct from 'array' then return false; end if;
      if jsonb_array_length(b->'shortcuts') > 5 or exists (
        select 1 from jsonb_array_elements(b->'shortcuts') v
        where jsonb_typeof(v) <> 'string' or v #>> '{}' not in ('home','news','weather','reports','account')
      ) or (select count(*) <> count(distinct v) from jsonb_array_elements(b->'shortcuts') v) then return false; end if;
    end if;
    if t = 'shortcuts' and coalesce(jsonb_array_length(b->'shortcuts'), 0) = 0 then return false; end if;
  end loop;
  return main_visible;
exception when others then return false;
end $$;

create table public.ui_runtime_config (
  id smallint primary key check (id = 1),
  revision bigint not null check (revision > 0),
  min_build int not null default 15 check (min_build >= 15),
  document jsonb not null check (public.ui_runtime_document_valid(document)),
  updated_at timestamptz not null default now()
);
create table public.ui_runtime_history (
  revision bigint primary key,
  document jsonb not null check (public.ui_runtime_document_valid(document)),
  note text not null check (char_length(note) <= 160),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null
);
alter table public.ui_runtime_config enable row level security;
alter table public.ui_runtime_history enable row level security;
revoke all on public.ui_runtime_config, public.ui_runtime_history from anon, authenticated;
grant select on public.ui_runtime_config to anon, authenticated;
grant select on public.ui_runtime_history to authenticated;
grant all on public.ui_runtime_config, public.ui_runtime_history to service_role;
create policy "Public read published UI" on public.ui_runtime_config for select to anon, authenticated using (true);
create policy "Super admin UI history" on public.ui_runtime_history for select to authenticated
  using (public.is_superadmin() and coalesce(auth.jwt()->>'aal','aal1') = 'aal2');

insert into public.ui_runtime_config(id, revision, document) values (1, 1, '{
  "schema":1,"density":"comfortable","blocks":[
    {"id":"weather","type":"weather","visible":true},
    {"id":"reports","type":"reports","visible":true},
    {"id":"sponsored","type":"sponsored","visible":true},
    {"id":"events","type":"events","visible":true},
    {"id":"jobs","type":"jobs","visible":true},
    {"id":"news","type":"news","visible":true}
  ]
}');
insert into public.ui_runtime_history(revision, document, note)
select revision, document, 'Original MyHarur home layout' from public.ui_runtime_config;

create or replace function public.publish_ui_runtime(
  p_expected_revision bigint, p_document jsonb, p_note text default ''
) returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare current_revision bigint; next_revision bigint;
begin
  if coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' then
    raise exception 'aal2_required' using errcode = '42501'; end if;
  if not public.is_superadmin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if not public.ui_runtime_document_valid(p_document) or p_note is null or char_length(p_note) > 160 then
    raise exception 'invalid_ui_document' using errcode = '22023'; end if;
  select revision into current_revision from public.ui_runtime_config where id = 1 for update;
  if current_revision is distinct from p_expected_revision then
    raise exception 'revision_conflict' using errcode = '40001'; end if;
  next_revision := current_revision + 1;
  insert into public.ui_runtime_history(revision, document, note, created_by)
    values (next_revision, p_document, p_note, auth.uid());
  update public.ui_runtime_config set revision = next_revision, document = p_document, updated_at = now() where id = 1;
  insert into public.crud_audit_logs(user_id, action, table_name, record_id, details)
    values (auth.uid(), 'ui.publish', 'ui_runtime_config', '1', jsonb_build_object('revision', next_revision, 'note', p_note));
  return next_revision;
end $$;
revoke all on function public.publish_ui_runtime(bigint, jsonb, text) from public, anon;
grant execute on function public.publish_ui_runtime(bigint, jsonb, text) to authenticated;
revoke all on function public.ui_runtime_document_valid(jsonb) from public;
grant execute on function public.ui_runtime_document_valid(jsonb) to service_role;
commit;
