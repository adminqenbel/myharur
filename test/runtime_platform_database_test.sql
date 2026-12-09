-- Read-only checks: no profile/role changes, publication, inserts or test records.
begin read only;
do $test$
declare doc jsonb; candidate jsonb; form jsonb; answers jsonb; invalid jsonb;
begin
  select document into doc from public.ui_runtime_config_v3 where id=1;
  if not public.ui_runtime_document_v3_valid(doc) then raise exception 'invalid active runtime'; end if;
  foreach invalid in array array[
    jsonb_set(doc,'{schema}','4'),
    jsonb_set(doc,'{screens,login,hidden}','["methods"]'),
    jsonb_set(doc,'{screens,account,hidden}','["session"]'),
    jsonb_set(doc,'{screens,login,layout}','{"vertical_alignment":"execute"}'),
    jsonb_set(doc,'{runtime,navigation,order}','["home","features","account"]'),
    jsonb_set(doc,'{runtime,javascript}','"alert(1)"'),
    jsonb_set(doc,'{runtime,pages}','[{"id":"bad","title":{"en":"Bad"},"icon":"features","audience":"public","enabled":true,"nodes":[{"id":"bad","type":"webview"}]}]')
  ] loop
    if public.ui_runtime_document_v3_valid(invalid) then raise exception 'accepted invalid runtime'; end if;
  end loop;
  candidate:=jsonb_set(doc,'{screens,login,hidden}','["notice","footer"]');
  if not public.ui_runtime_document_v3_valid(candidate) then raise exception 'optional branding footer not configurable'; end if;
  form:='{"id":"entry","type":"form","text":{"en":"Registration"},"fields":[
    {"id":"name","type":"text","label":{"en":"Name"},"required":true,"max_length":40},
    {"id":"agree","type":"check","label":{"en":"Agree"},"required":true},
    {"id":"email","type":"email","label":{"en":"Email"},"required":false},
    {"id":"phone","type":"phone","label":{"en":"Phone"},"required":false},
    {"id":"quantity","type":"number","label":{"en":"Quantity"},"required":false,"min":0,"max":5},
    {"id":"date","type":"date","label":{"en":"Date"},"required":false},
    {"id":"category","type":"choice","label":{"en":"Category"},"required":false,"options":[{"value":"help","label":{"en":"Help"}}]}
  ]}';
  candidate:=jsonb_set(doc,'{runtime,pages}',jsonb_build_array(jsonb_build_object(
    'id','integration_feature','title',jsonb_build_object('en','Example'),'icon','features',
    'audience','member','enabled',true,'nodes',jsonb_build_array(form))));
  if not public.ui_runtime_document_v3_valid(candidate) then raise exception 'valid form schema rejected'; end if;
  answers:='{"name":"Alice","agree":true,"email":"alice@example.com","phone":"+919876543210","quantity":3,"date":"2026-12-09","category":"help"}';
  if not public.runtime_answers_valid(form,answers) then raise exception 'valid answers rejected'; end if;
  foreach invalid in array array[
    answers-'name',answers-'agree',answers||'{"agree":false}',answers||'{"quantity":"3"}',
    answers||'{"quantity":6}',answers||'{"date":"2026-99-99"}',answers||'{"email":"not-email"}',
    answers||'{"phone":"abc"}',answers||'{"category":"unknown"}',answers||'{"unexpected":"x"}',
    answers||jsonb_build_object('name',repeat('x',41))
  ] loop
    if public.runtime_answers_valid(form,invalid) then raise exception 'invalid answer accepted'; end if;
  end loop;
  if has_table_privilege('anon','public.runtime_submissions','SELECT')
     or has_table_privilege('authenticated','public.runtime_submissions','INSERT')
     or has_function_privilege('anon','public.submit_runtime_form(uuid,text,text,jsonb,uuid)','EXECUTE')
     or has_table_privilege('authenticated','public.ui_runtime_config_v3','UPDATE') then raise exception 'unsafe grants'; end if;
  if not public.runtime_expression_valid('{"op":"multiply","args":[{"field":"quantity"},{"const":10}]}',form->'fields',0)
     or public.runtime_expression_valid('{"field":"unknown"}',form->'fields',0) then raise exception 'calculator validation failed'; end if;
end $test$;
rollback;
select 'Read-only runtime, form, calculator, branding and permission checks passed; no data mutations' as result;
