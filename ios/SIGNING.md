# iOS signing & first Mac build — Masjedy

Status 2026-12-29 (static review): **no team is committed** (Ahmed has no Apple
Developer account; TestFlight goes through a friend's account).
Everything below is the exact Mac-session checklist. Nothing in
this repo has been compiled with Xcode or run on an iPhone yet.

## 1. Prepare

Prerequisites on the Mac: Xcode (newest SDK available; iOS 26.5
behaviour needs the 26.5 SDK, see §5), Flutter, and CocoaPods
(`pod --version`). `ios/Podfile` **is committed** (pins the
iOS 15.0 floor, see §5) but there is no committed Pods project:
Swift Package Manager is off for this app, so plugins arrive via
CocoaPods, and opening Xcode before `pod install` fails (plugin
modules and the Flutter framework are not linked yet). Exact order:

```sh
git checkout develop
flutter pub get        # regenerates Generated.xcconfig
cd ios && pod install && cd ..
                       # creates Pods/, rewrites the workspace
                       # to include Pods.xcodeproj; expect a
                       # geocoding_ios privacy-resource warning
                       # (upstream podspec path bug, harmless)
open ios/Runner.xcworkspace   # workspace, NOT .xcodeproj
```

`pod install` modifies `project.pbxproj`/workspace and the
Debug/Release xcconfigs on the Mac — that is expected; review
that diff before committing anything. A first
`flutter build ios --debug --no-codesign` (simulator) is an
equally valid smoke test and runs the same pod step.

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
  (UserDefaults required-reason 1C8F.1 App Group; Runner also
  CA92.1 own defaults, C617.1 file timestamps, 35F9.1 system
  boot time; Runner declares Precise Location / App
  Functionality / not linked / no tracking, extensions declare
  no collected data). Archive → Generate Privacy Report +
  Validate: if App Store Connect flags other required-reason
  APIs from plugins, add those reasons to Runner's manifest
  only. Mirror the Precise Location entry in App Store
  Connect's privacy label.

## 5. iOS 26.5 shield button (SDK gate)

`.openParentalControlsApp` exists only in the iOS 26.5 SDK; a
runtime `#available` check cannot make it compile on older Xcode.
It is behind the `MASJEDY_IOS_26_5_SDK` compilation condition,
**off by default**. The shield labels are always Ahmed's
Midnight «دخول / Enter» (primary) and «إغلاق / Close»
(secondary); only the primary button's *action* changes.

If the Mac's Xcode ships the iOS 26.5 SDK, add
`MASJEDY_IOS_26_5_SDK` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS`
on the **AppLockShieldAction target only** (Debug/Profile/
Release; the shield-configuration target needs no flag). Then
on iOS 26.5+ «دخول / Enter» opens Masjedy's rich lock screen;
on older iOS, or without the flag, it closes the shielded app
and Masjedy shows the rich screen when opened. Do not enable
the flag on an older SDK — the build will fail, by design,
instead of silently shipping the wrong behaviour. Deployment
targets are Runner/PrayerWidget iOS 15 (Xcode 26 rejects
deployment targets below 15.0), Screen Time extensions
iOS 16 (app lock itself requires iOS 16+). The committed
`ios/Podfile` pins `platform :ios, '15.0'` and its
post_install forces every pod to at least 15.0.

## 6. First build order

1. After §1 (`pod install` done) and §2–3 (team + App IDs):
   build the Runner scheme Debug for a simulator first (proves
   Dart/plugins/extensions compile; Screen Time itself does
   not work in Simulator), then build each extension target.
   RunnerTests is a 6th, test-only target with manual signing
   and no team — it is not part of the app or the archive.
2. Run on a real iPhone (iOS 16+ for app lock; 26.5+ to prove
   shield Enter opens Masjedy): grant Family Controls, pick
   apps/categories, 1-minute test lock, prayer-window lock,
   shield Enter/Close in Arabic and English, prayed,
   remind-later relock, emergency, disable mid-window,
   deselect all prayers, delete-my-data, widget add/refresh,
   notification + adhan sound (29s iOS trim), time-sensitive
   delivery through a Focus mode.
3. Archive Release → Validate → inspect the IPA: 4 embedded
   `.appex` (versions = Runner's), entitlements per target
   (App Group everywhere; Family Controls on Runner + 3 Screen
   Time extensions only; time-sensitive on Runner only),
   privacy manifests, AppIcon without alpha.
4. TestFlight only after Family Controls approval ×4 (Account
   Holder requests per App ID; PrayerWidget needs none).
