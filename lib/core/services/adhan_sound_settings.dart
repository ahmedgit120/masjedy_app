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
  final String prayerName; // Fajr/Dhuhr/Asr/Maghrib/Isha, '' for voices
  final bool isFullAdhan;

  /// Display names for named voices (Makkah, Madinah, ...);
  /// null for the legacy per-prayer sounds, labelled by prayer.
  final String? nameAr;
  final String? nameEn;

  /// Licence attribution for bundled third-party recordings,
  /// shown in التصاريح (licenses). Null for legacy sounds.
  final String? attribution;

  /// Measured duration of the bundled Android file, seconds.
  final int durationSeconds;

  const AdhanSound({
    required this.id,
    this.prayerName = '',
    required this.isFullAdhan,
    required this.durationSeconds,
    this.nameAr,
    this.nameEn,
    this.attribution,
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

/// Legacy ten per-prayer sounds first (indices relied on by
/// fallbacks), then the named voices Ahmed picks from.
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

  // Named voices (2027-01-02, Ahmed's request): freely licensed
  // recordings from Wikimedia Commons only — CC0, CC BY 3.0 or CC BY-SA 4.0,
  // each verified on its Commons file page. Trimmed/levelled and
  // re-encoded mono 64kbps; iOS ships the first 29s. Attribution
  // for the CC BY recordings lives in التصاريح (licenses screen)
  // via [attribution]. Unlicensed famous adhans (e.g. studio
  // recordings of well-known muezzins) are deliberately absent.
  AdhanSound(
    id: 'adhan_makkah',
    isFullAdhan: true,
    durationSeconds: 189,
    nameAr: 'أذان مكة',
    nameEn: 'Makkah adhan',
    attribution:
        '"Adhan, Great Mosque of Mecca - Jan 21, 2013" by Seyfula Islam, '
        'CC BY 3.0, via Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Adhan,_Great_Mosque_of_Mecca_-_Jan_21,_2013.webm '
        '(trimmed from 8s, levelled, re-encoded; iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_makkah_maghrib',
    isFullAdhan: true,
    durationSeconds: 183,
    nameAr: 'أذان مكة (المغرب)',
    nameEn: 'Makkah adhan (Maghrib)',
    attribution:
        '"Maghrib Adhan at the Masjid al Haram, Mecca - 25 Feb, 2012" '
        'by 3omar Faruq, CC BY 3.0, via Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Maghrib_Adhan_at_the_Masjid_al_Haram,_Mecca_-_25_Feb,_2012.webm '
        '(adhan segment extracted, levelled, re-encoded; iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_madinah',
    isFullAdhan: true,
    durationSeconds: 187,
    nameAr: 'أذان المدينة',
    nameEn: 'Madinah adhan',
    attribution:
        '"Call to prayer from the Prophet\'s Mosque" by ejaz215, '
        'CC BY 3.0, via Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:33937_ejaz215_call-to-prayer-from-the-prophet-s-mo.ogg '
        '(levelled, re-encoded; iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_beautiful',
    isFullAdhan: true,
    durationSeconds: 154,
    nameAr: 'أذان هادئ',
    nameEn: 'Calm adhan',
    attribution:
        '"Beautiful adhan" by Adam-synagda, CC0 1.0, via Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Beautiful_adhan.ogg '
        '(levelled, re-encoded; iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_azeez',
    isFullAdhan: true,
    durationSeconds: 87,
    nameAr: 'أذان عاقب عزيز',
    nameEn: 'Aaqib Azeez adhan',
    attribution:
        '"The Adhan - Muslim Call to Prayer - Aaqib Azeez" by Atcovi, '
        'CC0 1.0 (as marked on the current Commons file page), via '
        'Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:The_Adhan_-_Muslim_Call_to_Prayer_-_Aaqib_Azeez.mp3 '
        '(levelled, re-encoded; iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_malmo',
    isFullAdhan: true,
    durationSeconds: 248,
    nameAr: 'أذان مالمو',
    nameEn: 'Malmö adhan',
    attribution:
        '"Eid al-Fitr Fajr azan at Malmö Mosque - 19 August 2012" '
        '(Besim Azemi) by Islamic Center Malmö, CC BY 3.0, via '
        'Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Eid_al-Fitr_Fajr_azan_at_Malm%C3%B6_Mosque_-_19_August_2012.webm '
        '(audio extracted, levelled, re-encoded; iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_azan',
    isFullAdhan: true,
    durationSeconds: 183,
    nameAr: 'أذان كلاسيكي',
    nameEn: 'Classic adhan',
    attribution:
        '"Azan" by Andrewler, CC BY-SA 4.0, via Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Azan.ogg '
        '(levelled, re-encoded; iOS first 29s; adapted recording '
        'shared under CC BY-SA 4.0)',
  ),
  AdhanSound(
    id: 'adhan_hassan',
    isFullAdhan: true,
    durationSeconds: 176,
    nameAr: 'أذان الحسن الثاني',
    nameEn: 'Hassan II adhan',
    attribution:
        '"Llamada a oración Mezquita Hassan II" by Fraguando, '
        'CC BY-SA 4.0, via Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Llamada_a_oraci%C3%B3n_Mezquita_Hassan_II.wav '
        '(levelled, re-encoded; iOS first 29s; adapted recording '
        'shared under CC BY-SA 4.0)',
  ),
  AdhanSound(
    id: 'adhan_istanbul',
    isFullAdhan: true,
    durationSeconds: 50,
    nameAr: 'أذان إسطنبول',
    nameEn: 'Istanbul adhan',
    attribution:
        '"Adhan in Istanbul" by Viceskeeni2, CC0 1.0, via '
        'Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Adhan_in_Istanbul.webm '
        '(audio extracted, levelled, re-encoded; iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_konya',
    isFullAdhan: true,
    durationSeconds: 58,
    nameAr: 'أذان قونية',
    nameEn: 'Konya adhan',
    attribution:
        '"Hminsec150 Konya" by Frans van der Vaart, CC BY 3.0, '
        'via Wikimedia Commons: '
        'https://commons.wikimedia.org/wiki/File:Hminsec150_Konya.webm '
        '(audio extracted and trimmed, levelled, re-encoded; '
        'iOS first 29s)',
  ),
  AdhanSound(
    id: 'adhan_isfahan',
    isFullAdhan: true,
    durationSeconds: 48,
    nameAr: 'أذان أصفهان',
    nameEn: 'Isfahan adhan',
    attribution:
        '"Tour guide recite Adhan in the Shah mosque in Isfahan, '
        'Iran" by 10EldarionElessar, CC BY 3.0, via Wikimedia '
        'Commons: https://commons.wikimedia.org/wiki/'
        'File:Tour_guide_recite_Adhan_in_the_Shah_mosque_in_Isfahan,_Iran.webm '
        '(audio extracted, levelled, re-encoded; iOS first 29s)',
  ),
];

/// Named voices shown first in the picker.
List<AdhanSound> get kAdhanVoices =>
    kAdhanSounds.where((s) => s.nameAr != null).toList();

AdhanSound? adhanSoundById(String? id) {
  if (id == null) return null;
  for (final s in kAdhanSounds) {
    if (s.id == id) return s;
  }
  return null;
}

/// User settings for Phase 8. Default (no selected adhan) is
/// sound only: each prayer's short call, never a full adhan
/// (Ahmed 2027-01-02); a full adhan plays only when the user
/// picks a named voice in the picker.
class AdhanSoundSettings {
  /// Selected at-time adhan id, or null for sound only (each
  /// prayer's short call, no adhan). When set, it is THE
  /// at-time sound for the five prayers; Sunrise keeps its
  /// short call — it is not a prayer.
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
  String get soundSignaturePart => 'snd=${soundId ?? 'sound-only'}';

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
