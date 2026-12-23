# Android build results — restored tree, release APK/AAB, size delta

Date: 2026-12-22. Scope: isolated copy `~/workspace/masjedy-tz-finder/`
plus build copies under `~/workspace/proactivity/tz-build/`. No merge,
no push, no deploy, no production change. The real repo was only read.

## 1. Headline results

Both sides built successfully as **release** builds (debug-signed, see
§7 limits), universal APK (arm64-v8a + armeabi-v7a + x86_64) and AAB:

| Artifact (with `res/raw/keep.xml`, §5) | With `timezone_finder` | Without (baseline) | Delta |
|---|---:|---:|---:|
| `app-release.apk` bytes | **113,645,467** | **108,631,783** | **+5,013,684 (+4.62%)** |
| `app-release.aab` bytes | **85,265,854** | **78,141,065** | **+7,124,789 (+9.12%)** |
| bundletool `get-size total` MIN | 33,780,834 | 31,419,421 | +2,361,413 (+7.52%) |
| bundletool `get-size total` MAX | 36,292,454 | 33,904,860 | +2,387,594 (+7.04%) |

SHA-256 (with-keep artifacts):

- with APK `6379cb8cd3d7b3cebca4adaf00fcfea4f688e0893845e7d2028dcf81e9a070c5`
- with AAB `ef7fa0ecd693a6a42fefc245dad61bd7aee25680581d95dd39765a059caa2349`
- without APK `db3e41ff6c5a684c3fdeb6bf045f9a2d9e25058687a96481bc986cc681b26480`
- without AAB `d6caf6575e6059fd502c569cb169db9488a13b6e49b8a186efc807ad3c9439f3`

Artifacts live in
`~/workspace/proactivity/tz-build/{with,without}-timezone-finder/build/app/outputs/…`.
Note (re-checked 2026-12-22 evening): the hashes above are the measured
build's, preserved byte-for-byte at
`tz-build/device-test/masjedy-1.0.0+1-tz-finder-device-test.apk` (with
APK) and `tz-build/repro-taskc-prev/app-release-prev.{apk,aab}`. The
`with-timezone-finder` build-tree outputs were rebuilt later that day
(APK 14:55 UTC, same 113,645,467 bytes, SHA-256 `16703792…`; AAB 14:57
UTC, 85,265,849 bytes, SHA-256 `373d2eda…`), so the files currently in
that tree no longer hash to the values above; the baseline outputs
still do. The measured sizes/deltas are unaffected.
The delta is **not** `timezone_finder` alone: the baseline is the
pre-adoption tree (`lat_lng_to_timezone` 0.2.0,
`flutter_local_notifications` 18.0.1, `timezone` 0.9.4, older `lib/`
without the licenses screen etc.), the "with" side is the current
isolated tree (`timezone_finder` 1.0.2, FLN 21.0.0, `timezone` 0.11.2,
plus `TimeChangeReceiver`). It is the whole adoption delta. Almost all
of it is Dart code/data compiled into `libapp.so` per ABI (APK
uncompressed): arm64-v8a 15,336,368 vs 13,501,360 (+1,835,008),
armeabi-v7a 16,564,828 vs 15,237,724 (+1,327,104), x86_64 15,532,976
vs 13,697,968 (+1,835,008); `lib/` total +4,997,120 of the
+5,013,684 APK delta. `libflutter.so`, `res/`, assets are identical
in size between sides; `classes.dex` compressed 817,973 vs 806,709.
Per-device (arm64 split inside the `.apks` set, pre-keep build):
`base-arm64_v8a.apk` 26,649,167 vs 24,814,159 (+1,835,008).

As-first-built sizes **before** the `keep.xml` fix in §5 (adhan sounds
stripped — do not quote these as the app size): with APK 87,184,315 /
AAB 66,566,256; without APK 82,170,631 / AAB 59,441,457; bundletool
MIN/MAX 15,083,270/17,594,816 vs 12,721,520/15,207,014. The APK delta
is byte-identical with and without `keep.xml` (+5,013,684).

## 2. Restoring the Android tree from the real repo (read-only)

Source: `ahmedgit120/masjedy_app`, branch `feature/hijri-calendar`
(commit `c51aad2989a29586bdd24b419afb912a045785a1`), via the GitHub
connector read tool only (`get_file_contents`), fetched sequentially
with 0.7 s spacing, directory by directory then file by file:

```
/opt/hatch/bin/github status
/opt/hatch/bin/github call-read-tool --name get_file_contents \
  --arguments-json '{"owner":"ahmedgit120","repo":"masjedy_app","path":"android","ref":"refs/heads/feature/hijri-calendar"}'
# …then the same call for every subdirectory (37 dirs) and every file (76 files)
```

Result: **76 files, 32,792,117 bytes** under `android/`. Every file
was verified against the listing: byte size **and** git blob SHA-1
(`sha1("blob <len>\0" + data)`) match. Staging copy:
`~/workspace/proactivity/tz-build/repo-android-staging/`.
Notes:

- `android/build/` exists in the repo (committed build output); it was
  deliberately **not** fetched/restored.
- The repo has **no** `android/gradlew`, `gradlew.bat`, or
  `gradle/wrapper/gradle-wrapper.jar` — only
  `gradle-wrapper.properties` (Gradle 8.14-all). The wrapper scripts/jar
  were taken from the earlier local build copy
  (`~/workspace/masjedy-tz-finder-build/android/`, Gradle 8.14 wrapper)
  and added to the isolated tree; without them nothing can build.
- 8 large `res/raw/*.mp3` files (the ~4 MB adhan files and
  `azan.mp3`) exceeded the MCP tool's inline limit: verbatim
  `File android/app/src/main/res/raw/asr_azan.mp3 is too large to
  display (4061986 bytes). Use the download URL to fetch the content: …`.
  Those were fetched with `curl` from the tool-provided download URL
  (token URL not logged) and passed the same size+SHA verification.
  First `curl` attempts for `asr_azan.mp3` timed out twice through the
  egress proxy; the third succeeded.

Integration into `~/workspace/masjedy-tz-finder/android/` (now 83
files, 32,866,641 bytes), preserving the isolated changes:

- `AndroidManifest.xml`: isolated version kept byte-for-byte (repo
  version is 3,856 bytes, isolated is 5,361 with the
  `TimeChangeReceiver` registration); verified by `diff` against a
  pre-copy backup in `~/workspace/proactivity/tz-build/preserved-isolated/`.
- `java/app/masjidy/timechange/TimeChangeReceiver.java`: kept as-is.
- `res/xml/data_extraction_rules.xml`: repo and isolated copies are
  byte-identical (577 bytes).
- `android/local.properties` and the generated
  `GeneratedPluginRegistrant.java` (pre-existing in the isolated tree)
  kept.
- Deviations from the repo tree, each required to build at all:
  1. `android/app/build.gradle.kts`: added
     `implementation("androidx.work:work-runtime:2.11.2")` — the
     receiver's compile classpath (workmanager_android declares it
     `implementation`-only; version matches workmanager_android
     0.9.3, no new runtime artifact).
  2. `android/build.gradle.kts`: subproject `compileSdkVersion(35)`
     → `(36)` with an explanatory comment (§4, failure 3).
  3. `android/app/src/main/res/raw/keep.xml`: added (§5).
  4. `gradlew`, `gradlew.bat`, `gradle/wrapper/gradle-wrapper.jar`
     added (absent from repo, above).

Total against the repo staging tree: **3 modified files**
(`android/build.gradle.kts`, `android/app/build.gradle.kts`,
`android/app/src/main/AndroidManifest.xml`) **+ 5 added files**
(`TimeChangeReceiver.java`, `res/raw/keep.xml`, `gradlew`,
`gradlew.bat`, `gradle/wrapper/gradle-wrapper.jar`), plus the
preserved VM-only `android/local.properties`. Full item-by-item diff
and decisions: `docs/build-explanation-and-ios-gate.md` §2–§3
(re-verified by `diff -rq` against the staging tree 2026-12-22
evening).

## 3. Build setup and exact commands

Toolchain (all under `~/workspace/tools/`): Flutter 3.38.5, Dart
3.10.4, Temurin JDK 17.0.21.1+2, Android SDK platform 36 +
build-tools 35.0.0/36.0.0, NDK 29.0.14033849 (repo-pinned), Gradle
8.14 (wrapper), AGP 8.11.1, Kotlin 2.2.20, bundletool 1.18.3.
App config from the repo: `applicationId com.example.mosques_app`,
versionName 1.0.0 / versionCode 1, minSdk 24, targetSdk 36,
compileSdk 36, release signing = debug keys (repo TODO unchanged).

Build copies: `~/workspace/proactivity/tz-build/with-timezone-finder/`
(rsync of the isolated tree) and `…/without-timezone-finder/` (rsync
of `~/workspace/masjedy-baseline-build/`, its `android/` refreshed
from the verified staging tree so both sides use the same repo
Android tree; baseline manifest has no receiver, as before adoption).
VM-only overrides applied identically to both build copies, **not** to
the isolated tree: `android/gradle.properties` (heap capped at
`-Xmx1536m` instead of the repo's `-Xmx8G`, workers=2, proxy
`::1:18080`), wrapper `distributionUrl` pointed at the local
`~/workspace/tools/downloads/gradle-8.14-bin.zip`, and
`local.properties` with this VM's `flutter.sdk`/`sdk.dir`.

Gradle cannot use this VM's authenticated egress proxy directly, so a
local unauthenticated bridge (`proxy_bridge_fixed.py` in the tz-build
dir, based on `~/workspace/tools/build-scripts/proxy_bridge.py` plus
preserving bytes after the CONNECT response headers) listens on
`::1:18080` and forwards with credentials from the environment.
`storage.googleapis.com` additionally terminates Java TLS handshakes
through this proxy (§4, failure 2), so the four Flutter engine Maven
artifacts (`flutter_embedding_release`, `armeabi_v7a_release`,
`arm64_v8a_release`, `x86_64_release`, version
`1.0.0-1527ae0ec577a4ef50e65f6fefcfc1326707d9bf`, pom+jar each) were
mirrored with `curl` into `~/workspace/proactivity/tz-build/flutter-maven-mirror/`
and served via `FLUTTER_STORAGE_BASE_URL=file://…/flutter-maven-mirror`
(Flutter's supported override; artifact bytes are the official ones).

Every build ran through `~/workspace/proactivity/tz-build/run_flutter_build.py`,
which sets `JAVA_HOME`, `ANDROID_HOME`, `ANDROID_SDK_ROOT`, `PATH`,
`FLUTTER_STORAGE_BASE_URL`, and
`JAVA_TOOL_OPTIONS=-Djava.net.preferIPv6Addresses=true -Djavax.net.ssl.trustStore=/home/hatch/workspace/tools/cacerts.jks -Djavax.net.ssl.trustStorePassword=changeit`,
then execs flutter. Exact invocations:

```
python3 ~/workspace/proactivity/tz-build/run_flutter_build.py \
  ~/workspace/proactivity/tz-build/with-timezone-finder pub get --offline
python3 ~/workspace/proactivity/tz-build/run_flutter_build.py \
  ~/workspace/proactivity/tz-build/with-timezone-finder build apk --release
python3 ~/workspace/proactivity/tz-build/run_flutter_build.py \
  ~/workspace/proactivity/tz-build/with-timezone-finder build appbundle --release
# same three with without-timezone-finder
# after adding keep.xml (§5), apk+appbundle re-run on both copies
~/workspace/tools/jdk17/bin/java -jar ~/workspace/tools/bundletool-all-1.18.3.jar \
  build-apks --bundle=<side>/build/app/outputs/bundle/release/app-release.aab \
  --output=<side>/app-keep.apks --mode=default --overwrite
~/workspace/tools/jdk17/bin/java -jar ~/workspace/tools/bundletool-all-1.18.3.jar \
  get-size total --apks=<side>/app-keep.apks
```

Logs: `~/workspace/proactivity/tz-build/{with,without}-{apk,aab}.log`,
`with-apk{2,3,4}.log` (failed attempts), `{with,without}-keep-rebuild.log`,
`bridge.log`. Successful final builds: with APK `✓ Built
build/app/outputs/flutter-apk/app-release.apk (113.6MB)`, with AAB
`(85.3MB)`, without APK `(108.6MB)`, without AAB `(78.1MB)`
(flutter's rounded MB; exact bytes in §1). AGP also auto-installed
CMake 3.22.1 into the SDK during the first successful run
(`License for package CMake 3.22.1 accepted. … Installing CMake
3.22.1 … finished.`).

## 4. Failures on the way (verbatim summaries)

1. **Gradle plugin resolution through the proxy** (first attempt,
   `with-apk.log`, BUILD FAILED in 2m 25s):
   `Plugin [id: 'org.jetbrains.kotlin.jvm', version: '1.9.20'] was not
   found in any of the following sources: … Plugin Repositories (could
   not resolve plugin artifact
   'org.jetbrains.kotlin.jvm:org.jetbrains.kotlin.jvm.gradle.plugin:1.9.20')`.
   Java TLS through the bridge was stalling (30 s read timeouts in a
   standalone Java fetch test while `curl` through the same bridge
   returned 200 in ~0.6 s). After fixing/restarting the bridge the
   same fetch succeeded in 0.68 s and plugin/dependency downloads
   proceeded (Gradle cache grew to ~1.3 GB).
2. **Flutter engine artifacts from `storage.googleapis.com`**
   (`with-apk2.log`, BUILD FAILED in 18m 47s, Flutter's automatic
   retry also failed in 2m 57s):
   `Execution failed for task ':app:mergeReleaseNativeLibs'. > Could
   not resolve io.flutter:armeabi_v7a_release:1.0.0-1527… > Could not
   GET 'https://storage.googleapis.com/download.flutter.io/…/armeabi_v7a_release-….pom'.
   > The server may not support the client's requested TLS protocol
   versions: (TLSv1.2, TLSv1.3). … > Remote host terminated the
   handshake`. `curl` to the same URL: 200. Worked around with the
   local Maven mirror in §3 — this is a VM egress-proxy/Java-TLS
   issue, not a project issue.
3. **compileSdk 35 vs locked `sqflite_android` 2.4.2+3**
   (`with-apk3.log`, BUILD FAILED in 2m 47s): 4 javac errors, first
   verbatim: `Utils.java:109: error: cannot find symbol … if
   (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) { symbol:
   variable BAKLAVA` (plus `Locale.of`, `Thread.threadId`). Cause:
   repo root `android/build.gradle.kts` forces
   `compileSdkVersion(35)` on all subprojects while the app itself
   uses `flutter.compileSdkVersion` = 36 and the locked sqflite
   references API 36. This would fail on Ahmed's machine too with the
   current lockfile. Fixed in the isolated tree by bumping the
   subproject compileSdk to 36 (§2 deviation 2) — **needs Ahmed's
   decision before it goes anywhere near the real repo**, same for
   `keep.xml`.
4. **Adhan sounds stripped from release** — §5.

## 5. Critical finding: release build contained no adhan sounds

The first successful APK/AAB (both sides) contained **zero** `.mp3`
files. `res/raw/` holds 13 mp3s totalling 26,458,588 bytes, but they
are referenced only by name from Dart
(`RawResourceAndroidNotificationSound(config.azanSound)` in
`notification_service.dart`), and there is no `keep.xml`, so the
release resource shrinker marked every one unreachable —
`build/app/outputs/mapping/release/resources.txt` verbatim:
`@com.example.mosques_app:raw/azan : reachable=false` (same for all
13). A release build from the repo tree as-is would ship silent
adhan/call notification sounds on Android.

Fix applied in the isolated tree (and both build copies):
`android/app/src/main/res/raw/keep.xml` with
`tools:keep="@raw/*"` (the measured build; the isolated tree has
since switched to an explicit 13-file list, 1,107 bytes —
2026-12-23 note in `docs/external-approvals-missing-data.md` §2).
Rebuilt both sides: APK now contains all 13
mp3s (26,458,588 bytes stored uncompressed), AAB contains all 13
(18,696,095 compressed). Size effect: APK +26,461,152, AAB
+18,699,598 on the "with" side. This is the size of a working app;
the pre-fix numbers in §1 are the size of a broken one.

## 6. BroadcastReceiver verification in the built APK

Manifest (aapt, build-tools 36.0.0):

```
~/workspace/tools/android-sdk/build-tools/36.0.0/aapt dump xmltree \
  …/with-timezone-finder/build/app/outputs/flutter-apk/app-release.apk AndroidManifest.xml
        A: android:name(0x01010003)="app.masjidy.timechange.TimeChangeReceiver"
        A: android:exported(0x01010010)=(type 0x12)0x0
        E: intent-filter
          E: action  android:name="android.intent.action.TIME_SET"
          E: action  android:name="android.intent.action.TIMEZONE_CHANGED"
```

`aapt dump badging`: `package: name='com.example.mosques_app'
versionCode='1' versionName='1.0.0' … compileSdkVersion='36'`,
`sdkVersion:'24'`, `targetSdkVersion:'36'`.

Dex (apkanalyzer from cmdline-tools): the class survived R8 —
`C d 2 2 513 app.masjidy.timechange.TimeChangeReceiver`, with
`onReceive` (368) and fields `TAG`/`TASK_NAME`/`UNIQUE_NAME` present.

Contract test in the isolated tree after integration:
`flutter test test/timezone_receiver_contract_test.dart` → **6/6
passed**. The full 689-test suite was not re-run in this round (only
the Android tree changed; no Dart code was touched).

Real device: `adb devices` (platform-tools) returned an empty list
both before and after the builds — **no device/emulator available on
this VM, so no on-device verification was done**: receiver delivery
on TIME_SET/TIMEZONE_CHANGED, notification rescheduling, adhan sound
playback, and installed size all remain unverified on hardware (see
`docs/timezone-receiver-device-test-plan.md`).

## 7. Honest limits of these numbers

- **Debug-signed release**: repo `buildTypes.release` still uses
  `signingConfigs.getByName("debug")`. Sizes are representative, but
  a store AAB must be re-measured with Ahmed's release keystore, and
  Play's per-device download size comes from Play Console after
  upload (bundletool MIN/MAX above is the local estimate).
- **`assets/images/` is missing from both copies** (only `.gitkeep`;
  repo has `logo2.png` 804,573 + `slogo.png` 178,504 = 983,077 bytes,
  listed read-only but not restored — out of this task's android-only
  scope). Absolute sizes therefore understate the real app by roughly
  that amount (compressed); the delta is unaffected since both sides
  lack them equally. Runtime image loading from those assets is
  likewise untested by these builds.
- **Delta attribution**: whole-adoption delta, not finder-only (§1).
  A finder-only number would need a third build (current code with
  the finder stubbed out), which was not attempted.
- Universal APK includes 3 ABIs; most users get the arm64 split
  (§1). Installed size (extracted libs, compiled code) was not
  measured — no device.
- iOS/IPA: not attempted; impossible on this Linux VM (no
  macOS/Xcode), and the isolated `ios/` tree is still incomplete.
- The two build fixes (`compileSdkVersion(36)`, `keep.xml`) and the
  wrapper files exist only in the isolated tree/build copies. Nothing
  was merged, pushed, or deployed; whether they enter the real repo
  is Ahmed's decision.
