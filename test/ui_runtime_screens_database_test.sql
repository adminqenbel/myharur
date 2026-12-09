-- Owner-only integration test. Every test write (including the fixture role) rolls back.
begin;
do $test$
declare doc jsonb; rev bigint; actor uuid; published bigint; bad jsonb;
begin
  select document, revision into doc, rev from public.ui_runtime_config_v2 where id = 1;
  if not public.ui_runtime_document_v2_valid(doc) then raise exception 'invalid seed'; end if;
  foreach bad in array array[
    jsonb_set(doc, '{schema}', '3'), doc || '{"script":"alert(1)"}'::jsonb,
    jsonb_set(doc, '{blocks}', '[]'),
    jsonb_set(doc, '{blocks,0,action}', '"https://evil.example"'),
    jsonb_set(doc, '{blocks,0,visible}', '"true"'),
    jsonb_set(doc, '{screens,login,hidden}', '["methods"]'),
    jsonb_set(doc, '{screens,onboarding,hidden}', '["form"]'),
    jsonb_set(doc, '{screens,account,hidden}', '["session"]'),
    jsonb_set(doc, '{screens,account,copy}', '{"role":{"en":"superadmin"}}'),
    jsonb_set(doc, '{screens,login,method_order}', '["email","other"]'),
    jsonb_set(doc, '{screens,onboarding,skip_required}', 'true'),
    jsonb_set(doc, '{blocks,0,title}', jsonb_build_object('en', repeat('x',81)))
  ] loop
    if public.ui_runtime_document_v2_valid(bad) then raise exception 'accepted invalid UI'; end if;
  end loop;
  if has_table_privilege('anon','public.ui_runtime_config_v2','UPDATE')
     or has_table_privilege('authenticated','public.ui_runtime_config_v2','UPDATE')
     or has_function_privilege('anon','public.publish_ui_runtime_v2(bigint,jsonb,text)','EXECUTE')
     or not has_table_privilege('anon','public.ui_runtime_config_v2','SELECT') then
    raise exception 'incorrect grants';
  end if;
  perform set_config('request.jwt.claims', '{"aal":"aal1","role":"authenticated"}', true);
  begin
    perform public.publish_ui_runtime_v2(rev, doc, 'test'); raise exception 'allowed aal1';
  exception when insufficient_privilege then
    if sqlerrm <> 'aal2_required' then raise; end if;
  end;
  perform set_config('request.jwt.claims', '{"aal":"aal2","role":"authenticated"}', true);
  begin
    perform public.publish_ui_runtime_v2(rev, doc, 'test'); raise exception 'allowed non-admin';
  exception when insufficient_privilege then
    if sqlerrm <> 'forbidden' then raise; end if;
  end;
  -- A temporary fixture role for an existing auth user, never committed.
  select id into actor from auth.users limit 1;
  if actor is null then raise exception 'requires an existing auth user'; end if;
  insert into public.user_roles(uid,role,scope) values(actor,'superadmin','global')
    on conflict(uid,role,scope) do update set revoked_at = null;
  perform set_config('request.jwt.claims', jsonb_build_object('sub',actor,'aal','aal2','role','authenticated')::text, true);
  published := public.publish_ui_runtime_v2(rev, doc, 'Rollback-only integration test');
  if published <> rev + 1 or not exists(select 1 from public.ui_runtime_history_v2 where revision = published) then
    raise exception 'publish/history failed'; end if;
  begin
    perform public.publish_ui_runtime_v2(rev, doc, 'stale'); raise exception 'allowed stale revision';
  exception when serialization_failure then
    if sqlerrm <> 'revision_conflict' then raise; end if;
  end;
  begin
    perform public.publish_ui_runtime_v2(published, '{"schema":99}', 'invalid'); raise exception 'allowed invalid document';
  exception when invalid_parameter_value then
    if sqlerrm <> 'invalid_ui_document' then raise; end if;
  end;
end $test$;
rollback;
select 'UI validation, grants, MFA, role, publish, history and concurrency checks passed; all test writes rolled back' as result;
