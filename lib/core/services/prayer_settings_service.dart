import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// User-controlled prayer calculation settings.
///
/// Everything here is stored on-device only. [methodId] == null means
/// "automatic": the default method for the resolved country is used.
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

  /// Every method id the app knows how to calculate. A persisted id
  /// outside this whitelist (corrupt or from a newer/older build) is
  /// treated as "automatic" instead of silently resolving to MWL
  /// while the cache key still claims the unknown id. Kept in sync
  /// with PrayerMethodMapper.options by test.
  static const knownMethodIds = <String>{
    'muslimWorldLeague',
    'egyptian',
    'ummAlQura',
    'kuwait',
    'qatar',
    'dubai',
    'gulfRegion',
    'karachi',
    'turkiye',
    'singapore',
    'indonesian',
    'northAmerica',
    'moonsightingCommittee',
    'france',
    'morocco',
    'algerian',
    'tunisia',
    'jordan',
    'tehran',
    'jafari',
    'russia',
    'portugal',
    'jakim',
    'bahrain',
    'oman',
  };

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
        if (v is num && v.isFinite && v.toInt() != 0) {
          adj[k] = v.toInt().clamp(-30, 30);
        }
      }
    }
    // Type-checked field by field: one corrupt field (wrong type,
    // unknown value) falls back on its own instead of discarding
    // every other valid setting with it.
    String pick(Object? v, List<String> allowed, String fallback) =>
        v is String && allowed.contains(v) ? v : fallback;
    final rawMethod = json['methodId'];
    return PrayerSettings(
      methodId: rawMethod is String && knownMethodIds.contains(rawMethod)
          ? rawMethod
          : null,
      madhab: pick(json['madhab'], const ['auto', 'shafi', 'hanafi'], 'auto'),
      highLatitudeRule: pick(json['highLatitudeRule'], const [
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

  /// Persists [settings]. The in-memory cache is updated only after
  /// the write succeeds; on failure the previous settings stay in
  /// effect and the error is rethrown so the caller can tell the
  /// user instead of believing the change was saved.
  static Future<void> save(PrayerSettings settings) async {
    final previous = _cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setString(prefsKey, jsonEncode(settings.toJson()));
      if (!ok) {
        throw StateError('Failed to persist prayer settings');
      }
      _cached = settings;
    } catch (_) {
      _cached = previous;
      rethrow;
    }
  }

  /// Forget the in-memory cache so the next [load] re-reads storage
  /// (or returns defaults after a wipe). Called by delete-my-data:
  /// clearing prefs alone left the old settings alive in-session.
  static void invalidateCache() => _cached = null;

  /// Test hook: forget the in-memory cache.
  static void resetCacheForTest() => invalidateCache();
}
