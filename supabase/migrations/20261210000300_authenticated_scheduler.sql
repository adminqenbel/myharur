begin;

-- Hosted Edge Functions require a gateway JWT and check the scheduler secret
-- inside each function. Self-hosted installations without a gateway keep their
-- existing scheduler requests.
do $$
declare
  scheduled_job record;
  header_start constant text := 'jsonb_build_object(';
  authorization_header constant text := $header$
    'Authorization', 'Bearer ' || (
      select decrypted_secret from vault.decrypted_secrets
      where name = 'myharur_functions_gateway_jwt'
    ),$header$;
begin
  if to_regnamespace('cron') is null or to_regnamespace('vault') is null then
    return;
  end if;
  if not exists (
    select 1 from vault.secrets where name = 'myharur_functions_gateway_jwt'
  ) then
    return;
  end if;

  for scheduled_job in
    select jobid, jobname, command from cron.job
    where jobname in (
      'myharur-account-deletion', 'myharur-local-notifications',
      'myharur-news-crawl', 'myharur-push-digest'
    ) and command not like '%myharur_functions_gateway_jwt%'
  loop
    if strpos(scheduled_job.command, header_start) = 0 then
      raise exception 'Missing header builder for scheduler job %', scheduled_job.jobname;
    end if;
    perform cron.alter_job(
      scheduled_job.jobid,
      command := replace(scheduled_job.command, header_start, header_start || authorization_header)
    );
  end loop;
end $$;

commit;
