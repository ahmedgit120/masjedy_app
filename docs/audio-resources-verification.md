# Audio resources verification (isolated, 2026-12-22)

Scope: isolated copy / build copies only. No merge/push/deploy/publish/production change.

> **Superseded note (2026-12-23):** this document describes the
> measured build, whose `keep.xml` was the 424-byte wildcard
> `tools:keep="@raw/*"`. The isolated tree now carries an explicit
> 13-file list instead (1,107 bytes, no wildcard; see
> `docs/external-approvals-missing-data.md` §2). The mp3 inventory,
> sizes, and hashes below are unchanged; a rebuild with the explicit
> list has not been re-measured in the 2026-12-23 round.

## Artifact checked

- APK: `~/workspace/proactivity/tz-build/with-timezone-finder/build/app/outputs/apk/release/app-release.apk`
- Size: 113,645,467 bytes; 507 zip entries; 391 `res/` entries.
- Comparison APK without keep: `~/workspace/proactivity/tz-build/with-apk-no-keep.apk`, 87,184,315 bytes, 493 entries, 0 mp3.
- AAB (same build tree): `.../outputs/bundle/release/app-release.aab`, 85,265,854 bytes, contains all 13 mp3 under `base/res/raw/<name>.mp3`, total 26,458,588 bytes.

## keep.xml

`android/app/src/main/res/raw/keep.xml` (424 bytes):

```xml
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@raw/*" />
```

(with an explanatory comment that sounds are referenced only by name from Dart via
`RawResourceAndroidNotificationSound`.) It is itself packaged as `raw/keep`
(0x7f0d0009, `res/rF.xml`, 424 bytes / 293 compressed).

## The 13 mp3s in the APK

All 13 extracted from the APK are SHA-256-identical to the source files in
`android/app/src/main/res/raw/`, stored uncompressed (zip method 0), total
26,458,588 bytes. `aapt2 dump resources` (build-tools 36.0.0) maps every name
to an ID and obfuscated file; `ffprobe` + full `ffmpeg -f null` decode passed
for all 13 (exit 0, no stderr).

| Resource | ID | APK file | Bytes | Duration | Format |
|---|---|---|---:|---:|---|
| raw/asr_azan | 0x7f0d0000 | res/vD.mp3 | 4,061,986 | 169.247s | mp3 44.1kHz stereo ~192kbps |
| raw/asr_call | 0x7f0d0001 | res/vy.mp3 | 86,035 | 3.161s | mp3 44.1kHz mono |
| raw/azan | 0x7f0d0002 | res/9A.mp3 | 1,569,210 | 165.960s | mp3 16kHz mono ~75.6kbps |
| raw/dhuhr_azan | 0x7f0d0003 | res/Rm.mp3 | 4,065,748 | 169.404s | mp3 44.1kHz stereo ~192kbps |
| raw/dhuhr_call | 0x7f0d0004 | res/it.mp3 | 88,542 | 3.317s | mp3 44.1kHz mono |
| raw/fajr_azan | 0x7f0d0005 | res/ev.mp3 | 4,060,105 | 169.169s | mp3 44.1kHz stereo ~192kbps |
| raw/fajr_call | 0x7f0d0006 | res/sl.mp3 | 84,781 | 3.082s | mp3 44.1kHz mono |
| raw/isha_azan | 0x7f0d0007 | res/iC.mp3 | 4,053,209 | 168.882s | mp3 44.1kHz stereo ~192kbps |
| raw/isha_call | 0x7f0d0008 | res/Xg.mp3 | 79,765 | 2.769s | mp3 44.1kHz mono |
| raw/maghrib_azan | 0x7f0d000a | res/xn.mp3 | 4,060,105 | 169.169s | mp3 44.1kHz stereo ~192kbps |
| raw/maghrib_call | 0x7f0d000b | res/qc.mp3 | 84,781 | 3.082s | mp3 44.1kHz mono |
| raw/sunrise_azan | 0x7f0d000c | res/Jb.mp3 | 4,072,017 | 169.665s | mp3 44.1kHz stereo ~192kbps |
| raw/sunrise_call | 0x7f0d000d | res/sT.mp3 | 92,304 | 3.553s | mp3 44.1kHz mono |

Total duration 1,200.461s. Note fajr/maghrib pairs share byte size/duration but
have different SHA-256 hashes (not duplicates).

## No adverse effect on other resources

Versus the no-keep APK:

- Resource entries: 1,024 vs 1,010 — the only difference is `raw` 14 vs 0
  (13 mp3 + keep). Every other type count identical: anim 14, attr 387,
  bool 4, color 25, dimen 66, drawable 98, id 241, integer 6, interpolator 7,
  layout 42, mipmap 4, string 50, style 64, xml 2.
- `res/` files by extension: png 260 = 260, xml 118 vs 117 (the +1 is keep.xml),
  mp3 13 vs 0.
- Entry-level diff: nothing removed; only additions are the 13 mp3 +
  `res/rF.xml`; of 493 common entries, 492 are byte-identical and only
  `resources.arsc` changed (348,712 vs 347,816 bytes, +896, the raw table).
- So `tools:keep="@raw/*"` did not un-shrink or alter any other resource
  relative to the no-keep build. APK size delta 26,461,152 bytes is
  essentially the 26,458,588 bytes of mp3.

## Name references in Dart

`prayer_notification_config.dart` references 10 names (fajr/dhuhr/asr/maghrib/
isha × azan/call); sunrise reuses `fajr_call` for both sounds.
`azan`, `sunrise_azan`, `sunrise_call` have no quoted name reference in
`lib/`, `test/`, or `android/app/src/main/` — the wildcard keep retains them
anyway (5,733,531 bytes combined). Observation only; removal is a product
decision, not done here.

> **Update (2026-12-23, isolated tree only):** the three no-player
> files were deleted (`android/.../res/raw/azan.mp3`,
> `sunrise_azan.mp3`, `sunrise_call.mp3`; `ios/Runner/azan.mp3`,
> `sunrise_call.mp3` — iOS had no `sunrise_azan.mp3` and none of the
> iOS mp3s are referenced in `project.pbxproj`). `keep.xml` now
> lists exactly the 10 referenced sounds. The 13-file measurements
> above remain the historical record of that build; a rebuild
> after deletion has not been re-measured in this round.

## Verified vs unverified

- Verified: presence, IDs/names, byte-identity to source, decodeability and
  durations (desktop ffmpeg), AAB presence, no collateral resource change.
- Unverified: on-device install/playback and notification-sound behavior.
  `adb devices` (platform-tools) lists no attached device, so no install or
  playback test was possible in this environment.
