# iOS signing & first Mac build — Masjedy

Status 2026-12-26: **no team is committed** (Ahmed has no Apple
Developer account; TestFlight goes through a friend's account).
Everything below is the exact Mac-session checklist. Nothing in
this repo has been compiled with Xcode or run on an iPhone yet.

## 1. Prepare

```sh
git checkout feature/ios-app-lock
flutter pub get        # regenerates ios/Flutter/Generated.xcconfig
open ios/Runner.xcworkspace
```

Use an Xcode whose SDK is as new as possible. The code compiles
on older Xcode (see §5), but iOS 26.5 behaviour needs the 26.5 SDK.

## 2. Team (all 5 targets)

Either select the friend's team in Xcode under
*Signing & Capabilities* (Automatic) for **Runner, AppLockMonitor,
AppLockShield, AppLockShieldAction, PrayerWidget**, or uncomment
`DEVELOPMENT_TEAM` in `ios/Flutter/Signing.xcconfig` with the
Team ID — that file is included by Runner (Debug/Release) and by
`ios/Flutter/Extension.xcconfig` (all extensions), so one line
covers every target. A team picked in the Xcode UI overrides the
xcconfig for that target.

Do not re-add `CODE_SIGN_IDENTITY=` anywhere: the old empty value
in Release.xcconfig broke device/archive signing and was removed.

## 3. App IDs, App Group, capabilities (developer portal)

Register these App IDs under the friend's team (they may already
belong to another team — if so, stop and decide new IDs with
Ahmed; bundle IDs are also the App Group prefix):

| App ID | Capabilities |
|---|---|
| `com.masjedy.app` | App Groups, Family Controls, Time Sensitive Notifications |
| `com.masjedy.app.AppLockMonitor` | App Groups, Family Controls |
| `com.masjedy.app.AppLockShield` | App Groups, Family Controls |
| `com.masjedy.app.AppLockShieldAction` | App Groups, Family Controls |
| `com.masjedy.app.PrayerWidget` | App Groups |

App Group: `group.com.masjedy.app`, assigned to all five App IDs.

Family Controls needs Apple's entitlement approval **per App ID**
(Runner + the three Screen Time extensions, not the widget) for
TestFlight/App Store distribution. Development builds on a
provisioned iPhone work before approval; distribution does not.

## 4. Versions & privacy manifest (already wired, verify)

- Extensions use `ios/Flutter/Extension.xcconfig` as base
  configuration, so `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION`
  expand from the same `FLUTTER_BUILD_NAME`/`FLUTTER_BUILD_NUMBER`
  as Runner. After building, check each `.appex` Info.plist
  version matches Runner's.
- `PrivacyInfo.xcprivacy` is in Runner and each extension
  (UserDefaults required-reason 1C8F.1 App Group + CA92.1 own
  defaults; no tracking, no collected data). Archive → Validate:
  if App Store Connect flags other required-reason APIs from
  plugins, add those reasons to Runner's manifest only.

## 5. iOS 26.5 shield button (SDK gate)

`.openParentalControlsApp` exists only in the iOS 26.5 SDK; a
runtime `#available` check cannot make it compile on older Xcode.
It is behind the `MASJEDY_IOS_26_5_SDK` compilation condition,
**off by default** (shield button closes the app, label "Close").

If the Mac's Xcode ships the iOS 26.5 SDK, add
`MASJEDY_IOS_26_5_SDK` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS`
on **both** AppLockShield and AppLockShieldAction targets. Then
on iOS 26.5+ the button reads "Open Masjedy" and opens the app;
older iOS keeps "Close". Do not enable the flag on an older SDK —
the build will fail, by design, instead of silently shipping the
wrong behaviour.

## 6. First build order

1. Build each target Debug: Runner, AppLockMonitor, AppLockShield,
   AppLockShieldAction, PrayerWidget — expect 0 errors; fix signing
   per §2–3 if prompted.
2. Run on a real iPhone (Simulator cannot do Screen Time):
   grant Family Controls, pick apps, 1-minute test lock,
   remind-later relock, prayed, emergency, disable mid-window,
   deselect all prayers, delete-my-data.
3. Archive Release → Validate → inspect IPA entitlements,
   appex versions, privacy manifests.
4. TestFlight only after Family Controls approval ×4.
