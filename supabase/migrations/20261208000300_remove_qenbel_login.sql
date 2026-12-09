begin;
-- The central project had no verified users or connected product accounts at
-- rollback. Keep the existing product profiles, Auth identities and sessions.
drop trigger if exists guard_qenbel_identity_link on auth.identities;
drop trigger if exists guard_qenbel_phone_signup on auth.users;
drop function if exists public.guard_qenbel_identity_link();
drop function if exists public.guard_qenbel_phone_signup();
drop function if exists public.sync_qenbel_identity();
drop function if exists public.internal_qenbel_login_target(uuid, text);
drop function if exists public.internal_link_qenbel_verified_phone(uuid, uuid, text);
drop index if exists public.profiles_qenbel_uid_unique;
commit;
