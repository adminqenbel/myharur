-- Runtime 3: independent compatibility channel, managed assets and data-driven features.
begin;
create extension if not exists pg_jsonschema with schema extensions;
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


create function public.ui_runtime_document_v3_valid(doc jsonb)
returns boolean language plpgsql immutable set search_path=pg_catalog as $$
declare s record; a record; n record; field jsonb; opt jsonb; screens jsonb; layout jsonb; k text; layout_number numeric; total bigint;
begin
  if doc is null or octet_length(doc::text)>65536 then return false; end if;
  if not extensions.jsonb_matches_schema('{"type":"object","properties":{"schema":{"const":3},"density":{"enum":["comfortable","compact"]},"blocks":{"type":"array","minItems":1,"maxItems":12},"screens":{"type":"object"},"runtime":{"type":"object","properties":{"enabled":{"type":"boolean"},"branding":{"type":"object","properties":{"logo":{"type":["string","null"]},"font":{"type":["string","null"]},"splash":{"enum":["none","fade","write"]},"splash_ms":{"type":"integer","minimum":0,"maximum":2000}},"required":["logo","font","splash","splash_ms"],"additionalProperties":false},"theme":{"type":"object","properties":{"palette":{"enum":["blue","indigo","teal"]},"background":{"enum":["grouped","white","blue_tint"]},"text_scale":{"type":"number","minimum":0.9,"maximum":1.15},"motion":{"enum":["full","reduced"]}},"required":["palette","background","text_scale","motion"],"additionalProperties":false},"navigation":{"type":"object","properties":{"order":{"type":"array","items":{"enum":["home","news","weather","reports","features","account"]},"minItems":3,"maxItems":6,"uniqueItems":true},"labels":{"type":"object","propertyNames":{"enum":["home","news","weather","reports","features","account"]},"additionalProperties":{"type":"object","properties":{"en":{"type":"string","maxLength":24,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":24,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false}}},"required":["order","labels"],"additionalProperties":false},"assets":{"type":"object","maxProperties":12,"propertyNames":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"},"additionalProperties":{"type":"object","properties":{"kind":{"enum":["image","font"]},"path":{"type":"string","pattern":"^[a-f0-9]{64}\\.(png|jpg|webp|ttf|otf)$"},"sha256":{"type":"string","pattern":"^[a-f0-9]{64}$"},"bytes":{"type":"integer","minimum":1,"maximum":2097152}},"required":["kind","path","sha256","bytes"],"additionalProperties":false}},"pages":{"type":"array","items":{"type":"object","properties":{"id":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"},"title":{"type":"object","properties":{"en":{"type":"string","maxLength":80,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":80,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false},"icon":{"enum":["home","news","weather","reports","account","features","help","place","event","work","info","school","heart","phone"]},"audience":{"enum":["public","member","staff"]},"enabled":{"type":"boolean"},"nodes":{"type":"array","items":{"$ref":"#/$defs/node"},"minItems":0,"maxItems":24}},"required":["id","title","icon","audience","enabled","nodes"],"additionalProperties":false},"minItems":0,"maxItems":6},"placements":{"type":"object","propertyNames":{"enum":["home_top","home_bottom","login_before","login_after","onboarding_before","onboarding_after","account_top","account_bottom"]},"additionalProperties":{"type":"array","items":{"$ref":"#/$defs/node"},"minItems":0,"maxItems":24}}},"required":["enabled","branding","theme","navigation","assets","pages","placements"],"additionalProperties":false}},"required":["schema","density","blocks","screens","runtime"],"additionalProperties":false,"$schema":"https://json-schema.org/draft/2020-12/schema","$defs":{"node":{"type":"object","properties":{"id":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"},"type":{"enum":["text","image","icon","button","card","column","row","grid","divider","spacer","notice","accordion","collection","form","calculator","metric"]},"text":{"type":"object","properties":{"en":{"type":"string","maxLength":1200,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":1200,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false},"subtitle":{"type":"object","properties":{"en":{"type":"string","maxLength":1200,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":1200,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false},"image":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"},"action":{"type":"object","properties":{"type":{"enum":["native","page","external","refresh"]},"target":{"type":"string","maxLength":500}},"required":["type"],"additionalProperties":false,"allOf":[{"if":{"properties":{"type":{"const":"native"}}},"then":{"required":["target"],"properties":{"target":{"enum":["home","news","weather","reports","events","jobs","account","support","notifications","report","signin","features"]}}}},{"if":{"properties":{"type":{"const":"page"}}},"then":{"required":["target"],"properties":{"target":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"}}}},{"if":{"properties":{"type":{"const":"external"}}},"then":{"required":["target"],"properties":{"target":{"type":"string","maxLength":500,"pattern":"^https://[A-Za-z][A-Za-z0-9.-]*\\.[A-Za-z]{2,}(:443)?(/[^\\s]*)?(\\?[^\\s]*)?(#[^\\s]*)?$"}}}}]},"children":{"type":"array","items":{"$ref":"#/$defs/node"},"minItems":0,"maxItems":24},"items":{"type":"array","items":{"type":"object","properties":{"title":{"type":"object","properties":{"en":{"type":"string","maxLength":120,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":120,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false},"body":{"type":"object","properties":{"en":{"type":"string","maxLength":1200,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":1200,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false}},"required":["title","body"],"additionalProperties":false},"minItems":0,"maxItems":12},"fields":{"type":"array","items":{"type":"object","properties":{"id":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"},"type":{"enum":["text","paragraph","email","phone","number","choice","check","date"]},"label":{"type":"object","properties":{"en":{"type":"string","maxLength":80,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":80,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false},"required":{"type":"boolean"},"max_length":{"type":"integer","minimum":1,"maximum":500},"options":{"type":"array","items":{"type":"object","properties":{"value":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"},"label":{"type":"object","properties":{"en":{"type":"string","maxLength":80,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"},"ta":{"type":"string","maxLength":80,"pattern":"^[^\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]*$"}},"required":[],"additionalProperties":false}},"required":["value","label"],"additionalProperties":false},"minItems":1,"maxItems":12},"min":{"type":"number","minimum":-1000000,"maximum":1000000},"max":{"type":"number","minimum":-1000000,"maximum":1000000}},"required":["id","type","label","required"],"additionalProperties":false,"allOf":[{"not":{"properties":{"id":{"enum":["password","otp","token","secret"]}}}},{"if":{"properties":{"type":{"const":"choice"}}},"then":{"required":["options"]}}]},"minItems":1,"maxItems":8},"source":{"enum":["news","reports","events","jobs"]},"style":{"enum":["body","title","caption","primary","success","warning"]},"columns":{"type":"integer","minimum":1,"maximum":3},"space":{"type":"number","minimum":0,"maximum":48},"value":{"type":"string","maxLength":40},"expression":{"$ref":"#/$defs/expression"}},"required":["id","type"],"additionalProperties":false,"allOf":[{"if":{"properties":{"type":{"const":"image"}}},"then":{"required":["image"]}},{"if":{"properties":{"type":{"const":"icon"}}},"then":{"required":["value"]}},{"if":{"properties":{"type":{"const":"button"}}},"then":{"required":["action"]}},{"if":{"properties":{"type":{"const":"accordion"}}},"then":{"required":["items"]}},{"if":{"properties":{"type":{"const":"collection"}}},"then":{"required":["source"]}},{"if":{"properties":{"type":{"const":"form"}}},"then":{"required":["fields"]}},{"if":{"properties":{"type":{"const":"calculator"}}},"then":{"required":["fields","expression"]}},{"if":{"properties":{"type":{"const":"metric"}}},"then":{"required":["value"]}},{"if":{"required":["children"]},"then":{"properties":{"type":{"enum":["column","row","grid","card"]}}}},{"if":{"properties":{"type":{"const":"row"}}},"then":{"properties":{"children":{"maxItems":3}}}}]},"expression":{"oneOf":[{"type":"object","properties":{"field":{"type":"string","pattern":"^[a-z][a-z0-9_]{0,39}$"}},"required":["field"],"additionalProperties":false},{"type":"object","properties":{"const":{"type":"number","minimum":-1000000,"maximum":1000000}},"required":["const"],"additionalProperties":false},{"type":"object","properties":{"op":{"enum":["add","subtract","multiply","divide","min","max","power"]},"args":{"type":"array","items":{"$ref":"#/$defs/expression"},"minItems":1,"maxItems":4}},"required":["op","args"],"additionalProperties":false}]}}}'::json,doc) then return false; end if;
  if not public.ui_runtime_document_valid(jsonb_build_object('schema',1,'density',doc->'density','blocks',doc->'blocks')) then return false; end if;
  screens:=doc->'screens';
  if jsonb_typeof(screens)<>'object' or (select count(*) from jsonb_object_keys(screens))<>3 then return false; end if;
  for s in select * from jsonb_each(screens) loop
    if s.key not in ('login','onboarding','account') then return false; end if;
    layout:=coalesce(s.value->'layout','{}');
    if jsonb_typeof(layout)<>'object' or exists(select 1 from jsonb_object_keys(layout) x where x not in ('vertical_alignment','gap','padding','max_width','logo_width','radius')) then return false; end if;
    if layout?'vertical_alignment' and layout->>'vertical_alignment' not in ('start','center','end','space_between') then return false; end if;
    foreach k in array array['gap','padding','max_width','logo_width','radius'] loop
      if layout?k then
        if jsonb_typeof(layout->k)<>'number' then return false; end if; layout_number:=(layout->>k)::numeric;
        if (k='gap' and layout_number not between 0 and 32) or (k='padding' and layout_number not between 12 and 32)
          or (k='max_width' and layout_number not between 320 and 720) or (k='logo_width' and layout_number not between 120 and 300)
          or (k='radius' and layout_number not between 8 and 32) then return false; end if;
      end if;
    end loop;
    if s.key='login' then s.value:=jsonb_set(s.value,'{hidden}',coalesce((select jsonb_agg(v) from jsonb_array_elements(s.value->'hidden') v where v<>'"footer"'::jsonb),'[]')); end if;
    if s.value->>'accent'='brand' then s.value:=jsonb_set(s.value,'{accent}','"blue"'); end if;
    if not public.ui_runtime_screen_valid(s.key,s.value-'layout') then return false; end if;
  end loop;
  if not doc->'runtime'->'navigation'->'order' @> '["home","reports","account"]' then return false; end if;
  if exists(select 1 from jsonb_object_keys(doc->'runtime'->'navigation'->'labels') label(key)
    where not doc->'runtime'->'navigation'->'order' ? label.key) then return false; end if;
  if (select count(*)<>count(distinct p->>'id') from jsonb_array_elements(doc->'runtime'->'pages') p) then return false; end if;
  total:=0;
  for a in select * from jsonb_each(doc->'runtime'->'assets') loop
    if split_part(a.value->>'path','.',1)<>a.value->>'sha256' then return false; end if;
    if a.value->>'kind'='image' and ((a.value->>'bytes')::int>1048576 or a.value->>'path'!~'\.(png|jpg|webp)$') then return false; end if;
    if a.value->>'kind'='font' and a.value->>'path'!~'\.(ttf|otf)$' then return false; end if;
    total:=total+(a.value->>'bytes')::int;
  end loop;
  if total>8388608 then return false; end if;
  foreach k in array array['logo','font'] loop
    if doc->'runtime'->'branding'->k<>'null'::jsonb then
      if coalesce(doc->'runtime'->'assets'->(doc->'runtime'->'branding'->>k)->>'kind','')<>
        (case when k='logo' then 'image' else 'font' end) then return false; end if;
    end if;
  end loop;
  total:=0;
  for n in with recursive nodes(scope,node,depth) as (
      select 'page:'||(p->>'id'),v,0 from jsonb_array_elements(doc->'runtime'->'pages') p,lateral jsonb_array_elements(p->'nodes') v
      union all select scope,v,depth+1 from nodes,lateral jsonb_array_elements(coalesce(node->'children','[]')) v where depth<=5
    ), slots(scope,node,depth) as (
      select 'slot:'||p.key,v,0 from jsonb_each(doc->'runtime'->'placements') p,lateral jsonb_array_elements(p.value) v
      union all select scope,v,depth+1 from slots,lateral jsonb_array_elements(coalesce(node->'children','[]')) v where depth<=5
    ), all_nodes as (select * from nodes union all select * from slots)
    select *,count(*) over(partition by scope,node->>'id') as duplicates from all_nodes
  loop
    total:=total+1;
    if total>180 or n.depth>5 or n.duplicates<>1 then return false; end if;
    if n.node?'image' and coalesce(doc->'runtime'->'assets'->(n.node->>'image')->>'kind','')<>'image' then return false; end if;
    if n.node->'action'->>'type'='page' and not exists(select 1 from jsonb_array_elements(doc->'runtime'->'pages') p where p->>'id'=n.node->'action'->>'target') then return false; end if;
    if n.node->'action'->>'type'='external' and lower(n.node->'action'->>'target')~'\.(local|localhost)(:443)?(/|$)' then return false; end if;
    if n.node->>'type'='icon' and n.node->>'value' not in ('home','news','weather','reports','account','features','help','place','event','work','info','school','heart','phone') then return false; end if;
    if n.node->>'type' in ('form','calculator') then
      if n.scope like 'slot:%' and n.node->>'type'='form' then return false; end if;
      if (select count(*)<>count(distinct f->>'id') from jsonb_array_elements(n.node->'fields') f) then return false; end if;
      for field in select value from jsonb_array_elements(n.node->'fields') loop
        if coalesce((field->>'min')::numeric,-1000000)>coalesce((field->>'max')::numeric,1000000) then return false; end if;
        if field->>'type'='choice' and (select count(*)<>count(distinct o->>'value') from jsonb_array_elements(field->'options') o) then return false; end if;
      end loop;
      if n.node->>'type'='calculator' and (exists(select 1 from jsonb_array_elements(n.node->'fields') f where f->>'type'<>'number')
        or not public.runtime_expression_valid(n.node->'expression',n.node->'fields',0)) then return false; end if;
    end if;
  end loop;
  return true;
exception when others then return false;
end $$;
create table public.ui_runtime_config_v3 (
  id smallint primary key check (id = 1),
  revision bigint not null check (revision > 0),
  min_build int not null default 17 check (min_build >= 17),
  document jsonb not null check (public.ui_runtime_document_v3_valid(document)),
  updated_at timestamptz not null default now()
);
create table public.ui_runtime_history_v3 (
  revision bigint primary key,
  document jsonb not null check (public.ui_runtime_document_v3_valid(document)),
  note text not null check (char_length(note) <= 160),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null
);
alter table public.ui_runtime_config_v3 enable row level security;
alter table public.ui_runtime_history_v3 enable row level security;
revoke all on public.ui_runtime_config_v3, public.ui_runtime_history_v3 from anon, authenticated;
grant select on public.ui_runtime_config_v3 to anon, authenticated;
grant select on public.ui_runtime_history_v3 to authenticated;
grant all on public.ui_runtime_config_v3, public.ui_runtime_history_v3 to service_role;
create policy "Public read published UI" on public.ui_runtime_config_v3 for select to anon, authenticated using (true);
create policy "Super admin UI history" on public.ui_runtime_history_v3 for select to authenticated
  using (public.is_superadmin() and coalesce(auth.jwt()->>'aal','aal1') = 'aal2');

insert into public.ui_runtime_config_v3(id,revision,min_build,document) select 1,1,17,document || jsonb_build_object('schema',3,'runtime','{"enabled":true,"branding":{"logo":null,"font":null,"splash":"write","splash_ms":900},"theme":{"palette":"blue","background":"grouped","text_scale":1.0,"motion":"full"},"navigation":{"order":["home","news","weather","reports","account"],"labels":{}},"assets":{},"pages":[],"placements":{}}'::jsonb,'screens',jsonb_set(document->'screens','{login,layout}','{"vertical_alignment":"center"}'::jsonb)) from public.ui_runtime_config_v2 where id=1;
insert into public.ui_runtime_history_v3(revision,document,note) select revision,document,'Runtime 3: centered login and native feature defaults' from public.ui_runtime_config_v3;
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
create function public.publish_ui_runtime_v3(
  p_expected_revision bigint, p_document jsonb, p_note text default ''
) returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare current_revision bigint; next_revision bigint;
begin
  if coalesce(auth.jwt()->>'aal','aal1') <> 'aal2' then
    raise exception 'aal2_required' using errcode = '42501'; end if;
  if not public.is_superadmin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if not public.ui_runtime_document_v3_valid(p_document) or p_note is null or char_length(p_note) > 160 then
    raise exception 'invalid_ui_document' using errcode = '22023'; end if;
  if not public.runtime_assets_present(p_document) then raise exception 'missing_runtime_asset' using errcode='22023'; end if;
  select revision into current_revision from public.ui_runtime_config_v3 where id = 1 for update;
  if current_revision is distinct from p_expected_revision then
    raise exception 'revision_conflict' using errcode = '40001'; end if;
  next_revision := current_revision + 1;
  insert into public.ui_runtime_history_v3(revision, document, note, created_by)
    values (next_revision, p_document, p_note, auth.uid());
  update public.ui_runtime_config_v3 set revision = next_revision, document = p_document, updated_at = now() where id = 1;
  insert into public.crud_audit_logs(user_id, action, table_name, record_id, details)
    values (auth.uid(), 'ui.publish', 'ui_runtime_config_v3', '1', jsonb_build_object('revision', next_revision, 'note', p_note));
  return next_revision;
end $$;
revoke all on function public.publish_ui_runtime_v3(bigint, jsonb, text) from public, anon;
grant execute on function public.publish_ui_runtime_v3(bigint, jsonb, text) to authenticated;
revoke all on function public.ui_runtime_document_v3_valid(jsonb) from public;
grant execute on function public.ui_runtime_document_v3_valid(jsonb) to service_role;
commit;
