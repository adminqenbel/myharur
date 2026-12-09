-- Included in the runtime-3 migration by tools/build_runtime_migration.py.
create function public.runtime_expression_valid(e jsonb, fields jsonb, depth int default 0)
returns boolean language plpgsql immutable set search_path=pg_catalog as $$
declare a jsonb;
begin
  if depth>4 or jsonb_typeof(e)<>'object' then return false; end if;
  if e ? 'field' then return (select count(*)=1 from jsonb_object_keys(e))
    and exists(select 1 from jsonb_array_elements(fields) f where f->>'id'=e->>'field'); end if;
  if e ? 'const' then return (select count(*)=1 from jsonb_object_keys(e))
    and jsonb_typeof(e->'const')='number' and abs((e->>'const')::numeric)<=1000000; end if;
  if (select count(*) from jsonb_object_keys(e))<>2 or coalesce(e->>'op','') not in ('add','subtract','multiply','divide','min','max','power')
     or jsonb_typeof(e->'args') is distinct from 'array' or jsonb_array_length(e->'args') not between 1 and 4 then return false; end if;
  if e->>'op' in ('subtract','divide','power') and jsonb_array_length(e->'args')<>2 then return false; end if;
  for a in select value from jsonb_array_elements(e->'args') loop
    if not public.runtime_expression_valid(a,fields,depth+1) then return false; end if;
  end loop;
  return true;
exception when others then return false;
end $$;

create function public.runtime_assets_present(doc jsonb)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
  select not (doc->'runtime'->>'enabled')::boolean or not exists (
    select 1 from jsonb_each(doc->'runtime'->'assets') a where not exists (
      select 1 from storage.objects s where s.bucket_id='ui-runtime-assets' and s.name=a.value->>'path'
        and (s.metadata->>'size')::bigint=(a.value->>'bytes')::bigint
    )
  );
$$;

create function public.runtime_find_form(doc jsonb, page_id text, form_id text)
returns jsonb language sql immutable set search_path=pg_catalog as $$
  with recursive n(node,depth) as (
    select v,0 from jsonb_array_elements(doc->'runtime'->'pages') p,
      lateral jsonb_array_elements(p->'nodes') v where p->>'id'=page_id and (p->>'enabled')::boolean
    union all select v,depth+1 from n,lateral jsonb_array_elements(coalesce(node->'children','[]')) v where depth<5
  ) select node from n where node->>'type'='form' and node->>'id'=form_id limit 1;
$$;

create table public.runtime_submissions (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  page_id text not null,
  form_id text not null,
  revision bigint not null,
  form_schema jsonb not null,
  answers jsonb not null check (octet_length(answers::text)<=8192),
  created_at timestamptz not null default now()
);
create index runtime_submissions_user_time on public.runtime_submissions(user_id,created_at desc);
alter table public.runtime_submissions enable row level security;
revoke all on public.runtime_submissions from anon,authenticated;
grant select on public.runtime_submissions to authenticated;
grant all on public.runtime_submissions to service_role;
create policy "Own runtime answers or MFA superadmin" on public.runtime_submissions for select to authenticated
  using (user_id=auth.uid() or public.is_superadmin());

create function public.runtime_answers_valid(form jsonb,answers jsonb)
returns boolean language plpgsql immutable set search_path=pg_catalog as $$
declare f jsonb; a jsonb; txt text; n numeric;
begin
  if jsonb_typeof(answers) is distinct from 'object' or octet_length(answers::text)>8192 then return false; end if;
  if exists(select 1 from jsonb_object_keys(answers) k where not exists(select 1 from jsonb_array_elements(form->'fields') x where x->>'id'=k)) then return false; end if;
  for f in select value from jsonb_array_elements(form->'fields') loop
    a:=answers->(f->>'id');txt:=a#>>'{}';
    if a is null or a='null'::jsonb or jsonb_typeof(a)='string' and btrim(txt)='' then
      if (f->>'required')::boolean then return false; end if;continue;
    end if;
    if f->>'type'='check' then
      if jsonb_typeof(a)<>'boolean' or (f->>'required')::boolean and a<>'true'::jsonb then return false; end if;
    elsif f->>'type'='number' then
      if jsonb_typeof(a)<>'number' then return false; end if;n:=txt::numeric;
      if n<coalesce((f->>'min')::numeric,-1000000) or n>coalesce((f->>'max')::numeric,1000000) then return false; end if;
    else
      if jsonb_typeof(a)<>'string' or char_length(txt)>coalesce((f->>'max_length')::int,200) then return false; end if;
      if f->>'type'='email' and txt!~'^[^\s@]+@[^\s@]+\.[^\s@]+$' then return false; end if;
      if f->>'type'='phone' and txt!~'^\+?[0-9]{10,15}$' then return false; end if;
      if f->>'type'='date' and (txt!~'^\d{4}-\d{2}-\d{2}$' or to_char(txt::date,'YYYY-MM-DD')<>txt) then return false; end if;
      if f->>'type'='choice' and not exists(select 1 from jsonb_array_elements(f->'options') o where o->>'value'=txt) then return false; end if;
    end if;
  end loop;
  return true;
exception when others then return false;
end $$;
revoke all on function public.runtime_answers_valid(jsonb,jsonb) from public;
grant execute on function public.runtime_answers_valid(jsonb,jsonb) to service_role;

create function public.submit_runtime_form(p_actor uuid,p_page text,p_form text,p_answers jsonb,p_request uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare doc jsonb; rev bigint; form jsonb; field jsonb; answer jsonb; answer_text text; page jsonb; num numeric;
begin
  if auth.uid() is null or auth.uid()<>p_actor then raise exception 'forbidden' using errcode='42501'; end if;
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active and onboarding_state='COMPLETE') then
    raise exception 'forbidden' using errcode='42501'; end if;
  if p_request is null or jsonb_typeof(p_answers) is distinct from 'object' or octet_length(p_answers::text)>8192 then
    raise exception 'invalid_answers' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text),1731);
  if exists(select 1 from public.runtime_submissions where id=p_request and user_id=auth.uid() and page_id=p_page and form_id=p_form) then return p_request; end if;
  if (select count(*) from public.runtime_submissions where user_id=auth.uid() and created_at>now()-interval '1 hour')>=5 then
    raise exception 'rate_limited' using errcode='P0001'; end if;
  select document,revision into doc,rev from public.ui_runtime_config_v3 where id=1;
  if not coalesce((doc->'runtime'->>'enabled')::boolean,false) then raise exception 'feature_unavailable'; end if;
  select p into page from jsonb_array_elements(doc->'runtime'->'pages') p where p->>'id'=p_page and (p->>'enabled')::boolean;
  if page is null or page->>'audience'='staff' and not public.is_staff() then raise exception 'forbidden' using errcode='42501'; end if;
  form:=public.runtime_find_form(doc,p_page,p_form);
  if form is null then raise exception 'form_unavailable' using errcode='22023'; end if;
  if not public.runtime_answers_valid(form,p_answers) then raise exception 'invalid_answers' using errcode='22023'; end if;
  insert into public.runtime_submissions(id,user_id,page_id,form_id,revision,form_schema,answers)
    values(p_request,auth.uid(),p_page,p_form,rev,form,p_answers);
  return p_request;
end $$;
revoke all on function public.submit_runtime_form(uuid,text,text,jsonb,uuid) from public,anon;
grant execute on function public.submit_runtime_form(uuid,text,text,jsonb,uuid) to authenticated;
revoke all on function public.runtime_find_form(jsonb,text,text),public.runtime_expression_valid(jsonb,jsonb,int),public.runtime_assets_present(jsonb) from public;
grant execute on function public.runtime_find_form(jsonb,text,text),public.runtime_expression_valid(jsonb,jsonb,int),public.runtime_assets_present(jsonb) to service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('ui-runtime-assets','ui-runtime-assets',true,2097152,array['image/png','image/jpeg','image/webp','font/ttf','font/otf','application/x-font-ttf','application/x-font-opentype'])
on conflict(id) do nothing;
create policy "Read managed UI assets" on storage.objects for select to anon,authenticated using(bucket_id='ui-runtime-assets');
create policy "MFA superadmin upload immutable UI assets" on storage.objects for insert to authenticated
with check(bucket_id='ui-runtime-assets' and public.is_superadmin() and name~'^[a-f0-9]{64}\.(png|jpg|webp|ttf|otf)$');
