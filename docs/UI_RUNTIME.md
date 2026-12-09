# MyHarur UI runtime

Build 16 extends the native runtime to **home, login (including email/phone
entry), onboarding and account**. Install this release once to enable the new
components. Later changes within these presentation contracts arrive remotely.
Native capabilities and components outside the contracts still need an APK.

## What can change remotely

| Page | Supported presentation |
| --- | --- |
| Home | Section order/visibility, bilingual titles, spacing, notices and shortcuts |
| Login | Brand/intro visibility, section order, Google/email/other choice order, bilingual introduction and email/phone headings, notices, spacing, alignment, outlined panels and accent |
| Onboarding | Heading/form/notice placement, bilingual headings/descriptions for all four steps, notices, spacing, alignment, panels, progress/button accent |
| Account | Native section order, section headings, optional footer, notices, spacing, panels and accent |

The server and app validate a maximum 32 KiB document. All native screen blocks
occur exactly once. Only explicitly optional presentation blocks can be hidden.
At least one main home section remains visible. English/Tamil titles are limited
to 80 Unicode code points, descriptions to 240 and notice bodies to 600. Blank
translations fall back to English, then to the app's native translation. Strings
are displayed literally, without HTML/script interpretation.

Login methods, username/password fields, language/close controls, consent footer,
OTP lengths (email 8 / SMS 6), callbacks, errors and verification remain native.
Guest access stays compact and is present only where the app permits it. Changing
visual onboarding order cannot skip/reorder the saved workflow, remove required
fields or change validation. Profile identity and role badges use real account
data. Account MFA, privacy, sign-out and deletion remain accessible with existing
role checks, confirmations and the 14/30-day procedure. Remote configuration
cannot grant roles, add providers, change endpoints, lower the minimum version,
submit forms or request instant deletion.

## Designer, preview and publication

Super admins with a verified MFA session can open **Account → Administration →
UI runtime**. Choose Home, Login, Onboarding or Account. Reorder sections, edit
English/Tamil copy and change supported presentation tokens. Preview login entry
or email/phone entry, and each of the four onboarding steps. Native page previews
absorb account/action taps and disable form submission; surrounding pages still
scroll. Preview does not require changing the actual user's onboarding state.

All four pages publish as one atomic document/revision. Expected-revision checks
prevent overwriting another publisher's changes. History stores complete
documents; select an entry as a draft, preview, then publish a new revision to
restore it. Drafts stay on the editor screen until published and are discarded
when leaving it. A screen preview uses only that local draft.

No existing account was promoted to super admin during setup. The owner can
publish using an already authenticated Supabase CLI without changing app roles:

```powershell
# Default channel 2: validate, no UI mutation:
python tools/publish_ui_runtime.py --file design/ui-runtime/app.json --cli <supabase-executable>
# Publish using the exact active revision returned above:
python tools/publish_ui_runtime.py --file design/ui-runtime/app.json --expected-revision 1 --publish --cli <supabase-executable>
# Restore a schema-2 history entry as a NEW revision:
python tools/publish_ui_runtime.py --restore-revision 1 --expected-revision 2 --publish --cli <supabase-executable>
# Legacy build-15 home-only channel, explicitly selected:
python tools/publish_ui_runtime.py --channel 1 --file design/ui-runtime/home.json --cli <supabase-executable>
```

The tool is pinned to the original Singapore project `sknasxzvajxjincdhhub`.
Only the active presentation document is public. History requires super-admin
MFA; public clients cannot write either table. Owner CLI publications retain
history without impersonating an app user. In-app publication also writes the
normal admin audit log. Keep secrets and personal data out of all UI documents.

## Compatibility and recovery

Schema 2 uses independent `ui_runtime_config_v2` / `ui_runtime_history_v2` tables
and `publish_ui_runtime_v2`. The original schema-1 tables, history, validator and
RPC remain available for build 15. Migration seeds schema 2 from the **current
live home layout**, adding native screen defaults, without resetting the design.
The owner CLI defaults to channel 2; `--channel 1` explicitly selects the old one.

Build 16 reads channel 2, with compatible home-channel fallback if unavailable.
It loads `ui_runtime_v2` cached settings, migrating `ui_runtime_v1` if necessary.
Schema 2 takes precedence even when its independent revision number is lower
than the old channel's. Once schema 2 is active, a legacy response cannot replace
it. Unsupported schema/build, malformed data, timeout or offline state retains
the last valid document; a new offline installation uses bundled native defaults.

Configuration refreshes on launch and at most every five minutes in the
foreground. Home pull-to-refresh checks immediately. Account pull-to-refresh
refreshes account data. Valid new presentation data updates mounted pages,
including navigator routes, while keyed sections and existing controllers keep
entered credentials, identifiers and onboarding input. Auth sessions stay active.
Background polling stops while the app is not foregrounded.

Minimum APK version is separately managed in `app_config`. No scripts, downloaded
Dart, WebView, arbitrary URL, SQL, credential or permission configuration is part
of the runtime. New schemas should use a compatible new channel.

Validation: `flutter analyze`, `flutter test`, owner-tool unit tests and the
owner-only `test/ui_runtime_screens_database_test.sql`. The SQL test rolls back
all fixture writes, including its temporary role grant.
