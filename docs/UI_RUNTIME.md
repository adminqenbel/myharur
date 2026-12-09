# MyHarur runtime 3 (build 17)

Build 17 adds a lightweight native runtime for branding, layouts, navigation and
new data-driven features. Supported changes publish remotely; an APK is required
for a new native SDK, OS permission, component implementation or OS launcher icon.
There is no downloaded executable code, script engine or WebView.

## Remote capabilities

- Login, email/phone entry, onboarding and account: section order, bilingual copy,
  optional branding, horizontal text alignment, **vertical content alignment**,
  spacing, padding, content width, logo width, card radius and panel appearance.
  Login controls stay pinned at the top; centered content scrolls when the keyboard
  or a smaller screen needs more space. Forms keep their native controllers.
- Branding: immutable PNG/JPG/WebP logos and images, TTF/OTF fonts, splash animation
  and duration. In-app logos can change without changing the Android launcher icon.
- Theme: blue/indigo/teal palettes, light backgrounds, text scaling and reduced motion.
  Operating-system text scaling remains effective. Semantic danger/warning colors
  and provider identities remain native.
- Navigation: reorder/relabel native tabs; home, reports and account stay available.
  Staff review remains role-controlled. Optional feature pages also appear as home
  and account links. Public pages can be browsed through guest access.
- New feature pages: text, images, icons, buttons, cards, columns, rows, responsive
  grids, dividers, spacers, notices, FAQs, native feeds, forms, calculators and metrics.
  Eight insertion points extend existing home/login/onboarding/account screens.
- Actions: open registered native destinations, another feature page, a public HTTPS
  link or refresh configuration. Feeds use the existing news/reports/events/jobs
  services; module switches and account access remain enforced.
- Forms: up to eight typed fields, authenticated submission, server validation,
  account ownership checks, idempotent request IDs, five submissions per user/hour
  and private history. Profile completion and active-account checks apply. Answers
  are not stored in public configuration or logged. Account deletion cascades to
  submission records through the existing delayed deletion process.
- Calculators: bounded numeric inputs and add/subtract/multiply/divide/min/max/power
  expression trees. No eval, arbitrary functions or external requests.

The exact registry and limits are in [runtime-capabilities.json](../tools/runtime-capabilities.json).
This is a finite native component runtime: it can assemble new content, directories,
FAQs, registration/feedback workflows and numeric tools, but cannot invent a native
capability that has not been implemented in the app.

## Designer and publication

A super admin with MFA opens **Account → Administration → UI runtime**. Screen
controls edit layouts; **runtime** opens branding/theme controls, feature templates
and the validated feature/navigation document. Templates start disabled. Preview
native screens, feature pages and all onboarding steps before publishing. Previews
cannot submit forms or invoke account actions.

All pages/settings publish atomically with revision checks and history. Restore a
history entry as a draft, then publish a new revision. Turning off the runtime
switch restores bundled native presentation; auth and minimum-version enforcement
remain active. Drafts stay local to the editor until published. No account roles
were promoted during setup; the owner CLI is available without app-role changes.

```powershell
# Validate schema 3 (default channel):
python tools/publish_ui_runtime.py --file design/ui-runtime/runtime3.json --cli <supabase-executable>
# Publish using the exact active revision returned above:
python tools/publish_ui_runtime.py --file design/ui-runtime/runtime3.json --expected-revision 1 --publish --cli <supabase-executable>
# Upload a public immutable image/font; use a workspace-relative file path:
python tools/upload_runtime_asset.py assets/brand/logo.png --metadata-out build/logo-metadata.json --cli <supabase-executable>
# Add that metadata under runtime.assets and reference its ID in branding.logo/font.
# Roll back by publishing an earlier document as a new revision:
python tools/publish_ui_runtime.py --restore-revision 1 --expected-revision 2 --publish --cli <supabase-executable>
```

Channel 1 remains selectable with `--channel 1`; channel 2 with `--channel 2`.
The tool is pinned to the original Singapore project `sknasxzvajxjincdhhub`.
The Storage uploader uses CLI authentication without reading API keys. Public
assets belong in `ui-runtime-assets`; never upload private documents or secrets.
Public configuration must not contain personal data, including staff-only pages:
page audience controls presentation; private form answers use separate RLS storage.

## Lightweight delivery and recovery

Config is capped at 64 KiB, six pages, 180 components, five nesting levels and
three columns per row/grid. Unchanged foreground checks fetch small revision
metadata rather than the full document. Module switches refresh alongside it.
Polling stops in the background; foreground checks are at most every five minutes,
with Home pull-to-refresh forcing a check. Cached native UI renders immediately.

Assets use SHA-256 filenames and byte verification, two concurrent downloads, a
1 MiB image / 2 MiB font limit and an 8 MiB encoded asset budget. Android retains a
bounded disk cache; web can reuse immutable HTTP caching. Image dimensions are
bounded before rendering. At most three remote font families register per launch;
restart the app to use another family after reaching that budget. Failure keeps
bundled imagery/Inter. No new heavyweight dependency was introduced: crypto and
path_provider were already present transitively.

Schema 3 uses independent config/history tables; build-15/16 channels are intact.
Unsupported or invalid data keeps the last valid configuration. New installations
without usable cache use bundled defaults. Credentials, providers, required
onboarding, OTP lengths (email 8 / SMS 6), MFA, sign-out, deletion confirmations and
14/30-day retention stay native. Runtime configuration cannot lower `app_config`
minimum versions or redirect authentication endpoints.

Validation includes Flutter tests, owner-tool tests, and the **read-only**
`test/runtime_platform_database_test.sql`. Production validation does not insert
synthetic submissions, publish test pages or change profile/role records.
