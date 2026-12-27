import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// Phase 8: adhan sound selection + Fajr alarm settings.
///
/// The app bundles exactly ten reachable sounds (Android
/// `res/raw`, verified by file): a short ~3s "call" and a full
/// ~169s adhan for each of Fajr/Dhuhr/Asr/Maghrib/Isha. There is
/// no sixth voice and no per-reciter catalogue — the selection
/// below is exactly those ten, labelled honestly by prayer and
/// kind, not invented reciter names (the files carry no metadata
/// identifying a reciter).
///
/// Platform truth (see docs/phase8-fajr-alarm-limits.md):
/// - Android plays the full 169s adhan from the raw resource.
/// - iOS notification sounds must be under 30s or the system
///   substitutes the default sound, so iOS bundles a 29s trimmed
///   copy (`<id>_ios.mp3`, first 29s with fade-out) of each full
///   adhan and the original ~3s call files. Before Phase 8 the
///   iOS sound name had no extension and the files were not in
///   the Xcode project at all, so iOS played no custom sound.
class AdhanSound {
  /// Raw-resource / file stem, e.g. `fajr_azan`.
  final String id;
  final String prayerName; // Fajr/Dhuhr/Asr/Maghrib/Isha
  final bool isFullAdhan;

  /// Measured duration of the bundled Android file, seconds.
  final int durationSeconds;

  const AdhanSound({
    required this.id,
    required this.prayerName,
    required this.isFullAdhan,
    required this.durationSeconds,
  });

  /// File bundled in the iOS app for this sound. Full adhans use
  /// the 29s trim (iOS 30s notification-sound limit); calls are
  /// already ~3s and ship as-is.
  String get iosFileName => isFullAdhan ? '${id}_ios.mp3' : '$id.mp3';

  /// Android channel for notifications using this sound as the
  /// user-selected at-time sound. Channel sound is immutable
  /// after creation, so the sound id is part of the channel id:
  /// switching sounds switches channels instead of silently
  /// keeping the old sound.
  String get channelId => 'adhan_sound_${id}_v1';

  /// Android channel for the Fajr alarm using this sound. A
  /// separate channel family because it uses alarm audio
  /// attributes (alarm stream), unlike ordinary notifications.
  String get fajrAlarmChannelId => 'fajr_alarm_${id}_v1';

  /// Dedicated preview channel (alarm audio attributes, like the
  /// Fajr alarm, so a silenced ringer does not mute the preview).
  /// Separate from [fajrAlarmChannelId]: previewing must not create
  /// or depend on the Fajr-alarm channel — a user who disabled that
  /// channel in system settings still hears previews, and previewing
  /// every sound does not pollute the alarm channel list.
  String get previewChannelId => 'adhan_preview_${id}_v1';
}

/// The ten bundled sounds, in prayer order, call before adhan.
const kAdhanSounds = <AdhanSound>[
  AdhanSound(
    id: 'fajr_call',
    prayerName: 'Fajr',
    isFullAdhan: false,
    durationSeconds: 3,
  ),
  AdhanSound(
    id: 'fajr_azan',
    prayerName: 'Fajr',
    isFullAdhan: true,
    durationSeconds: 169,
  ),
  AdhanSound(
    id: 'dhuhr_call',
    prayerName: 'Dhuhr',
    isFullAdhan: false,
    durationSeconds: 3,
  ),
  AdhanSound(
    id: 'dhuhr_azan',
    prayerName: 'Dhuhr',
    isFullAdhan: true,
    durationSeconds: 169,
  ),
  AdhanSound(
    id: 'asr_call',
    prayerName: 'Asr',
    isFullAdhan: false,
    durationSeconds: 3,
  ),
  AdhanSound(
    id: 'asr_azan',
    prayerName: 'Asr',
    isFullAdhan: true,
    durationSeconds: 169,
  ),
  AdhanSound(
    id: 'maghrib_call',
    prayerName: 'Maghrib',
    isFullAdhan: false,
    durationSeconds: 3,
  ),
  AdhanSound(
    id: 'maghrib_azan',
    prayerName: 'Maghrib',
    isFullAdhan: true,
    durationSeconds: 169,
  ),
  AdhanSound(
    id: 'isha_call',
    prayerName: 'Isha',
    isFullAdhan: false,
    durationSeconds: 3,
  ),
  AdhanSound(
    id: 'isha_azan',
    prayerName: 'Isha',
    isFullAdhan: true,
    durationSeconds: 169,
  ),
];

AdhanSound? adhanSoundById(String? id) {
  if (id == null) return null;
  for (final s in kAdhanSounds) {
    if (s.id == id) return s;
  }
  return null;
}

/// User settings for Phase 8. Defaults preserve pre-Phase-8
/// behaviour exactly: per-prayer sound (azan toggle decides
/// call vs full adhan) and no Fajr alarm.
class AdhanSoundSettings {
  /// Selected at-time sound id, or null for the per-prayer
  /// default. When set, it is THE at-time sound for the five
  /// prayers (Sunrise keeps its short call — it is not a
  /// prayer), overriding the azan on/off toggle's call/adhan
  /// choice. The UI states this explicitly.
  final String? soundId;

  final bool fajrAlarmEnabled;

  /// Minutes before Fajr the alarm fires (0 = at Fajr).
  final int fajrAlarmMinutesBefore;

  /// Sound for the Fajr alarm; defaults to the full Fajr adhan.
  final String fajrAlarmSoundId;

  /// Android only: ask for a full-screen intent. Honoured only
  /// if the system grants USE_FULL_SCREEN_INTENT (Android 14+
  /// restricts it; otherwise the alarm is a heads-up
  /// notification). Never a silent-mode guarantee.
  final bool fajrFullScreen;

  /// Minutes before each prayer the pre-alert fires.
  /// 0 = pre-alert off. Default 15 preserves prior behaviour.
  final int preAlertMinutesBefore;

  const AdhanSoundSettings({
    this.soundId,
    this.fajrAlarmEnabled = false,
    this.fajrAlarmMinutesBefore = 0,
    this.fajrAlarmSoundId = 'fajr_azan',
    this.fajrFullScreen = true,
    this.preAlertMinutesBefore = 15,
  });

  static const kMinutesChoices = <int>[0, 5, 10, 15, 30];
  static const kPreAlertChoices = <int>[0, 5, 10, 15, 20, 30, 45, 60];
  static const kMaxMinutesBefore = 60;

  AdhanSound? get selectedSound => adhanSoundById(soundId);
  AdhanSound get fajrAlarmSound =>
      adhanSoundById(fajrAlarmSoundId) ?? kAdhanSounds[1];

  AdhanSoundSettings copyWith({
    String? soundId,
    bool clearSound = false,
    bool? fajrAlarmEnabled,
    int? fajrAlarmMinutesBefore,
    String? fajrAlarmSoundId,
    bool? fajrFullScreen,
    int? preAlertMinutesBefore,
  }) => AdhanSoundSettings(
    soundId: clearSound ? null : (soundId ?? this.soundId),
    fajrAlarmEnabled: fajrAlarmEnabled ?? this.fajrAlarmEnabled,
    fajrAlarmMinutesBefore:
        fajrAlarmMinutesBefore ?? this.fajrAlarmMinutesBefore,
    fajrAlarmSoundId: fajrAlarmSoundId ?? this.fajrAlarmSoundId,
    fajrFullScreen: fajrFullScreen ?? this.fajrFullScreen,
    preAlertMinutesBefore: (preAlertMinutesBefore ?? this.preAlertMinutesBefore)
        .clamp(0, kMaxMinutesBefore),
  );

  /// Signature fragment: any change recreates affected
  /// notifications instead of leaving the old sound/alarm in
  /// place for the rest of the horizon.
  /// Fragment for Fajr-alarm entries ONLY: the selected at-time
  /// sound ([soundId]) is deliberately absent — the alarm does not
  /// use it, and including it recreated every alarm (churn) when
  /// the user merely changed the at-time sound.
  String get signaturePart =>
      'alarm=${fajrAlarmEnabled ? '$fajrAlarmMinutesBefore/$fajrAlarmSoundId/${fajrFullScreen ? 'fs' : 'nofs'}' : 'off'}';

  /// Fragment for ordinary at-time entries: only the selected
  /// sound, so toggling the Fajr alarm does not recreate the
  /// whole prayer horizon.
  String get soundSignaturePart => 'snd=${soundId ?? 'per-prayer'}';

  static const _kSound = 'adhan_sound_id';
  static const _kAlarmEnabled = 'fajr_alarm_enabled';
  static const _kAlarmMinutes = 'fajr_alarm_minutes_before';
  static const _kAlarmSound = 'fajr_alarm_sound_id';
  static const _kAlarmFullScreen = 'fajr_alarm_full_screen';
  static const _kPreAlertMinutes = 'pre_alert_minutes_before';

  /// All preference keys owned here (delete-my-data wipes all
  /// preferences; listed for tests/documentation).
  static const prefKeys = <String>[
    _kSound,
    _kAlarmEnabled,
    _kAlarmMinutes,
    _kAlarmSound,
    _kAlarmFullScreen,
    _kPreAlertMinutes,
  ];

  /// Reads from already-loaded [prefs] (background-isolate safe;
  /// the scheduler reads settings itself so no caller can forget
  /// to pass them). Unknown/corrupt values fall back to the
  /// defaults instead of breaking scheduling.
  factory AdhanSoundSettings.fromPrefs(SharedPreferences prefs) {
    final soundId = prefs.getString(_kSound);
    final alarmSoundId = prefs.getString(_kAlarmSound);
    final minutes = prefs.getInt(_kAlarmMinutes) ?? 0;
    return AdhanSoundSettings(
      soundId: adhanSoundById(soundId)?.id,
      fajrAlarmEnabled: prefs.getBool(_kAlarmEnabled) ?? false,
      fajrAlarmMinutesBefore: minutes.clamp(0, kMaxMinutesBefore),
      fajrAlarmSoundId: adhanSoundById(alarmSoundId)?.id ?? 'fajr_azan',
      fajrFullScreen: prefs.getBool(_kAlarmFullScreen) ?? true,
      preAlertMinutesBefore: (prefs.getInt(_kPreAlertMinutes) ?? 15).clamp(
        0,
        kMaxMinutesBefore,
      ),
    );
  }

  static Future<AdhanSoundSettings> load() async =>
      AdhanSoundSettings.fromPrefs(await SharedPreferences.getInstance());

  /// Serializes saves: rapid setting changes must land in tap
  /// order, never with an older save overwriting a newer one.
  static Future<void> _saveQueue = Future<void>.value();

  Future<void> save() {
    final run = _saveQueue.then((_) => _saveNow());
    _saveQueue = run.catchError((Object _) {});
    return run;
  }

  Future<void> _saveNow() async {
    final prefs = await SharedPreferences.getInstance();
    if (soundId == null) {
      await prefs.remove(_kSound);
    } else {
      await prefs.setString(_kSound, soundId!);
    }
    await prefs.setBool(_kAlarmEnabled, fajrAlarmEnabled);
    await prefs.setInt(
      _kAlarmMinutes,
      fajrAlarmMinutesBefore.clamp(0, kMaxMinutesBefore),
    );
    await prefs.setString(_kAlarmSound, fajrAlarmSound.id);
    await prefs.setBool(_kAlarmFullScreen, fajrFullScreen);
    await prefs.setInt(
      _kPreAlertMinutes,
      preAlertMinutesBefore.clamp(0, kMaxMinutesBefore),
    );
  }
}
