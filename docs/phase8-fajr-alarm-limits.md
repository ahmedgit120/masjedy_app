# Phase 8 — Adhan sound selection + Fajr alarm: what is real, what is not

Date: 2026-12-23. Branch work on top of `feature/timezone-finder` (753 tests,
commit `64cf9583` per handoff). No merge.

## Implemented

- **Sound selection**: the ten sounds actually bundled (short ~3s call +
  full ~169s adhan for Fajr/Dhuhr/Asr/Maghrib/Isha; measured with ffprobe).
  No reciter names are claimed — the files carry no metadata identifying a
  reciter. Choosing one makes it the at-time sound for the five prayers
  (Sunrise keeps its short call), overriding the azan on/off switch;
  "default" keeps per-prayer behaviour. Preview is a real notification
  through the same channel/sound, so it obeys current silent/DND state.
- **Android channels**: channel sound is immutable, so selected-sound and
  Fajr-alarm channels embed the sound id
  (`adhan_sound_<id>_v1`, `fajr_alarm_<id>_v1`) and are created before
  scheduling. Switching sound switches channel — no stale-sound trap.
- **Fajr alarm**: separate entry per day (id `2000000 + epochDay`),
  0/5/10/15/30 min before Fajr, own sound choice, scheduled first in the
  horizon, exact alarm-clock mode when permitted (existing
  `AndroidScheduleMode.alarmClock` path with inexact fallback), stale-diff
  cancellation when disabled, delete-my-data cancels it (managed id range).
- **Android alarm strength**: alarm channel uses
  `AudioAttributesUsage.alarm` (alarm stream — the ringer/silent switch
  normally does not silence it; alarm-category notifications are exempt
  from Do Not Disturb under default policy) + `fullScreenIntent` when the
  user enables it, with `USE_FULL_SCREEN_INTENT` declared.
- **iOS sound fix (was broken)**: before Phase 8 the Darwin sound name had
  no extension (`fajr_azan`) and none of the mp3s were in the Xcode
  project, so iOS played no custom sound at all. Now all ten files are
  registered in `project.pbxproj` Resources; full adhans ship as 29s
  trims (`<id>_ios.mp3`, first 29s, 2s fade-out) because iOS substitutes
  the default sound for notification sounds over 30s. Calls (~3s) ship
  as-is. The UI states the 29s limit next to every full adhan.
- **iOS Time Sensitive**: `Runner.entitlements` added with
  `com.apple.developer.usernotifications.time-sensitive` and
  `CODE_SIGN_ENTITLEMENTS` wired for the Runner target (3 configs).
  Notifications already used `InterruptionLevel.timeSensitive`; without
  the entitlement iOS silently downgrades them. With it, they break
  through Focus modes. **Provisioning note**: the App ID must have the
  Time Sensitive capability; automatic signing adds it, manual profiles
  must be regenerated. Unsigned CI builds are unaffected.
- **iOS 64-cap**: with the alarm on, pre-alerts shrink 2d→1d so the
  horizon is 48 at-time + 8 alarms + 6 pre-alerts = 62 pending.
- **Settings UI** (AR/EN, More → "Adhan sound & Fajr alarm"), persistence
  in SharedPreferences (`adhan_sound_id`, `fajr_alarm_*`), read by the
  scheduler itself so background reschedules honour them; delete-my-data
  wipes preferences and cancels alarm notifications. Content version
  bumped 3→4 so existing horizons recreate with new sounds/texts.

## NOT implemented / NOT claimed (platform limits)

- **No silent-mode guarantee on either platform.** The UI limits card
  says so in Arabic and English.
- **Android**: alarm volume at zero, custom DND rules, and OEM battery/
  notification restrictions can still silence or defer the alarm.
  `USE_FULL_SCREEN_INTENT` is auto-granted only to alarm/calling apps on
  Android 14+; otherwise the user must grant it manually in system
  settings, and without the grant the alarm is a heads-up notification
  (it still schedules and sounds on the alarm stream). This app does not
  currently request that grant programmatically — documented, not hidden.
- **iOS Critical Alerts** (`com.apple.developer.usernotifications.critical-alerts`,
  the only notification route through the silent switch) require written
  Apple approval per app. **Not requested, not in entitlements, not
  claimed.** If Ahmed wants it, it is an Apple Developer request with a
  justification (prayer alarm), decision + account action are his.
- **AlarmKit (iOS 26)**: Apple's real alarm API (snooze, silent-switch
  breakthrough, Live Activity) needs native Swift code + its own
  entitlement/usage description and an iOS 26 deployment path alongside
  the notification fallback for older iOS. **Documented as the correct
  future route, not implemented in this phase** — it cannot be verified
  here (no Mac/iOS 26 device in this environment) and shipping untested
  native alarm code would violate the honesty rule. Recommended as a
  dedicated phase with device testing.
- **Full adhan on iOS** is impossible via notifications (>30s rule);
  29s trim is the honest maximum. A full-length iOS adhan would need
  AlarmKit or in-app playback after tap.

## Verification status

- Verified here: unit + fake-plugin integration tests
  (`test/phase8_fajr_alarm_test.dart`) — catalogue/files/pbxproj/
  entitlements/manifest pinned, planning, iOS-cap shrink, signatures,
  platform arguments (channel ids, fullScreenIntent), disable-cancels,
  cancelAll. Full `flutter analyze` + full test suite (see report).
- **Not Verified**: real-device audibility on either platform, alarm
  stream vs silent/DND on OEM Android, full-screen intent grant
  behaviour, iOS Time Sensitive delivery with a provisioned build,
  trimmed-trim audio quality on a phone speaker. Needs the device
  checklist before any production claim.
