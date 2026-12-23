# Timezone / clock-change receiver — real-device test plan

Status: **implemented in the isolated copy, standalone-compiled
2026-12-22 (evidence below), NOT verified on a real device.** There
is still no complete native tree (no `android/app/build.gradle*`,
no `settings.gradle*`, no `gradlew`, no `MainActivity`) and no
device/emulator in this environment, so no APK build and no
broadcast-delivery run has happened anywhere. Dart-side contract
tests (`test/timezone_receiver_contract_test.dart`) pin the strings
shared between native and Dart; they prove nothing about broadcast
delivery, WorkManager execution, or alarms moving. Do not claim
travel/clock-change rescheduling works until this plan passes on
hardware and Ahmed approves.

## What was implemented

- `android/app/src/main/java/app/masjidy/timechange/TimeChangeReceiver.java`
  — manifest `BroadcastReceiver` for
  `android.intent.action.TIME_SET` and
  `android.intent.action.TIMEZONE_CHANGED`. On receipt it enqueues
  the **same** one-off WorkManager unique work Dart registers
  (`prayerNotificationReschedule`, `ExistingWorkPolicy.REPLACE`, no
  initial delay, network not required) using the workmanager
  plugin's own `BackgroundWorker` and input-data key, so the
  existing `rescheduleCallbackDispatcher` → `_rescheduleAll()` path
  runs unchanged. No scheduling logic in native code.
- `AndroidManifest.xml` — receiver declared `exported="false"`
  (both actions are protected system broadcasts, exempt from the
  API 26+ implicit-broadcast manifest restriction; the system
  delivers its own broadcasts to `exported=false` receivers, other
  apps cannot spoof them). The two actions were removed from
  flutter_local_notifications 21's `ScheduledNotificationBootReceiver`
  declaration, which ignores them (verified in FLN 21.0.0 source).
- `BackgroundRescheduleService` — the WorkManager unique/task names
  are now public constants (`oneOffUniqueName`, `oneOffTaskName`,
  `periodicUniqueName`, `periodicTaskName`) documented as the
  native contract. Values unchanged.

## Prerequisites before device testing (complete native tree)

1. **Gradle dependency (required to compile).** `workmanager_android`
   0.9.3 declares `androidx.work` as `implementation`, not `api`, so
   it is on the runtime classpath but **not** the app module's
   compile classpath. Add to `android/app/build.gradle(.kts)`
   dependencies, version matching the plugin's (2.11.2):
   - Groovy: `implementation "androidx.work:work-runtime:2.11.2"`
   - Kotlin DSL: `implementation("androidx.work:work-runtime:2.11.2")`
   `BackgroundWorker` needs no extra dependency (class of the
   plugin project the app already depends on). If the build still
   cannot see `dev.fluttercommunity.workmanager.BackgroundWorker`,
   stop and report — do not work around it with reflection.
2. Build a **release or profile** build (R8/minify behaviour is part
   of what must be verified; the receiver is manifest-declared and
   `@Keep`-annotated, the worker is kept by the plugin's consumer
   rules — confirm, don't assume).
3. Install, open the app once, complete onboarding, enable adhan,
   grant notification + exact-alarm + location permissions. Opening
   once is required: `Workmanager().initialize(...)` in `main.dart`
   stores the Dart callback handle the worker resolves; before the
   first open, receiver-enqueued work fails and only app-open /
   periodic recovery exists (same limit as the Dart one-off).
4. Note the app's `applicationId` (unknown in the isolated copy);
   substitute it for `<applicationId>` below.
5. Baseline evidence before each scenario:
   - `adb shell dumpsys alarm | grep -A3 <applicationId>` — pending
     prayer alarms and their instants.
   - `adb logcat -s TimeChangeReceiver` running in a terminal.
   - In-app displayed prayer times for today (screenshot).

## How to trigger (and how not to)

Use **Settings → System → Date & time** on the device: turn off
"Set time automatically" / "Set time zone automatically", then
change the timezone or the clock manually. That is the real system
path that sends the protected broadcasts.

Do **not** rely on `adb shell am broadcast -a
android.intent.action.TIMEZONE_CHANGED`: these are protected
broadcasts, shell delivery is blocked or non-equivalent on many
builds, and a pass/fail from it proves nothing about the Settings /
travel path. (`adb shell setprop persist.sys.timezone ...` likewise
does not reliably broadcast.)

## Scenarios

For each: app **closed** (swiped from recents) unless stated,
adhan on, horizon scheduled. Record: time of change, logcat line,
when the WorkManager run executed, alarm instants before/after,
next adhan actually firing at the correct wall-clock time.

### 1. Manual timezone change, GPS mode, app closed
Change zone by ≥2 hours (e.g. Cairo → London or reverse).
Expect: `TimeChangeReceiver` log within seconds; one-off work runs
(inexact — measure the delay, minutes are possible under Doze/OEM
policy, ~6 hours is a fail); horizon rebuilt. **Expectation
management:** the Dart path re-resolves timezone from coordinates,
not from the device zone. If the background GPS fix succeeds it
re-aims at the real place; if the fix fails (indoors), it reschedules
from the cached location and the horizon may legitimately stay on
the old city until a fix/app-open/periodic run. Record which
happened — "receiver fired but GPS fix failed" is a pass for this
feature and a data point for the travel story, not a receiver bug.

### 2. Manual timezone change, manual-city mode, app closed
Expect: receiver fires, work runs, horizon rebuilt for the picked
city. Prayer **instants** should be essentially unchanged (the
city's zone comes from its coordinates, not the device zone) except
today-boundary effects. A horizon that shifts by the device-zone
delta in manual mode is a **fail** (wrong zone source).

### 3. Clock set forward and backward (TIME_SET), app closed
Set the clock +2h, wait for the run, then −2h (restore automatic
time after). Expect each time: receiver log, reschedule run, no
duplicate adhan, no missed prayer that is still in the future
under the new clock, horizon rebuilt from the new "today".

### 4. Burst coalescing
Change timezone and immediately change the clock (or flip timezone
twice within a minute). Expect a single effective reschedule run
(REPLACE policy), correct final horizon, no crash, no duplicate
notifications.

### 5. App in foreground / background (not closed)
Repeat scenario 1 with the app open, then backgrounded. Expect no
crash, no UI glitch, displayed times and alarms consistent after
the run (the foreground reload path and the worker must not fight;
generation/mode guards in `_rescheduleAll` are the mechanism —
verify behaviour, not just code).

### 6. Force-stop (expected non-delivery)
Force-stop the app, change timezone. Expect: **nothing happens**
(platform rule: no broadcasts, no WorkManager until next open).
Open the app: normal recovery reschedules. This scenario documents
the limit; it is not a bug. Confirm no marketing/privacy text
claims otherwise.

### 7. Delete-my-data, then timezone change
Delete all data in-app, close the app, change timezone. The
receiver will still enqueue work (it cannot know), but the Dart
onboarding gate must refuse: **no notifications resurrect, no
location/prefs rewritten.** Any scheduled adhan after this is a
**fail** (privacy).

### 8. GPS mode with location permission revoked
Revoke location permission, close app, change timezone. Expect the
existing permission gate: horizon cancelled, nothing scheduled from
cache. Rescheduling from the cached city here is a **fail**.

### 9. Reboot, then timezone change before/after unlock
Reboot; after unlock change timezone with app closed. Expect FLN
boot reschedule (existing behaviour) plus receiver behaviour as in
scenario 1. Also note any TIME_SET delivered during boot (NTP
correction) in logcat and that it causes at most one extra
harmless reschedule.

### 10. Doze / OEM battery management
On at least one aggressive-OEM device (Xiaomi/Samsung/Huawei if
available) with battery optimization **on** for the app: leave the
device idle ≥1 hour, then change timezone via Settings (this wakes
the device, so also record the realistic travel case: change zone
automatically on landing — scenario 11). Record WorkManager delay.
Until the run executes, the old horizon keeps firing — measure how
long that window actually is per OEM.

### 11. Real travel / automatic timezone (the actual use case)
Automatic time zone on, fly or otherwise cross zones with the app
closed (or simulate with a second SIM/network zone if available).
Expect: on landing/network re-registration the system changes zone,
receiver fires, reschedule runs, next adhan at the new city's
correct time without opening the app. This is the only scenario
that validates the feature's purpose end-to-end; manual Settings
changes are proxies.

### 12. Regression sweep
- Boot reschedule still works (reboot, alarms restored).
- 6-hourly periodic maintenance still registered
  (`adb shell dumpsys jobscheduler | grep -i <applicationId>`).
- App-open one-off (1-minute delay) still registers and does not
  cancel a receiver run into oblivion: change timezone, immediately
  open the app — exactly one correct horizon results.
- Adhan fires on time for the next prayer after each scenario
  (exact-alarm path untouched).

## Pass criteria

- Scenarios 1–5, 9, 12 pass on a Pixel/stock Android (API 34+ and
  one older API if supported); 6–8 behave as specified (limits and
  gates); 10–11 measured and reported with actual delays per OEM.
- Evidence per scenario: logcat excerpt, before/after
  `dumpsys alarm`, screenshot of displayed times, delay measured.
- Any claim in store listing / privacy text / UI about travel or
  timezone handling matches the measured behaviour (inexact
  WorkManager window, force-stop limit, GPS-fix dependence) —
  Ahmed decides wording; do not ship "instant" claims.

## Verification evidence gathered 2026-12-22 (isolated, no device)

### Standalone compile of the receiver — PASSED (with one stub)

The receiver Java was compiled with `javac` (JDK 17.0.21.1,
`~/workspace/tools/jdk17`) against the real platform 36
`android.jar` and the real `androidx.work:work-runtime:2.11.2`
(the exact version `workmanager_android` 0.9.3 declares in its
`android/build.gradle`, verified in the pub cache), downloaded from
Google Maven into `~/workspace/tools/downloads/receiver-compile/`
(`work-runtime-2.11.2.aar` sha256
`7ed55d308f72d274bad72b224d568f70ae82b968de40aea31465688fb5c08d5c`;
its `classes.jar` extracted to `work-aar/classes.jar`), plus
`androidx.annotation:annotation-jvm:1.9.1` (for `@Keep`),
`kotlin-stdlib:2.0.21` (work-runtime's signatures reference
`kotlin.reflect.KClass`; without it javac fails with "cannot access
KClass"), and `com.google.guava:listenablefuture:1.0`.

One honest stub: `dev.fluttercommunity.workmanager.BackgroundWorker`
is Kotlin in the plugin and needs the Flutter engine + pigeon APIs
to compile, so a compile-only Java stub mirroring its exact public
shape (`class BackgroundWorker(Context, WorkerParameters) :
ListenableWorker`, `public static final String DART_TASK_KEY =
"dev.fluttercommunity.workmanager.DART_TASK"` — Kotlin `const val`
in a companion object compiles to exactly that field; value copied
from `BackgroundWorker.kt` line 35 in the pub cache) was compiled
alongside. It lives at
`~/workspace/tools/downloads/receiver-compile/stub/` and is **not**
part of the app. This verifies the receiver's references to
`BackgroundWorker.class` and `BackgroundWorker.DART_TASK_KEY`
type-check; it does not verify linking against the real plugin
class in a Gradle build.

Exact command (run from `~/workspace/masjedy-tz-finder/`,
`T=$HOME/workspace/tools`):

```
$T/jdk17/bin/javac -encoding UTF-8 -Xlint:all -Xmaxwarns 5 \
  -cp $T/android-sdk/platforms/android-36/android.jar:$T/downloads/receiver-compile/work-aar/classes.jar:$T/downloads/receiver-compile/annotation-1.9.1.jar:$T/downloads/receiver-compile/listenablefuture-1.0.jar:$T/downloads/receiver-compile/kotlin-stdlib-2.0.21.jar \
  -d $T/downloads/receiver-compile/out \
  $T/downloads/receiver-compile/stub/dev/fluttercommunity/workmanager/BackgroundWorker.java \
  android/app/src/main/java/app/masjidy/timechange/TimeChangeReceiver.java
```

Result: **exit 0**, `TimeChangeReceiver.class` produced (3304
bytes). The only warnings (10) are javac noting the absent
`androidx.room.ColumnInfo` annotation type referenced inside
work-runtime's own `Constraints` class — transitive, unrelated to
the receiver. (`-encoding UTF-8` is required: the source contains
em-dashes in comments and this shell's default charset is US-ASCII;
Gradle compiles UTF-8 by default.) `javap -c` on the output
confirms the bytecode references exactly:
`Intent.ACTION_TIME_CHANGED` value `"android.intent.action.TIME_SET"`,
`"android.intent.action.TIMEZONE_CHANGED"`,
`OneTimeWorkRequest.Builder(BackgroundWorker.class)`,
`Data` key `"dev.fluttercommunity.workmanager.DART_TASK"` →
`"prayerNotificationReschedule"`, `NetworkType.NOT_REQUIRED`,
`WorkManager.enqueueUniqueWork("prayerNotificationReschedule",
ExistingWorkPolicy.REPLACE, …)`.

What this proves: the Java is syntactically and type correct
against the real Android 36 + work-runtime 2.11.2 APIs. What it
does **not** prove: Gradle classpath visibility (the
`implementation "androidx.work:work-runtime:2.11.2"` line in
prerequisite 1 is still required and untested), R8 keep behaviour,
manifest merging, broadcast delivery, WorkManager execution, or
alarms moving.

### Manifest — XML valid, registration rules checked

`AndroidManifest.xml` parses as well-formed XML (Python
`xml.etree`), and the receiver entry is exactly
`app.masjidy.timechange.TimeChangeReceiver`, `exported="false"`,
actions `android.intent.action.TIME_SET` +
`android.intent.action.TIMEZONE_CHANGED`. The FLN boot receiver no
longer declares the time actions. Full `aapt2` link validation was
**not** possible: the isolated tree lacks the resources the
manifest references (`@mipmap/ic_launcher`, `@style/LaunchTheme`,
`@style/NormalTheme`) and the `${applicationName}` placeholder
needs the Gradle manifest merger — both only exist in the complete
tree.

Registration rules re-verified against Android's official
implicit-broadcast exceptions list
(developer.android.google.cn, "Implicit broadcast exceptions"):
`android.intent.action.TIME_SET` and `ACTION_TIMEZONE_CHANGED` are
explicitly exempt from the API 26+ manifest-receiver restriction
("Clock apps might need to receive these broadcasts to update
alarms when the time, timezone, or alarms change"), so a
manifest-declared receiver still receives them with the app closed.
Both are protected system broadcasts (only the system can send
them), and `exported="false"` — required explicitly on Android 12+
when an intent-filter is present — blocks other apps while the
system still delivers its own broadcasts. The declaration as
written follows those rules; delivery itself remains unproven
without hardware.

### Device / emulator — NONE available (declared, not faked)

2026-12-22 checks: `adb devices -l` → empty list (daemon started,
no devices); no `emulator` package in
`~/workspace/tools/android-sdk/` (only `build-tools`,
`cmdline-tools`, `platform-tools`, `platforms`); no AVDs
(`~/.android/avd` absent); `flutter devices` → only the Linux
desktop target. A full native build is likewise impossible in
this tree: no `gradlew`, no `settings.gradle*`, no
`android/app/build.gradle*`, no `MainActivity` (verified by
`find android -name "*.gradle*" -o -name "gradlew*" -o -name
"*MainActivity*"` → nothing). Nothing was run on hardware or an
emulator; no result below should be read as device evidence.

### Dart contract tests — 6/6 passed 2026-12-22

`flutter test test/timezone_receiver_contract_test.dart` → all 6
passed (names pinned, receiver/Dart name match, plugin worker
used, exactly the two actions, manifest `exported=false` with both
actions, FLN boot receiver cleaned). Necessary, not sufficient —
see status note.

### Exact remaining steps to finish verification

1. In the **real repo** (complete native tree), on a feature
   branch: copy `TimeChangeReceiver.java` + the manifest receiver
   block in, add `implementation "androidx.work:work-runtime:2.11.2"`
   to `android/app/build.gradle(.kts)` (prerequisite 1 above), and
   build profile/release: `flutter build apk --profile` (or
   appbundle). Confirm the compile succeeds **without** the stub —
   i.e. `BackgroundWorker` resolves from the plugin project — and
   that R8 keeps `TimeChangeReceiver` (check the merged manifest /
   mapping file in the release build).
2. Connect a real Android device (Pixel/stock API 34+ first, then
   one older API and one aggressive-OEM device per pass criteria),
   `adb install` the build, open once, complete onboarding, enable
   adhan, grant notification + exact-alarm + location permissions.
3. Run scenarios 1–12 above exactly as written, triggering only
   via Settings → System → Date & time (never `am broadcast`),
   capturing per scenario: `adb logcat -s TimeChangeReceiver`,
   before/after `adb shell dumpsys alarm | grep -A3
   <applicationId>`, WorkManager delay, next adhan firing time,
   screenshot of displayed times.
4. Only after the pass criteria are met and Ahmed approves may
   any travel/timezone claim be made; wording must reflect the
   measured inexact-WorkManager window and force-stop limit.

## Out of scope / open questions

- **iOS:** no equivalent receiver exists or is planned here.
  Whether FLN's iOS triggers follow a device timezone change
  (calendar components vs fixed zone) is unverified; iOS recovery
  remains app-open / BGTask / the 8-day horizon until separately
  device-tested. Do not extrapolate Android results to iOS.
- **Package name:** the receiver lives in the self-contained
  package `app.masjidy.timechange` because the isolated tree has no
  app namespace. Moving it into the app's own package in the real
  repo is fine — update the manifest FQCN and the contract test
  path together.
- **FLN upgrade path:** if a future flutter_local_notifications
  handles TIME_SET/TIMEZONE_CHANGED natively (verified in source),
  this receiver should be removed to avoid double rescheduling —
  Ahmed's call at that time.
