"""Generate runtime-3 migration from the publication schema and bounded helpers."""
import json
from pathlib import Path
from build_runtime_schema import build

ROOT = Path(__file__).resolve().parents[1]


def generate():
    schema = json.dumps(build(), separators=(',', ':')).replace("'", "''")
    sql = '''-- Runtime 3: independent compatibility channel, managed assets and data-driven features.
begin;
create extension if not exists pg_jsonschema with schema extensions;
create function public.ui_runtime_document_v3_valid(doc jsonb)
returns boolean language plpgsql immutable set search_path=pg_catalog as $$
declare s record; a record; n record; field jsonb; opt jsonb; screens jsonb; layout jsonb; k text; layout_number numeric; total bigint;
begin
  if doc is null or octet_length(doc::text)>65536 then return false; end if;
  if not extensions.jsonb_matches_schema('__SCHEMA__'::json,doc) then return false; end if;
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
    if s.key='login' then s.value:=jsonb_set(s.value,'{hidden}',coalesce((select jsonb_agg(v) from jsonb_array_elements(s.value->'hidden') v where v<>'\"footer\"'::jsonb),'[]')); end if;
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
    if a.value->>'kind'='image' and ((a.value->>'bytes')::int>1048576 or a.value->>'path'!~'\\.(png|jpg|webp)$') then return false; end if;
    if a.value->>'kind'='font' and a.value->>'path'!~'\\.(ttf|otf)$' then return false; end if;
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
    if n.node->'action'->>'type'='external' and lower(n.node->'action'->>'target')~'\\.(local|localhost)(:443)?(/|$)' then return false; end if;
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
'''.replace('__SCHEMA__', schema)
    # The pure expression checker must exist before the first validation/seed.
    helpers = (ROOT/'supabase/runtime_v3_functions.sql').read_text(encoding='utf-8')
    split = helpers.index('create function public.runtime_assets_present')
    sql = sql.replace('create function public.ui_runtime_document_v3_valid', helpers[:split]+'\ncreate function public.ui_runtime_document_v3_valid',1)
    old = (ROOT/'supabase/migrations/20261209000100_ui_runtime.sql').read_text(encoding='utf-8')
    section = old[old.index('create table public.ui_runtime_config'):old.index('insert into public.ui_runtime_config')]
    section = section.replace('ui_runtime_config','ui_runtime_config_v3').replace('ui_runtime_history','ui_runtime_history_v3').replace('ui_runtime_document_valid','ui_runtime_document_v3_valid').replace('default 15','default 17').replace('>= 15','>= 17')
    sql += section
    doc = json.loads((ROOT/'design/ui-runtime/runtime3.json').read_text(encoding='utf-8'))
    runtime = json.dumps(doc['runtime'],separators=(',',':')).replace("'","''")
    sql += "insert into public.ui_runtime_config_v3(id,revision,min_build,document) select 1,1,17,document || jsonb_build_object('schema',3,'runtime','"+runtime+"'::jsonb,'screens',jsonb_set(document->'screens','{login,layout}','{\"vertical_alignment\":\"center\"}'::jsonb)) from public.ui_runtime_config_v2 where id=1;\n"
    sql += "insert into public.ui_runtime_history_v3(revision,document,note) select revision,document,'Runtime 3: centered login and native feature defaults' from public.ui_runtime_config_v3;\n"
    # Helpers reference the new active table and are installed before the RPC.
    sql += helpers[split:]
    publish = old[old.index('create or replace function public.publish_ui_runtime('):old.index('revoke all on function public.ui_runtime_document_valid')]
    publish = publish.replace('create or replace function','create function',1).replace('publish_ui_runtime','publish_ui_runtime_v3').replace('ui_runtime_config','ui_runtime_config_v3').replace('ui_runtime_history','ui_runtime_history_v3').replace('ui_runtime_document_valid','ui_runtime_document_v3_valid')
    publish = publish.replace('  select revision into current_revision', "  if not public.runtime_assets_present(p_document) then raise exception 'missing_runtime_asset' using errcode='22023'; end if;\n  select revision into current_revision")
    sql += publish
    sql += 'revoke all on function public.ui_runtime_document_v3_valid(jsonb) from public;\ngrant execute on function public.ui_runtime_document_v3_valid(jsonb) to service_role;\ncommit;\n'
    target = ROOT/'supabase/migrations/20261209000300_runtime_platform.sql'
    target.write_text(sql,encoding='utf-8')
    print(target.name)


if __name__ == '__main__':
    generate()
