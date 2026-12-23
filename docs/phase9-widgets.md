# Phase 9 — Home-screen widgets

Two widgets, Arabic/English following the app language:

1. **Next prayer** (small, 2×2): next prayer name, its time, live countdown.
2. **Prayer times** (medium, 4×3): today's six times, next one in gold.
   Tapping either opens the app.

## Data sharing (no new package)

- Dart publishes one JSON payload (`widget_payload_v1`, schema in
  `lib/core/services/home_widget_service.dart`) on **every** successful
  prayer schedule — foreground load, settings/language changes and the
  background-maintenance reschedule all pass through
  `NotificationService.schedulePrayerNotifications`, so widgets always
  show exactly the times the notifications use. No second calculation
  path, no coordinates in the payload (instants + IANA timezone +
  language only). Up to 3 days are stored.
- **Android**: providers (`widgets/PrayerWidgetProviders.kt`) read the
  payload from the `FlutterSharedPreferences` file
  (`flutter.widget_payload_v1`). Foreground publishes also broadcast an
  immediate redraw via the `com.example.mosques_app/home_widget`
  channel in `MainActivity`. From the background isolate there is no
  channel, so the launcher redraws on `updatePeriodMillis` (30 min,
  the platform minimum). The countdown is a `Chronometer`
  (count-down mode, API 24+) and ticks every second between redraws;
  the next-prayer name can lag at most one update period after a
  prayer passes if the app is never opened.
- **iOS**: the same channel hands the payload to `AppDelegate`, which
  writes it into the App Group suite `group.com.example.mosquesApp`
  and calls `WidgetCenter.reloadAllTimelines()`. The WidgetKit
  extension (`ios/PrayerWidget/MasjedyWidget.swift`) builds timeline
  entries at each prayer instant in the payload, so it rolls over by
  itself for up to 3 days; the countdown is
  `Text(timerInterval:countsDown:)`. A background-maintenance
  reschedule cannot reach the channel, so iOS picks up new data on
  the next foreground publish (timeline rollover covers the gap).
- **Delete-my-data / explicit cancel** clears the payload everywhere
  (`HomeWidgetService.clear` from `cancelAllPrayerNotifications`,
  including the App Group copy), and widgets fall back to
  "Open Masjedy to update prayer times" — also the state when the
  3-day payload runs out. A stale/wrong time is never shown.

## iOS: NOT yet built — required Mac/Xcode steps

Honest status: the Swift source, `Info.plist` and entitlements are
complete, but the extension target is **not wired into
`Runner.xcodeproj`** and no iOS build has been verified (no Mac in
this environment). Hand-editing `project.pbxproj` unverified was
rejected: a malformed project would break the known iOS CI build.

On a Mac, in Xcode:

1. Open `ios/Runner.xcworkspace`. File → New → Target → **Widget
   Extension**, name `PrayerWidget`, bundle id
   `com.example.mosquesApp.PrayerWidget`, uncheck "Include
   Configuration App Intent". Embed in Runner.
2. Delete the generated Swift file; add
   `ios/PrayerWidget/MasjedyWidget.swift` to the new target. Point
   the target's Info.plist at `ios/PrayerWidget/Info.plist` (or keep
   the generated one — it must contain the
   `com.apple.widgetkit-extension` point identifier).
3. Signing & Capabilities, **both** Runner and PrayerWidget targets:
   add **App Groups** → `group.com.example.mosquesApp` (this also
   registers it for the App ID in the developer portal; without it,
   signed builds fail provisioning because `Runner.entitlements`
   already claims the group). Set the widget target's
   `CODE_SIGN_ENTITLEMENTS` to `PrayerWidget/PrayerWidget.entitlements`.
4. Deployment target iOS 14+ (Runner is already 14.0).
5. Build/run on a device, add both widgets, verify: times match the
   app, countdown ticks, rollover at prayer time, Arabic RTL after
   switching app language and reopening, empty state after
   delete-my-data.

## Android verification status

Kotlin/XML compile is checked by a debug APK build in this
environment when the Android SDK is present (see the Phase 9 report
for whether it ran); launcher rendering, Chronometer behaviour and
the 30-minute redraw still need a real device/emulator check:
add both widgets, compare with the app, wait past a prayer time
without opening the app, switch language, delete data.

## Known limits

- Widget language follows the app language at last publish, not the
  system locale (picker labels follow the system locale via
  `values-ar/strings.xml`).
- Times are formatted in the prayer place's timezone, so a manually
  picked city shows its own wall-clock times, like the app screen.
- No lock-screen (iOS accessory) or Wear OS variants in this phase.
