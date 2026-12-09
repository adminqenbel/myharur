# Updating MyHarur

Build 18 and later download updates inside MyHarur. Tap **Update** when prompted,
or **Account → Check for updates**. The app chooses the smaller compatible APK,
shows progress and verifies the download before opening Android's installation
screen. Allow **Install unknown apps → MyHarur** if Android requests it, return
to MyHarur and tap **Install update**. Confirm **Update** in Android. Install over
the existing app to retain data. Android requires confirmation; installation is
not silent.

The download uses Android DownloadManager and continues in the background.
Reopening the update screen restores progress or the Install button. Cancellation
removes the download; failures can be retried. The previous APK is removed when
the updater checks after a successful upgrade. Byte count, SHA-256, package ID,
newer version code and the permanent signing certificate are checked before the
installer opens. No additional Flutter plugin or storage permission is needed.

Builds 17 and earlier open the release page. They need one final browser/USB APK
installation to gain the build-18 updater; remote UI configuration cannot add
native installation support. The link below remains available for manual installs.

Download the latest release from
[MyHarur releases](https://github.com/adminqenbel/myharur/releases/latest).
The universal `myharur.apk` works across supported Android devices. The smaller
`app-arm64-v8a-release.apk` is for most current phones. Android 7 or later is required.

## One-time change for older GitHub installations

Older GitHub releases used signing keys that were not retained. Android cannot
install the new permanent-key APK over those builds. Those installations need
one uninstall/reinstall to adopt the permanent signing identity.

1. Confirm that you can sign in with your existing Google account, email or
   verified phone, and save any unsent drafts or other local-only content.
2. Uninstall the old app. **Do not choose Delete account inside MyHarur.**
3. Download and install the new APK from this repository's release page.
4. Sign in using the same account. Your existing online profile and server-saved
   posts remain in MyHarur; no new account is required.

Uninstalling clears local sessions and preferences. Unsent drafts are not
guaranteed to survive. The reinstall does not delete your online MyHarur account
or server-saved content. If you cannot access your existing login method, recover
that access before uninstalling.

Apps installed through USB with the current local signing key can install the
new APK directly without uninstalling. If Android says the package conflicts
with an existing installation, follow the older-GitHub procedure above.

## Future releases

The permanent signing key is reused for subsequent APKs. Install newer versions
over the existing app to retain local data and your signed-in session. The app
checks published GitHub release metadata at startup and when resumed, with a
one-hour interval between checks. Account's manual check runs immediately.
Optional updates have a Not now option; builds below the server's minimum see a
required-update page. Restart the app to check a newly published minimum immediately.
If both metadata sources are unreachable, the app stays usable. Android may ask
you to allow installation from MyHarur (or your browser for manual downloads).

The first permanent-key release also advertises an optional update through the
existing MyHarur update policy, so older installations receive the migration
instructions. New versions read the published manifest automatically; the
database still controls the minimum supported version.
