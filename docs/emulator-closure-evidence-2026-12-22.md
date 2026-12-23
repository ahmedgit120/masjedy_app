# Emulator closure evidence — 2026-12-22 (isolated copy only)

No merge/push/deploy/publish/production. APK not sent to anyone.

## Environment actually used
- Android emulator AVD `masjedy34`, Android 14 (API 34) google_apis x86_64 system image,
  TCG software emulation (`-accel off`, no /dev/kvm, no vmx/svm), 1024 MB, 2 cores,
  swiftshader. Boot completed; `adb devices` = emulator-5554 device.
- APK installed: device-test APK 113,645,467 B, `Performing Streamed Install / Success`,
  package com.example.mosques_app v1.0.0, minSdk 24 targetSdk 36.
- Onboarding reached (Egypt/Cairo selected), permissions granted
  (POST_NOTIFICATIONS, ACCESS_FINE/COARSE_LOCATION). One ANR on relaunch under TCG
  (main thread starved ~25 s) — emulator-speed artifact, documented, not hidden.

## Receiver scenario (app closed)
- Baseline Africa/Cairo: 38 unique ScheduledNotificationReceiver alarms, 2 WorkManager jobs.
- `cmd alarm set-timezone Asia/Kuwait` with app not running: app process started,
  WorkManager BackgroundWorker started 23:59:42, **Worker result SUCCESS 00:05:11**
  (~5.5 min under TCG; real device expected far faster).
- Alarms after: 348 unique, zero duplicates; Cairo prayer absolute instants preserved,
  displayed +1h under Kuwait. Horizon extended to 2027-01-21 (354→358 after TIME_SET leg).
- TIME_SET leg explicit log: `TimeChangeReceiver: Enqueued prayer reschedule after
  android.intent.action.TIME_SET`, two workers SUCCESS.

## Adhan firing
- Clock set to 06:14 Asia/Kuwait; Fajr notification posted 06:15 (05:15 Cairo),
  channel prayer_fajr_call_v1, sound android.resource://com.example.mosques_app/raw/fajr_call,
  isNoisy=true, AudioTrack delivered 135,936 frames then stopped — sound actually played
  through emulator audio path. Pre-alert also played at 06:14.
- 13 mp3 present in APK/AAB, SHA-identical, decode-verified (prior report);
  10 reachable in-app, 3 without player (azan, sunrise_azan, sunrise_call = 5,733,531 B).
  Recommendation: delete the 3 unless distinct sunrise sound is intended; nothing deleted.

## Tests
- flutter analyze lib test: No issues found.
- flutter test: 698/698 All tests passed.

## Evidence files
docs/evidence/: alarm-before.txt, alarm-after2.txt, alarm-final.txt, notif.txt,
emulator-logcat.txt, emulator-fajr.png.

## Still external (approvals/data not yet provided)
Trusted Android tester contact + send approval; Mac/cloud-Mac access + budget;
ODbL hosting choice/account; cloud-testing provider/budget. iOS IPA not built.
Real-device (physical) behavior not claimed from emulator results.
