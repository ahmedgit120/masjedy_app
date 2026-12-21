import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// User-controlled prayer calculation settings.
///
/// Everything here is stored on-device only. [methodId] == null means
/// "automatic": the official method for the resolved country is used.
/// [madhab] == 'auto' means the predominant madhab for the country.
class PrayerSettings {
  final String? methodId;
  final String madhab; // auto | shafi | hanafi
  final String highLatitudeRule; // auto | middle | seventh | twilight
  final Map<String, int> adjustments; // prayer key -> minutes
  final bool apiVerificationEnabled;

  const PrayerSettings({
    this.methodId,
    this.madhab = 'auto',
    this.highLatitudeRule = 'auto',
    this.adjustments = const {},
    this.apiVerificationEnabled = true,
  });

  static const prayerKeys = <String>[
    'fajr',
    'sunrise',
    'dhuhr',
    'asr',
    'maghrib',
    'isha',
  ];

  int adjustmentFor(String prayerKey) =>
      (adjustments[prayerKey] ?? 0).clamp(-30, 30);

  /// Stable fragment that must be part of every prayer-times cache key,
  /// so changing any setting invalidates previously cached times.
  String get cacheKeyFragment {
    final adj = prayerKeys.map((k) => '$k:${adjustmentFor(k)}').join(',');
    return 'm=${methodId ?? 'auto'}|madhab=$madhab|hlr=$highLatitudeRule'
        '|adj=$adj';
  }

  PrayerSettings copyWith({
    String? methodId,
    bool clearMethod = false,
    String? madhab,
    String? highLatitudeRule,
    Map<String, int>? adjustments,
    bool? apiVerificationEnabled,
  }) {
    return PrayerSettings(
      methodId: clearMethod ? null : (methodId ?? this.methodId),
      madhab: madhab ?? this.madhab,
      highLatitudeRule: highLatitudeRule ?? this.highLatitudeRule,
      adjustments: adjustments ?? this.adjustments,
      apiVerificationEnabled:
          apiVerificationEnabled ?? this.apiVerificationEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'methodId': methodId,
    'madhab': madhab,
    'highLatitudeRule': highLatitudeRule,
    'adjustments': adjustments,
    'apiVerificationEnabled': apiVerificationEnabled,
  };

  factory PrayerSettings.fromJson(Map<String, dynamic> json) {
    final rawAdj = json['adjustments'];
    final adj = <String, int>{};
    if (rawAdj is Map) {
      for (final k in prayerKeys) {
        final v = rawAdj[k];
        if (v is num && v.toInt() != 0) {
          adj[k] = v.toInt().clamp(-30, 30);
        }
      }
    }
    String pick(String? v, List<String> allowed, String fallback) =>
        v != null && allowed.contains(v) ? v : fallback;
    return PrayerSettings(
      methodId: json['methodId'] as String?,
      madhab: pick(json['madhab'] as String?, const [
        'auto',
        'shafi',
        'hanafi',
      ], 'auto'),
      highLatitudeRule: pick(json['highLatitudeRule'] as String?, const [
        'auto',
        'middle',
        'seventh',
        'twilight',
      ], 'auto'),
      adjustments: adj,
      // Always ON by product decision: any legacy saved value is ignored.
      apiVerificationEnabled: true,
    );
  }
}

class PrayerSettingsService {
  PrayerSettingsService._();

  static const prefsKey = 'prayer_settings_v1';
  static PrayerSettings? _cached;

  static Future<PrayerSettings> load({bool forceReload = false}) async {
    if (_cached != null && !forceReload) return _cached!;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) {
        return _cached = const PrayerSettings();
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return _cached = const PrayerSettings();
      }
      return _cached = PrayerSettings.fromJson(decoded);
    } catch (_) {
      // Corrupt settings must never break prayer times: fall back to auto.
      return _cached = const PrayerSettings();
    }
  }

  static Future<void> save(PrayerSettings settings) async {
    _cached = settings;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, jsonEncode(settings.toJson()));
  }
}
