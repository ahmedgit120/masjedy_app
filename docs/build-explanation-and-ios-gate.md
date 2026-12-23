# Build explanation (compileSdk) + iOS adoption gate

Date: 2026-12-22. Scope: **isolated only** — `~/workspace/masjedy-tz-finder/`
plus build copies under `~/workspace/proactivity/tz-build/`. No merge, no
push, no deploy, no publish, no production change. The real repo was only
read (earlier round; staging copy at
`~/workspace/proactivity/tz-build/repo-android-staging/`).

Companions: `docs/android-build-results.md` (measured APK/AAB, failures,
`keep.xml` finding), `docs/ios-ipa-build-requirements.md` (full iOS
checklist + device scenarios), `docs/build-environment-and-sizes.md`
(toolchain provisioning; note its §6 proxy estimate is superseded for
Android by the measured numbers in `android-build-results.md` §1, and
remains the only — unmeasured — statement for iOS).

**Bottom line**

1. The Android build failure is fully explained and reproduced: the repo's
   root Gradle file forces every subproject (including every plugin) to
   compile against API 35, while the locked `sqflite_android 2.4.2+3`
   references API 36 symbols. Four javac errors, build dead. The isolated
   fix is one number (35 → 36); whether it enters the real repo is Ahmed's
   decision (§3).
2. **iOS adoption is NOT complete.** No Mac build, no `pod install`, no
   native-dependency verification, no IPA, no iOS size, no device test has
   happened anywhere. §4 is the exact gate that remains.

---

## 1. The compileSdk problem, precisely

### 1.1 The three values that collide

| Where | Value | Verified how |
|---|---|---|
| Repo `android/build.gradle.kts` **line 18** (staging copy, byte-verified against repo branch `feature/hijri-calendar` @ `c51aad29`) | `compileSdkVersion(35)` inside `subprojects { afterEvaluate { … } }` (lines 11–24), together with `buildToolsVersion = "35.0.0"` (line 19) and `ndkVersion = "29.0.14033849"` (line 20) | read staging file directly |
| Repo `android/app/build.gradle.kts` **line 10** | `compileSdk = flutter.compileSdkVersion` = **36** (Flutter 3.38.5 `FlutterExtension.kt:23`: `val compileSdkVersion: Int = 36`; also `minSdkVersion = 24`, `targetSdkVersion = 36`) | read app file + installed Flutter source |
| Locked `sqflite_android` **2.4.2+3** (`pubspec.lock` lines 949–956, `dependency: transitive`) | its own `android/build.gradle` declares `compileSdk = 36` | read pub-cache package |

So the app module compiles against API 36, but the root file's
`afterEvaluate` hook runs **after** each plugin's own build file and
overwrites every Android subproject's compileSdk to 35 — including
`sqflite_android`, silently downgrading it below what its own build file
asks for. (The same hook also forces build-tools 35.0.0 and the NDK on
every subproject; those two did not cause this failure.)

How `sqflite_android` gets in: it is **transitive**, not a direct
dependency. `flutter_cache_manager 3.5.0` (direct in `pubspec.yaml`,
also pulled by `cached_network_image 3.4.1`) depends on `sqflite: ^2.4.2`
(its pubspec line 21), which resolves to `sqflite 2.4.2+1` +
`sqflite_android 2.4.2+3` in the lockfile. Nobody chose this version
directly; a routine `pub get` upgrade brought it in.

### 1.2 The exact failure

`sqflite_android 2.4.2+3`, `Utils.java`, references three API-36-only
symbols, each behind a runtime `SDK_INT` guard:

- line 109: `Build.VERSION_CODES.BAKLAVA` (the API 36 constant itself)
- line 111: `Locale.of(language, country, variant)`
- line 124: `Build.VERSION_CODES.BAKLAVA` again
- line 126: `thread.threadId()`

The runtime guard does not help: javac must resolve the symbols at
**compile** time against the compileSdk platform jar, and API 35's jar
does not contain them. Reproduced verbatim in
`~/workspace/proactivity/tz-build/with-apk3.log` (BUILD FAILED in 2m 47s):

```
Execution failed for task ':sqflite_android:compileReleaseJavaWithJavac'.
> Compilation failed; see the compiler output below.
  …/sqflite_android-2.4.2+3/android/src/main/java/com/tekartik/sqflite/Utils.java:109: error: cannot find symbol
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
    symbol:   variable BAKLAVA
  … (4 errors total: BAKLAVA ×2, Locale.of, Thread.threadId)
```

Note: `flutter_local_notifications 21.0.0` also declares
`compileSdk 36` in its Android build file and was likewise forced to 35,
but it produced no error — it apparently references no API-36-only
symbols. `sqflite_android` is the dependency that actually breaks; do
not cite FLN as requiring 36 for compilation.

### 1.3 Honest scope of "the original repo is broken"

Verified: **repo Android tree (staging, `c51aad29`) + this lockfile**
fails exactly as above, and the pre-adoption baseline lockfile
(`tz-build/without-timezone-finder/pubspec.lock`) contains the same
`sqflite_android 2.4.2+3` — so this is **not** caused by
`timezone_finder` adoption; it predates it in every tree available here.

Not verified in this slice: the real repo's own `pubspec.lock` at
`c51aad29` was not fetched. If that lockfile resolves an older
`sqflite_android`, the repo as-committed may still build on Ahmed's
machine today and break at the next `pub upgrade` that pulls 2.4.2+3.
Either way the forced-35 hook is a latent break: any plugin that starts
referencing API 36 symbols will fail the same way, with the error
pointing at the plugin, not at the root file that caused it.

---

## 2. Exact isolated changes that enabled the build (diff list)

Diff of `masjedy-tz-finder/android/` against the verified repo staging
tree (`diff -rq`, excluding `build/` and `local.properties`): **3 modified
files, 5 added files.** Nothing else in `android/` differs.

### 2.1 Modified

1. **`android/build.gradle.kts`** — line 18 `compileSdkVersion(35)` →
   lines 18–20: explanatory comment + `compileSdkVersion(36)`.
   `buildToolsVersion = "35.0.0"` and `ndkVersion = "29.0.14033849"`
   unchanged. *This is the change that fixes §1.*
2. **`android/app/build.gradle.kts`** — explicit `compileSdk = 36`
   pin (line 20, with comment lines 10–19; the repo value
   `flutter.compileSdkVersion` already equalled 36 under Flutter
   3.38.5, so this only stops a silent Flutter-default drift) and
   added `implementation("androidx.work:work-runtime:2.11.2")`
   (line 62) with comment.
   Needed only because the new `TimeChangeReceiver` (below) imports
   `androidx.work.*` (lines 7–12 of the receiver) and
   `workmanager_android 0.9.3` declares work-runtime as
   `implementation "androidx.work:work-runtime:2.11.2"` (its
   build.gradle lines 51–52) — runtime-only, not on the app module's
   compile classpath. Same version the plugin already brings: **no new
   runtime artifact** enters the APK/AAB.
3. **`android/app/src/main/AndroidManifest.xml`** — the repo version
   already listed `TIME_SET` / `TIMEZONE_CHANGED` on FLN's
   `ScheduledNotificationBootReceiver`, which ignores both actions
   (verified against FLN 21.0.0 source in the earlier round). Isolated
   version: those two actions moved to a new receiver declaration
   (lines 89–98, `app.masjidy.timechange.TimeChangeReceiver`,
   `exported="false"`), boot receiver keeps
   BOOT_COMPLETED / MY_PACKAGE_REPLACED / QUICKBOOT (lines 59–70),
   comments rewritten to say why (lines 52–88). Feature change, not a
   compile fix.

### 2.2 Added

4. **`android/app/src/main/java/app/masjidy/timechange/TimeChangeReceiver.java`**
   (145 lines) — the receiver itself; enqueues the existing WorkManager
   one-off reschedule. Feature code; compiles only because of change 2.
5. **`android/app/src/main/res/raw/keep.xml`** (1,107 bytes,
   explicit 13-file `tools:keep` list — the measured build used the
   `@raw/*` wildcard; superseded 2026-12-22 in the isolated tree)
   — not a compile fix: without it the release
   resource shrinker strips all 13 adhan/call mp3s (referenced only by
   name from Dart), shipping a silent app. Verified by building both
   ways (`android-build-results.md` §5). Size effect of a *working*
   app: APK +26,461,152 bytes vs the stripped build.
6. **`android/gradlew`** (4,971 B, executable),
7. **`android/gradlew.bat`** (2,404 B),
8. **`android/gradle/wrapper/gradle-wrapper.jar`** (53,636 B) —
   absent from the repo because the repo's `android/.gitignore`
   explicitly ignores all three (lines 1, 4, 5: `gradle-wrapper.jar`,
   `/gradlew`, `/gradlew.bat`). Only `gradle-wrapper.properties`
   (Gradle 8.14-all) is committed. A fresh clone therefore has no
   wrapper to run until something regenerates it; these copies came
   from the earlier local build copy (Gradle 8.14 wrapper).

Preserved, not repo changes: `android/local.properties` (this VM's
`flutter.sdk` path) and the generated `GeneratedPluginRegistrant.java`.

### 2.3 Build-copy-only overrides (NOT in the isolated tree, never for the repo)

Applied identically to both `tz-build/{with,without}-timezone-finder/`
copies, purely to build on this VM (`android-build-results.md` §3):

- `android/gradle.properties`: heap `-Xmx8G` → `-Xmx1536m`, workers=2,
  parallel off, proxy `::1:18080` systemProps, timeouts. (Isolated
  tree's `gradle.properties` is byte-identical to the repo's.)
- `gradle-wrapper.properties`: `distributionUrl` →
  `file:///home/hatch/workspace/tools/downloads/gradle-8.14-bin.zip`
  (isolated tree keeps the repo's `https://services.gradle.org/…8.14-all.zip`).
- `local.properties` with this VM's paths; local proxy bridge
  (`proxy_bridge_fixed.py`); Flutter engine artifacts mirrored locally
  (`FLUTTER_STORAGE_BASE_URL=file://…`) because `storage.googleapis.com`
  terminates Java TLS through this VM's egress proxy. All VM network
  plumbing, zero project significance.

With changes 1–8 (plus §2.3 plumbing), release APK + AAB built
successfully on both sides; measured sizes and hashes are in
`android-build-results.md` §1 and were re-verified against the artifact
files in this slice (with APK 113,645,467 B, with AAB 85,265,854 B,
without APK 108,631,783 B, without AAB 78,141,065 B).

---

## 3. What must change before the real repo — decisions and risks

Nothing in §2 goes to the real repo without Ahmed's explicit decision,
per the standing gates. Item by item:

1. **`compileSdkVersion(35)` → `(36)` in root `android/build.gradle.kts`**
   (recommended; smallest change that unbreaks the build).
   - Risk: low. compileSdk is compile-time only; `targetSdk` is already
     36 and `minSdk` 24, so runtime behaviour on devices does not change.
     AGP 8.11.1 (repo `settings.gradle.kts` line 22) supports API 36.
   - Requirement: every build machine/CI needs Android SDK platform 36
     installed (`platforms;android-36`); a machine with only platform 35
     will now fail with "failed to find target android-36" instead.
   - Expect possible new lint warnings (new API checks) — warnings, not
     errors, unless lint is configured fatal (not verified in repo tree).
   - Alternative A: delete the whole forced `afterEvaluate` block and
     let each plugin use its own compileSdk/build-tools/NDK. Cleaner
     long-term, bigger blast radius: every plugin's values change at
     once, including NDK/build-tools pinning the repo may rely on.
     Needs its own build + test round; not what was verified here.
   - Alternative B: pin/downgrade `sqflite_android` (dependency
     override on a transitive dep). Rejected as a fix: it freezes a
     cache-internal dependency, breaks again at the next plugin needing
     API 36, and the forced-35 hook stays as a trap.
   - Decision for Ahmed: 36 now (verified path) vs Alternative A as a
     separate cleanup task.
2. **`res/raw/keep.xml`** — required for any release build to contain
   adhan sounds at all; without it the shipped app is silent
   (verified, §2.2 item 5). The isolated tree already chose the
   explicit list of the 13 mp3s over the wildcard `@raw/*` (a future
   raw file must be added deliberately; pinned by test). Ahmed's
   remaining decision is only whether that form enters the real
   repo, together with the fate of the 3 unreferenced files
   (`docs/external-approvals-missing-data.md` §1و). Either way,
   on-device sound playback is still unverified (no device here).
3. **`work-runtime:2.11.2` pin in `app/build.gradle.kts`** — only needed
   if/when `TimeChangeReceiver` lands. Risk: version skew over time —
   if `workmanager_android` later bumps its work-runtime and this pin
   stays, Gradle silently resolves the newer of the two for runtime
   while the comment claims they match. Mitigation: keep the comment,
   re-check the pin on every workmanager upgrade.
4. **`TimeChangeReceiver` + manifest change** — feature decision,
   gated on the real-device test plan
   (`docs/timezone-receiver-device-test-plan.md`); manifest/dex
   presence in the built APK is verified, delivery on a real device
   is not.
5. **Gradle wrapper in git** — decision: commit
   `gradlew`/`gradlew.bat`/`gradle-wrapper.jar` (remove the three
   `.gitignore` lines) for reproducible clones/CI, or keep relying on
   the Flutter tool to regenerate them on Ahmed's machine (that
   regeneration was not verified here; a bare clone + `./gradlew`
   definitely fails today). Low risk either way; committing is the
   standard Flutter recommendation.
6. **Still open, unchanged by this work**: release signing is still the
   debug config (`app/build.gradle.kts` line 40, repo TODO) — store AAB
   must be re-measured with Ahmed's keystore; `applicationId` is still
   the template `com.example.mosques_app` (line 26); measured sizes
   understate the real app by the missing `assets/images/`
   (`logo2.png` + `slogo.png`, 983,077 B raw) absent from both build
   copies.

---

## 4. iOS: adoption is NOT complete — Not Verified, the Mac gate

**Status: Not Verified** until an actual Mac build produces an IPA and
the device scenarios run on a real iPhone (§4.2 steps 1–11).

### 4.1 What is verified today

- This VM is Linux: no macOS, Xcode, CocoaPods build, simulator, or
  iPhone. **No IPA has been built, no iOS size measured, no iOS device
  behaviour observed** — by anyone, anywhere, for this tree.
- The isolated `ios/` tree contains exactly **8 files** (re-verified in
  this slice): `Flutter/Generated.xcconfig`,
  `Flutter/flutter_export_environment.sh`,
  `Flutter/ephemeral/flutter_lldbinit`,
  `Flutter/ephemeral/flutter_lldb_helper.py`,
  `Runner/AppDelegate.swift`, `Runner/GeneratedPluginRegistrant.h`,
  `Runner/GeneratedPluginRegistrant.m`, `Runner/Info.plist`.
  There is no `Podfile`, no `Runner.xcodeproj`, no `Runner.xcworkspace`,
  no `Assets.xcassets`, no storyboards, no `SceneDelegate.swift`
  (which `Info.plist` references), no `Runner.entitlements`, no bundled
  notification sounds. Even on a Mac, this tree cannot archive until
  restored.
- `AppDelegate.swift` / `Info.plist` carry the workmanager registration
  and BGTask identifiers and must survive restoration (details:
  `ios-ipa-build-requirements.md` §1, §3).
- Locked native deps that must be verified on the Mac:
  flutter_local_notifications 21.0.0 (podspec floor iOS 13.0),
  workmanager 0.9.3 / workmanager_apple 0.9.6 (podspec floor **iOS
  14.0** — the binding deployment-target constraint), timezone 0.11.2,
  flutter_timezone 4.1.1, geolocator_apple 2.4.4.
- **CocoaPods is download-only** (confirmed to Ahmed 2026-12-22):
  `pod install` fetches plugin pods and generates the workspace. No
  CocoaPods account, no `pod trunk`, no publishing permission — ever,
  for this app. If a step asks for a trunk account, it is the wrong
  step; stop.

### 4.2 Exact Mac steps (condensed; full version in `ios-ipa-build-requirements.md` §2–§6)

1. Mac with current stable Xcode compatible with Flutter **3.38.5**
   (record `xcodebuild -version`, `sw_vers`), Flutter 3.38.5 exactly,
   `flutter doctor -v` iOS toolchain ✓, ~40 GB free, real iPhone
   (record model + iOS version; Developer Mode on, Mac trusted).
2. Restore the complete `ios/` tree from the real repo checkout on the
   branch Ahmed designates (not `flutter create .` — it invents bundle
   ID/signing/icons and can clobber `AppDelegate.swift`/`Info.plist`);
   overlay this copy's `AppDelegate.swift` + `Info.plist` after diffing
   for repo-only keys; restore missing `assets/images/slogo.png`,
   `logo2.png`, resolve `assets/notification-logo.png`.
3. Confirm real bundle ID in `project.pbxproj` (unknown here; Android
   ID is still the template — check iOS before any signing step),
   `SceneDelegate.swift`, storyboards, complete icon set.
4. Deployment target 14.0: Podfile `platform :ios, '14.0'` + Runner
   `IPHONEOS_DEPLOYMENT_TARGET = 14.0`.
5. `Runner.entitlements` with Time Sensitive Notifications
   (`com.apple.developer.usernotifications.time-sensitive = true`) +
   `CODE_SIGN_ENTITLEMENTS` wiring; custom notification sounds in the
   Runner bundle (`.caf`/`.aiff`/`.wav`, ≤30 s each — full-length azan
   mp3s cannot play as iOS notification sounds; product implication
   for Ahmed).
6. Install CocoaPods (`brew install cocoapods`, record
   `pod --version`); `flutter pub get`; `cd ios && pod install`
   (**download-only**, §4.1). Verify `Podfile.lock` resolves the locked
   versions above; commit `Podfile.lock` on the real branch. If the
   restored tree builds via Swift Package Manager instead, use that —
   do not switch managers mid-measurement; record which was used.
7. Native-dependency verification: open `ios/Runner.xcworkspace`
   (never the `.xcodeproj`); confirm `GeneratedPluginRegistrant`
   regenerated with all plugins; `AppDelegate.swift` compiles against
   workmanager_apple 0.9.6; BGTask identifiers match character-for-
   character across `Info.plist`, `AppDelegate.swift`, and Dart
   constants.
8. Sanity build: `flutter build ios --release --no-codesign`. Failure
   here = tree still incomplete; fix the tree, not signing.
9. Device install via automatic signing (free Personal Team is enough
   for testing; ~7-day profile expiry; Time Sensitive entitlement may
   need the paid team — record as blocked if so, don't silently drop
   it). Distribution/TestFlight requires paid Apple Developer Program
   membership and is Ahmed's explicit decision; building an IPA
   locally is not uploading it.
10. Run the device scenarios (`ios-ipa-build-requirements.md` §6:
    timezone change backgrounded vs force-quit, manual-city, clock
    shifts, DST, real travel, Focus/Time Sensitive, 64-notification
    cap, delete-my-data, permission-revoked, reboot, per-prayer
    sounds) and report measured recovery times. There is **no iOS
    equivalent of the Android TimeChangeReceiver**; "recovery only on
    app open" may be the honest result and must not be reported as
    automatic travel handling.
11. Measure before/after IPA size on the same Mac/Xcode/Flutter,
    same signing class, clean between sides
    (`flutter build ipa --release --analyze-size`, IPA bytes + SHA-256,
    unzipped `Runner.app` bytes). User-facing per-device sizes only
    from App Store Connect after a TestFlight upload Ahmed approves.

Only after steps 1–11 may anyone say iOS adoption is complete, quote an
iOS size, or make travel/adhan-reliability claims for iOS.

---

## 5. Verified vs estimate

**Verified (files/logs/artifacts inspected in this slice):**

- Repo root `compileSdkVersion(35)` line 18, app
  `flutter.compileSdkVersion` = 36, `sqflite_android 2.4.2+3` locked
  transitive (lock lines 949–956) with own `compileSdk = 36` and
  API-36 symbols at `Utils.java:109/111/124/126`.
- The 4-error javac failure, task name, and 2m 47s BUILD FAILED
  (`tz-build/with-apk3.log`); baseline lockfile has the same sqflite
  version (pre-existing, not adoption-caused).
- The complete §2 diff list (3 modified + 5 added files) via `diff`
  against the verified staging tree; `.gitignore` wrapper lines;
  workmanager_android's `implementation` work-runtime 2.11.2.
- Release APK/AAB exist at the §1 sizes of `android-build-results.md`
  (byte counts re-checked on disk); `keep.xml` effect and receiver
  presence in APK as documented there.
- `ios/` = exactly the 8 files in §4.1; no Podfile/project/workspace.

**Estimate / not verified (do not quote as fact):**

- Whether the real repo at `c51aad29` builds today on Ahmed's machine
  (its own `pubspec.lock` not fetched; §1.3).
- Any iOS size or behaviour — completely unmeasured; the Android
  +~1.8 MB install proxy in `build-environment-and-sizes.md` §6 must
  not be extrapolated to iOS.
- On-device Android behaviour: receiver delivery, notification
  rescheduling, adhan playback, installed size (no device on this VM).
- Store download sizes: bundletool MIN/MAX is a local estimate;
  Play/App Store per-device numbers exist only after upload.
- Lint-warning impact of compileSdk 36 and Flutter-tool wrapper
  regeneration on Ahmed's machine (§3 items 1 and 5).
