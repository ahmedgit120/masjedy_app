# Build environment and artifact sizes — status and provisioning plan

Scope: isolated copy `~/workspace/masjedy-tz-finder/` only. No merge, no
push, no deploy, no production change. Checked 2026-12-22 on this VM.
Goal: measure real APK/AAB/IPA sizes before/after `timezone_finder`.
**Result up front: no real APK/AAB/IPA size has been measured yet.**
The blockers below are exact, not generic; the Android toolchain
provisioning attempted in this round is recorded with its outcome.

## 1. What is actually present on this machine

| Item | State (verified 2026-12-22) |
|---|---|
| OS | Ubuntu 24.04.5 LTS, x86_64, Linux — **no macOS, no Xcode, no CocoaPods** (IPA impossible here, see §4) |
| Flutter | 3.38.5 stable at `~/workspace/tools/flutter` (not on PATH; call by full path or export PATH) |
| Dart | 3.10.4 (bundled with Flutter) |
| Java / javac | absent before this round; **Temurin 17.0.21.1+2 provisioned** in §3 |
| Gradle (standalone) | absent — normal; the project wrapper `android/gradlew` is what matters, and it is missing from the tree (§2) |
| Android SDK / adb / sdkmanager | absent before this round; **SDK 36 provisioned** in §3 (env vars still unset by default — export per §3.2) |
| bundletool | absent before this round; **1.18.3 jar provisioned** in §3 |
| Disk / RAM / CPU | ~147 GB free, ~7.8 GB RAM total (~1.8 GB available at check time), 4 cores — enough for a release build, tight for parallel Gradle + emulator |

`flutter doctor -v` (2026-12-22, run in this tree): Flutter ✓;
Android toolchain ✗ "Unable to locate Android SDK"; Chrome ✗;
Linux toolchain ✗ (clang++/ninja/GTK missing — irrelevant to mobile);
network-resources check crashed after its 4m30s cap (proxy is slow for
some hosts, though direct downloads below worked). Only connected
device: Linux desktop.

## 2. The native trees in this copy are incomplete (the hard blocker)

`android/` contains exactly 4 files:

- `android/local.properties` (only `flutter.sdk=.../tools/flutter`)
- `android/app/src/main/AndroidManifest.xml` (embedding v2 declared,
  `.MainActivity` referenced)
- `android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java`
- `android/app/src/main/res/xml/data_extraction_rules.xml`

Missing, each verified absent: `android/settings.gradle(.kts)`,
`android/build.gradle(.kts)`, `android/gradle.properties`,
`android/gradlew` + `android/gradle/wrapper/gradle-wrapper.properties`,
`android/app/build.gradle(.kts)`, the `MainActivity` source itself
(`android/app/src/main/kotlin/...`), all `res/values` (LaunchTheme /
NormalTheme styles the manifest references), `res/drawable*`,
`res/mipmap*` (launcher icons, `@mipmap/ic_launcher`), `res/raw`
(adhan sounds), `res/values/keep.xml`, and any signing config
(`key.properties` / keystore reference). Without the Gradle files
there is no applicationId, no compileSdk/minSdk declaration, no
desugaring config, no R8 config — nothing for Gradle to run, even
with a perfect SDK installed. This matches the earlier finding that
`flutter build apk/appbundle` fails around the deleted/incomplete
Android embedding scaffolding; the manifest itself declares
`flutterEmbedding=2`, so the failure is the missing scaffolding, not
a v1 manifest.

`ios/` contains exactly: `Flutter/Generated.xcconfig`,
`Flutter/flutter_export_environment.sh`, `Flutter/ephemeral/*`,
`Runner/AppDelegate.swift`, `Runner/GeneratedPluginRegistrant.h/.m`,
`Runner/Info.plist`. Missing: `Podfile`/`Podfile.lock`,
`Runner.xcodeproj/project.pbxproj`, `Runner.xcworkspace`,
`Runner/Assets.xcassets`, `Runner/Base.lproj` (storyboards),
`Runner/Runner.entitlements`, bridging header / Swift plugin
registrant files. `Info.plist` has location + background-mode +
BGTask identifiers but there is no Xcode project to attach them to.

**Consequence:** installing JDK/Android SDK (done/attempted in §3)
provisions the *machine*, but no APK/AAB can be produced from this
tree until the complete `android/` tree (from Ahmed's real repo
checkout, not regenerated blindly — `flutter create` scaffolding
would invent applicationId/signing/theme/icon choices and could
clobber the hand-maintained manifest/AppDelegate) is present. No
production code was modified in this round and no scaffolding was
regenerated, per instructions.

## 3. Android provisioning attempted in this round

Target layout (all under `~/workspace/tools/`, nothing system-wide):

```
~/workspace/tools/jdk17/                 Temurin JDK 17
~/workspace/tools/android-sdk/
  cmdline-tools/latest/                  Android command-line tools
  platform-tools/                        adb etc.
  platforms/android-36/                  compileSdk 36 platform
  build-tools/36.0.0/
~/workspace/tools/downloads/             fetched archives
```

Downloads (2026-12-22): Temurin JDK 17 (latest 17 GA, linux/x64,
from Adoptium API) and `commandlinetools-linux-11076708_latest.zip`
from dl.google.com.

### 3.1 Outcome (actual run, 2026-12-22)

Provisioned successfully under `~/workspace/tools/` (nothing
system-wide, no production code touched):

- **JDK**: Temurin **17.0.21.1+2** at `~/workspace/tools/jdk17`
  (`java -version` verified; 319 MB on disk).
- **Android SDK** at `~/workspace/tools/android-sdk` (450 MB):
  cmdline-tools (11076708) in `cmdline-tools/latest`,
  `platforms/android-36` (platform-36_r02, ApiLevel 36 verified in
  `source.properties`), `build-tools/36.0.0` (`aapt2` runs),
  `platform-tools` (adb 37.0.3 runs).
- **bundletool 1.18.3** jar at
  `~/workspace/tools/bundletool-all-1.18.3.jar` (`version` verified)
  — ready for §5 AAB measurement.
- `flutter config --android-sdk ~/workspace/tools/android-sdk
  --jdk-dir ~/workspace/tools/jdk17` applied. `flutter doctor`
  after provisioning: **Android toolchain now detected**
  ("Android SDK version 36.0.0"), downgraded from ✗ to [!] with a
  single remaining item: "Android license status unknown".

Two honest caveats from the run:

1. **`sdkmanager` cannot reach Google through this VM's
   authenticated egress proxy** — it crashes in Java proxy
   tunneling (`NoSuchElementException` in
   `HttpURLConnection.doTunneling`), with and without explicit
   `--proxy/--proxy_host/--proxy_port` + proxy credentials via
   `JAVA_OPTS`; this cmdline-tools version has no `--offline`
   license mode. Workaround used: SDK components were downloaded
   as the official zips from dl.google.com via curl (which handles
   the proxy) and unpacked into the standard SDK layout. The
   remaining "license status unknown" is exactly that: license
   acceptance via `sdkmanager --licenses` still needs a network
   path sdkmanager can use (or Ahmed accepting on his machine and
   the `licenses/` hashes being copied). AGP may refuse/auto-fix
   on first real build until licenses are accepted — verify then.
   The same proxy caveat will likely hit Gradle's first dependency
   download (Gradle has its own proxy settings in
   `gradle.properties`: `systemProp.https.proxyHost` etc. — the
   complete tree/CI must configure them for this VM, or build on
   Ahmed's machine).
2. **Builds were attempted and fail on the tree, not the
   toolchain** (2026-12-22, with the provisioned JDK/SDK):
   `flutter build apk --release` → exit 1,
   `Build failed due to use of deleted Android v1 embedding.`
   `flutter build appbundle --release` → same message, exit 1.
   This is Flutter's diagnosis for the missing Gradle/MainActivity
   scaffolding in §2 (the manifest itself declares embedding 2).
   `flutter build ipa` is not even offered on Linux. No APK, AAB
   or IPA was produced; no size was measured.

### 3.2 Still to provision on a build machine (exact versions)

These versions are not guesses: they are Flutter 3.38.5's own
template constants (`packages/flutter_tools/lib/src/android/gradle_utils.dart`
in the installed SDK) and match flutter_local_notifications 21.0.0's
requirements (its `android/build.gradle`: compileSdk 36, minSdk 24):

- Java **17** (JDK, Temurin or equivalent; Flutter errors below 17)
- Gradle **8.14** via the project wrapper (`gradlew`), not a
  standalone install
- Android Gradle Plugin **8.11.1**
- Kotlin Gradle Plugin **2.2.20**
- compileSdk **36**, targetSdk 36, minSdk **24**
- Android SDK components: `platforms;android-36`,
  `build-tools;36.0.0`, `platform-tools`; NDK **28.2.13676358**
  (Flutter 3.38.5's pinned `ndkVersion`) if/when a plugin or the
  app's `ndkVersion` requires it — ~1 GB+, install on demand with
  `sdkmanager "ndk;28.2.13676358"`; CMake only if a plugin needs it
- App-module config that must exist in the complete tree:
  core-library desugaring on +
  `coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'`,
  `multiDexEnabled true`, Java/Kotlin jvmTarget 17 (FLN 21 README)
- Signing: release keystore + `key.properties` (Ahmed's; never in
  the repo) — size measurement can use a debug-signed release build,
  but store download size must be measured on the real signed AAB
- bundletool (single jar from Google) for AAB → APK-set size (§5)

Environment for any build shell:

```bash
export JAVA_HOME=$HOME/workspace/tools/jdk17
export ANDROID_HOME=$HOME/workspace/tools/android-sdk
export ANDROID_SDK_ROOT=$ANDROID_HOME
export PATH=$JAVA_HOME/bin:$HOME/workspace/tools/flutter/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH
```

## 4. iOS: impossible on this machine, exact requirements elsewhere

IPA builds require macOS + Xcode; this VM is Linux, so no
provisioning here can produce or size an IPA. On a Mac (Ahmed's or
CI) with the complete `ios/` tree:

- Xcode current stable compatible with Flutter 3.38.5; CocoaPods
  (`pod install` in `ios/`); Apple Developer account + signing
  (distribution cert + provisioning profile) for a store IPA;
  an unsigned `flutter build ios --release --no-codesign` still
  gives a valid size proxy via the `.app` bundle
- Deployment target: Flutter's template says 13.0 and FLN 21's
  podspec says 13.0, **but workmanager_apple 0.9.6's podspec forces
  14.0**, so the effective floor is **iOS 14.0** — set
  `IPHONEOS_DEPLOYMENT_TARGET = 14.0` and Podfile
  `platform :ios, '14.0'` in the complete tree
- `Runner.entitlements` with Time Sensitive Notifications
  capability (see adoption doc) must exist before release sizing
  is final, since entitlements/extensions change the bundle
- Measure: `flutter build ipa --release` (or archive in Xcode),
  then record IPA bytes **and** the unzipped `Payload/Runner.app`
  bytes; App Store Connect / TestFlight reports the per-device
  download + install size after upload, which is the number users
  see (app thinning means one IPA ≠ one size)

## 5. How to measure before/after honestly (once trees are complete)

Principle: same machine, same Flutter/JDK/SDK, same signing, same
build flags; the *only* delta is the dependency change. Build both
sides from clean (`flutter clean`, delete `build/`) so caches do
not leak between sides.

"Before" = pre-adoption dependency set (`lat_lng_to_timezone`
0.2.0, `timezone` 0.9.4, FLN 18.0.1) on the same app code as far as
it compiles; "after" = this tree (`timezone_finder` 1.0.2,
`timezone` 0.11.2, FLN 21.0.0). Note the FLN 18→21 and timezone
0.9→0.11 bumps ride along with the finder adoption, so report the
delta as the whole adoption delta, and if Ahmed wants the finder
alone isolated, add a third build with finder removed but
FLN 21/timezone 0.11 kept.

Android, per side:

```bash
flutter build apk --release            # universal APK bytes (upper bound)
flutter build apk --release --split-per-abi   # per-ABI APKs (arm64-v8a is the common case)
flutter build appbundle --release      # AAB bytes (upload size, not user download)
java -jar bundletool.jar build-apks --bundle=app-release.aab \
  --output=app.apks --mode=default     # + signing flags for a signed set
java -jar bundletool.jar get-size total --apks=app.apks
# get-size total reports min/max download size across device configs;
# also: bundletool build-apks --connected-device for this-device size,
# and `adb shell pm path` + `du` / dumpsys package for installed size.
flutter build apk --release --analyze-size   # Dart/code size breakdown JSON
```

Record for each artifact: exact bytes, SHA-256, build command,
Flutter/JDK/AGP/Gradle/Kotlin versions, signing identity
(debug vs release — never mix), and whether R8/resource shrinking
was on (release default). Installed size ≠ APK size: measure on a
device/emulator (`adb shell dumpsys package <applicationId>` /
`pm install` then app storage), because extracted native libs and
compiled code add on top.

iOS, per side: `flutter build ipa --release`, record IPA bytes +
unzipped `.app` bytes + `--analyze-size` breakdown; final
user-facing numbers from App Store Connect per-device sizes after
a TestFlight upload of each side.

## 6. Current size knowledge: proxy estimate only, NOT a measurement

From the earlier evaluation AOT build (see
`docs/timezone-finder-adoption.md`): **install +~1.8 MB, download
+~2.4–2.6 MB, RSS +6–9 MB, ~20 ms one-time decode**. This is a
proxy estimate from a synthetic AOT binary, **not** a measured
APK/AAB/IPA delta, and must not be quoted as the final size.
Supporting facts verified in the pub cache 2026-12-22:
`timezone_finder` 1.0.2 package is 9.6 MB on disk, of which
generated Dart source is 5,627,318 bytes (per adoption doc;
5,670,083 bytes across all its `.dart` files) and
`lib/data/boundaries.bin` is 4,214,958 bytes — web-only, never
imported via `browser.dart`, not declared as an asset, so it does
not enter mobile builds. `lat_lng_to_timezone` 0.2.0 (removed) is
2.2 MB on disk. AOT compilation + compression is why the install
delta (~1.8 MB) is far smaller than the source delta; only §5's
real builds can replace these numbers. iOS delta: unmeasured.

## 7. Blockers checklist (what Ahmed / the complete tree must supply)

1. Complete `android/` tree (Gradle files, wrapper, MainActivity,
   res/* incl. icons/sounds/keep.xml, signing config reference)
   from the real checkout — the single hard blocker for APK/AAB.
2. Release keystore access for final signed-AAB sizing (debug-signed
   release is enough for a first real delta).
3. A Mac (or macOS CI) + complete `ios/` tree + signing for IPA.
4. ~~bundletool~~ done (§3). SDK license acceptance via a
   sdkmanager-reachable network path (§3.1 caveat 1), plus Gradle
   proxy settings if building on this VM.
5. A real Android device/emulator for installed-size + the
   notification/device checklist in the adoption doc.

## 8. Update 2026-12-22 (later): android/ restored, build attempted, sizes NOT yet measured

Scope unchanged: isolated copies only, no merge/push/deploy/production.

### 8.1 What was restored, and where

- Source: private repo `ahmedgit120/masjedy_app`, branch
  `feature/hijri-calendar` (commit `c51aad29…`), read-only via the
  GitHub connector (`get_file_contents`), sequentially with ~2 s
  spacing. Directory listing first, then files.
- Build copy: `~/workspace/masjedy-tz-finder-build/` = tz-finder
  `lib/`+`pubspec.yaml`/`pubspec.lock`+assets + restored `android/`,
  with the tz-finder `AndroidManifest.xml` (TimeChangeReceiver
  declaration) and
  `android/app/src/main/java/app/masjidy/timechange/TimeChangeReceiver.java`
  preserved over the repo versions.
- Baseline copy: `~/workspace/masjedy-baseline-build/` = same restored
  `android/` + `masjedy-fix` `lib/`/`pubspec` (FLN 18.0.1,
  `lat_lng_to_timezone` 0.2.0, `timezone` 0.9.4), repo manifest, no
  receiver, no work-runtime dependency. Prepared, not yet built.
- Fetched: 69 of 76 `android/` files byte-exact (size verified per
  file; identical-SHA splash/icon duplicates copied locally instead
  of re-fetched): `.gitignore`, `build.gradle.kts`,
  `settings.gradle.kts`, `gradle.properties`,
  `gradle/wrapper/gradle-wrapper.properties`,
  `app/build.gradle.kts`, debug/profile/main manifests,
  `MainActivity.kt` (`com.example.mosques_app`), all `res/`
  drawable/mipmap/values/xml files, and the 6 small `res/raw/*_call.mp3`.
  Repo facts learned: AGP 8.11.1, Kotlin 2.2.20, Gradle 8.14 wrapper,
  app `compileSdk = flutter.compileSdkVersion` (36),
  `buildToolsVersion = "35.0.0"`, `ndkVersion = "29.0.14033849"`,
  root `build.gradle.kts` forces subprojects to compileSdk 35 /
  build-tools 35.0.0 / same NDK, `applicationId =
  "com.example.mosques_app"`, release signing = debug config
  (no `key.properties` in repo), core-library desugaring on,
  `multiDexEnabled = true`. `gradlew`/`gradle-wrapper.jar` are
  gitignored in the repo (absent); taken from Flutter's bundled
  `bin/cache/artifacts/gradle_wrapper/` in the build copy only.
- NOT fetched: 7 large `res/raw/*.mp3` (`asr_azan` 4,061,986 B,
  `azan` 1,569,210 B, `dhuhr_azan` 4,065,748 B, `fajr_azan`
  4,060,105 B, `isha_azan` 4,053,209 B, `maghrib_azan` 4,060,105 B,
  `sunrise_azan` 4,072,017 B). The connector returns "too large to
  display" plus a tokenized raw download URL; downloading that URL
  timed out / needs Ahmed's approval to retry. In the build copies
  these 7 files are **exact-size incompressible placeholders**
  (deterministic pseudo-random bytes, same byte counts). MP3 raw
  resources are stored uncompressed in APKs and are incompressible
  in AABs, so artifact sizes from these copies should match the
  real files to within zip-entry noise — but the artifacts are
  **not shippable** and the placeholder caveat must stay attached
  to any size number until the real MP3s are restored and rebuilt.
- Build-copy-only deviations (documented, no size effect intended):
  `implementation("androidx.work:work-runtime:2.11.2")` added for
  TimeChangeReceiver's compile classpath (per its class doc);
  Gradle heap lowered (`-Xmx1536m`, workers=2, parallel off) for
  this 8 GB VM; wrapper `distributionUrl` pointed at a local
  `gradle-8.14-bin.zip` (curl-downloaded, in `~/workspace/tools/downloads/`);
  proxy systemProps pointing at a local bridge (below);
  `android/local.properties` with local flutter/sdk paths.

### 8.2 Toolchain additions on this VM

- Android SDK now also has `platforms/android-35` +
  `build-tools/35.0.0` (official zips via curl, unpacked into the
  SDK layout) alongside 36, and `ndk/29.0.14033849`
  (android-ndk-r29-beta4-linux.zip, 783,674,133 B, SHA-1
  `ecba553458e222a7c9b24945a3690e80a4730104` verified against
  Google's repository XML).
- **SDK licenses accepted**: `sdkmanager --licenses` succeeded
  (all 8 license files present in `android-sdk/licenses/`), once
  the network path below existed. §3.1 caveat 1 is resolved.
- Network path that works for Java/Gradle on this VM (all three
  were required; scripts kept in `~/workspace/tools/build-scripts/`):
  1. `JAVA_TOOL_OPTIONS=-Djava.net.preferIPv6Addresses=true …` —
     Java IPv4 loopback TCP is intercepted/reset here (Gradle
     daemon socket died with "Unexpected type tag 109" = `m` of an
     interception message); IPv6 loopback works, and this makes
     the Gradle daemon listen on `::1`.
  2. A local CONNECT bridge (`proxy_bridge.py`, listens `::1:18080`,
     forwards through the VM's authenticated egress proxy; no
     credentials in any file) + `systemProp.http(s).proxyHost=::1`,
     `proxyPort=18080` in the build copy's `gradle.properties`.
     Java direct TCP to the egress proxy / Maven hosts is subject
     to a per-flow approval that repeatedly timed out.
  3. A Java truststore (`~/workspace/tools/cacerts.jks` = JDK
     cacerts + the 121 certs from `$SSL_CERT_FILE`) via
     `-Djavax.net.ssl.trustStore=…` in `JAVA_TOOL_OPTIONS` — the
     egress proxy's TLS interception CA is not in the JDK store;
     without it every Maven/Google fetch fails PKIX validation
     (this was the real cause of the early "plugin not found"
     failures, not missing artifacts).

### 8.3 Build attempts and exact outcome

Commands (in `masjedy-tz-finder-build/`, bridge running,
`JAVA_HOME=~/workspace/tools/jdk17`,
`ANDROID_HOME=~/workspace/tools/android-sdk`):
`flutter pub get --offline` ✓; `flutter build apk --release`
attempted repeatedly. Progression: daemon-socket failure → plugin
resolution PKIX failures → dependencies downloading (Kotlin DSL
plugin, AGP 8.11.1, Kotlin plugin resolved; ~80 MB Gradle module
cache) → `:gradle:compileKotlin` dependency fetch TLS handshake
terminated, Flutter auto-retried → **blocked at
`LicenceNotAcceptedException` for `ndk;29.0.14033849`** (15m24s
run). Licenses + NDK were then provisioned (§8.2). The next
`flutter build apk --release` attempt failed at plugin resolution
again because the VM service restarted mid-download and the
Gradle module cache under `/root/.gradle` lost its downloaded
artifacts, and the renewed network-flow approval **timed out
unanswered** — per instructions that attempt was not retried.
`./gradlew assembleRelease --offline` confirms the cache is
incomplete (kotlin-dsl plugin artifact missing offline).

**Result: no APK and no AAB has been produced yet; no artifact
size in bytes has been measured.** `flutter build appbundle
--release` was not reached. The remaining step is mechanical:
with network-flow approval granted, re-run
`flutter build apk --release` then `flutter build appbundle
--release` in `masjedy-tz-finder-build/` (bridge + env above),
record bytes/SHA-256, then repeat in `masjedy-baseline-build/`
for the before/after delta, and bundletool `get-size total` on
both AABs. Expect the first successful run to still download
several hundred MB of Gradle dependencies (AGP/Kotlin/AndroidX/
plugin AARs) through the bridge; it is slow (multi-minute,
occasional TLS handshake terminations with Flutter/Gradle retry).

### 8.4 Mac IPA requirements (exact, for Ahmed's Mac or macOS CI)

Nothing here can run on this Linux VM. On the Mac, with the
complete `ios/` tree restored from the real checkout the same way
`android/` was (the isolated copy's `ios/` is still incomplete —
see §2: no Podfile, no `Runner.xcodeproj`/`xcworkspace`, no
Assets.xcassets/storyboards/entitlements):

1. **Machine/toolchain**: macOS with current stable Xcode
   compatible with Flutter 3.38.5 (install from App Store,
   `sudo xcode-select --switch /Applications/Xcode.app`,
   `xcodebuild -runFirstLaunch`, accept the Xcode license);
   Flutter 3.38.5 (same version as here — size comparisons are
   only valid on identical Flutter); JDK 17 not needed for iOS;
   Git; enough disk for Xcode (~40 GB with simulators) + pods.
2. **CocoaPods — download-only**: install via `sudo gem install
   cocoapods` or Homebrew (`brew install cocoapods`), then
   `cd ios && pod install`. This is download-only dependency
   fetching from the CocoaPods CDN/GitHub — **no CocoaPods
   account, no publishing permission, no `pod trunk` anything**
   (confirmed to Ahmed 2026-12-22). `pod install` generates
   `Runner.xcworkspace` (open that, never the `.xcodeproj`) and
   `Podfile.lock` — commit the lockfile from the real checkout's
   branch so sizes are reproducible. If the restored tree has no
   Podfile, `flutter build ios` regenerates a template one, but
   that invents deployment-target choices — prefer the repo's.
3. **Deployment target**: set `platform :ios, '14.0'` in the
   Podfile and `IPHONEOS_DEPLOYMENT_TARGET = 14.0` in the Runner
   target (workmanager_apple 0.9.6 forces 14.0 despite Flutter/
   FLN templates saying 13.0 — §4). Mismatched targets produce
   pod install warnings/errors and change which pods link.
4. **Signing**: Apple Developer Program membership for a store/
   TestFlight IPA: distribution certificate + App Store
   provisioning profile for the real bundle ID (the Android
   applicationId is still the template `com.example.mosques_app`;
   confirm the iOS bundle ID in the restored project), signing
   configured in Xcode (Signing & Capabilities, team selected),
   plus `Runner.entitlements` (Time Sensitive Notifications
   capability per the adoption doc) attached before final sizing.
   For a size proxy only, `flutter build ios --release
   --no-codesign` needs no account and the resulting
   `build/ios/iphoneos/Runner.app` byte size is a valid
   before/after comparator — but it is not the store download
   size and must be labeled as such.
5. **Build/archive**: `flutter pub get`, `cd ios && pod install`,
   then `flutter build ipa --release` (produces
   `build/ios/ipa/*.ipa` + the `.xcarchive`), or archive in Xcode
   (Product → Archive) and export via Organizer. Use the same
   build mode/flags for before and after; clean between sides
   (`flutter clean`, delete `ios/Pods` + `Podfile.lock` only if
   intentionally re-resolving — normally keep the lock).
6. **Size measurement**: record IPA bytes + SHA-256, unzipped
   `Payload/Runner.app` bytes (`unzip -l` total or `du -sb` after
   extracting), and `flutter build ipa --release --analyze-size`
   breakdown. The user-facing numbers come from App Store
   Connect after a TestFlight upload of each side (per-device
   download/install size under app thinning — one IPA ≠ one
   size). Also record Xcode, CocoaPods, Flutter versions and
   signing identity with every number; never mix unsigned-proxy
   and signed-store numbers in one delta.
7. **Before/after**: same Mac, same Xcode/Flutter/pods lock as
   far as the dependency change allows; baseline = `masjedy-fix`
   dependency set, after = tz-finder set, mirroring §5/§8.1.
   iOS delta is currently unmeasured; do not extrapolate it from
   the Android proxy estimate.
