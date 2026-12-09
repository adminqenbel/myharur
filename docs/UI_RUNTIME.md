# MyHarur UI runtime (schema 1)

Build 15 introduces a native renderer driven by a small JSON document in the
original Singapore MyHarur project. This is a one-time APK update to enable the
runtime. Later changes using supported components do not require another APK.

Currently supported: reorder/hide home sections, English/Tamil section titles,
compact/comfortable spacing, announcements with three fixed appearances and
optional native navigation, and shortcut groups. Native weather, reports, news,
events, jobs and sponsored cards keep their existing data services. Events/jobs
still require their feature flags. Remote layouts cannot grant access to a module.

New components, native capabilities, fonts, login flows and layouts outside the
home screen still need code and an APK release. There is no downloaded Dart,
JavaScript, HTML, arbitrary URL, SQL, authentication setting or permission rule.
The minimum app version remains controlled separately by `app_config`.

## Publish and restore

Super admins with a verified MFA session can open **Account → Administration →
UI runtime**, reorder sections, edit text, add notices/shortcuts, and preview.
Publishing atomically writes a revision and history record. Another publisher's
changes cause a revision conflict rather than being overwritten. Select a history
entry to load it as a draft, preview, then publish it as a new revision to roll back.
Drafts are local to the editor screen and are discarded when leaving it.

At setup time no MyHarur account had the super-admin role. This feature does not
promote accounts. The owner can publish using an already authenticated Supabase
CLI instead:

```powershell
# Validate a file and report the current revision; no UI changes:
python tools/publish_ui_runtime.py --file design/ui-runtime/home.json --cli <supabase-executable>
# Publish only if that exact revision is still active:
python tools/publish_ui_runtime.py --file design/ui-runtime/home.json --expected-revision 1 --publish --cli <supabase-executable>
# Restore history as a NEW revision (use the current expected revision):
python tools/publish_ui_runtime.py --restore-revision 1 --expected-revision 2 --publish --cli <supabase-executable>
```

The CLI is pinned to `sknasxzvajxjincdhhub`. It uses owner credentials already
managed by Supabase CLI. No credential is embedded in the UI document or app.
Do not edit only the active row manually: use the editor or tool so history and
revision checks are retained. History keeps the full published document; only
the active document is public. Do not put personal data or secrets in any layout.

## Delivery and recovery

Startup loads the last valid cached revision, then refreshes asynchronously.
Foreground refreshes happen at most every five minutes; pulling Home to refresh
requests an immediate check. A valid published revision rebuilds the mounted
Home page without resetting the session or requiring a restart. Background
polling stops while the app is not foregrounded.

Validation runs on the server and device: schema 1 only, 32 KiB maximum, 1–12
blocks, unique IDs/native sections, bounded English/Tamil strings and allowlisted
actions. At least one weather/reports/news section must remain visible. Revision
numbers increase, including on rollback. Unsupported build/schema, timeouts,
invalid responses and network failures keep the last valid configuration; a new
installation without a usable cache uses the bundled home layout. New schema
versions should use a new compatible channel/table rather than replacing schema 1.

App roles and two-factor authentication protect the publishing RPC; RLS and grants
prevent public clients from writing either table. Publication history and the
normal admin audit log record in-app publishing. Owner CLI publications are
recorded in the same history with no app user impersonation.

Validation: `flutter analyze`, `flutter test`, and owner-only
`test/ui_runtime_database_test.sql` (transaction rolls back all fixture writes).
