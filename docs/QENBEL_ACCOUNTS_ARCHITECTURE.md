# QenBel Accounts rollback

On December 8, 2026, the owner cancelled the separate QenBel identity system
and requested removal of accounts.qenbel.site and its Supabase project.

MyHarur uses sknasxzvajxjincdhhub in Singapore for Google and email/phone OTP.
Google keeps its original app callback and provider. Signed hooks deliver
email through SMTP2GO and SMS through Brevo. Onboarding stays inside MyHarur.
The QenBel account section and central native session code were removed.

The central project kahgoanpykdulnpsxlue contained one unverified Auth account,
zero confirmed accounts, zero memberships and zero deletion requests. MyHarur
had zero custom:qenbel identities and zero profiles with a central link.
No MyHarur user data required migration. The custom provider was disabled,
its login function/secrets removed, and product-only delivery hooks redeployed.
Migration 20261208000300 removes the integration's triggers/functions/index,
while keeping the original product users, profiles and sessions.

Central source was archived locally in the ignored file
.supabase/qenbel-accounts-source-archived.zip. Historical applied product
migrations remain in source followed by the explicit rollback migration.

With explicit owner confirmation on December 8, 2026, the QenBel Accounts
Supabase project kahgoanpykdulnpsxlue was permanently deleted. Cloudflare's
accounts.qenbel.site custom-domain association and its CNAME record were removed,
then the qenbel-accounts Pages project and all deployments were deleted.
The DNS table filtered to accounts shows no matching records; the remaining
zone record count is 23. The Pages application list no longer includes it.
No change was made to MyHarur, its database, the Google Cloud client or the
paused client-portal project during this confirmed infrastructure removal.
