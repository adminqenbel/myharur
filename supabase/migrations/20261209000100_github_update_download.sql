begin;
-- Configure the stable download link independently of announcing a new build.
-- Keep version thresholds unchanged until a compatible published APK is verified.
update public.app_config
set update_url = 'https://github.com/adminqenbel/myharur/releases/latest/download/myharur.apk',
    updated_at = now()
where id = 1;
commit;
