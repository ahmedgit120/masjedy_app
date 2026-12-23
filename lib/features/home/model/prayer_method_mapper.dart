import 'package:adhan_dart/adhan_dart.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';

/// One calculation method: local preset + the matching Aladhan API number,
/// so local and API-verification results can never silently diverge.
class PrayerMethodOption {
  final String id;
  final String name;
  final int apiMethod;
  final CalculationParameters Function() _preset;

  const PrayerMethodOption({
    required this.id,
    required this.name,
    required this.apiMethod,
    required CalculationParameters Function() preset,
  }) : _preset = preset;

  CalculationParameters parameters() => _preset();
}

class PrayerMethodMapper {
  PrayerMethodMapper._();

  /// Dubai custom override (Ahmed's decision, 2026-12-23): the stock
  /// adhan_dart Dubai preset (Fajr/Isha 18.2°, Sunrise −3, Dhuhr +3,
  /// Asr +3, Maghrib +3) with ONLY the Asr method adjustment changed
  /// +3 → +1. Angles and every other adjustment — Sunrise −3
  /// included — are kept exactly as the preset defines them. The
  /// stock Asr +3 put local Dubai Asr 4 minutes after Aladhan method
  /// 16 (whose offset is Asr 0; see
  /// docs/official-accuracy-2026-12-23.md) on both checked dates;
  /// +1 halves that local↔API gap without touching any other prayer.
  static CalculationParameters _dubaiParameters() {
    final params = CalculationMethodParameters.dubai();
    params.methodAdjustments[Prayer.asr] = 1;
    return params;
  }

  static final List<PrayerMethodOption> options = [
    PrayerMethodOption(
      id: 'muslimWorldLeague',
      name: 'Muslim World League',
      apiMethod: 3,
      preset: CalculationMethodParameters.muslimWorldLeague,
    ),
    PrayerMethodOption(
      id: 'egyptian',
      name: 'Egyptian General Authority',
      apiMethod: 5,
      preset: CalculationMethodParameters.egyptian,
    ),
    PrayerMethodOption(
      id: 'ummAlQura',
      name: 'Umm Al-Qura, Makkah',
      apiMethod: 4,
      preset: CalculationMethodParameters.ummAlQura,
    ),
    PrayerMethodOption(
      id: 'kuwait',
      name: 'Kuwait',
      apiMethod: 9,
      preset: CalculationMethodParameters.kuwait,
    ),
    PrayerMethodOption(
      id: 'qatar',
      name: 'Qatar',
      apiMethod: 10,
      preset: CalculationMethodParameters.qatar,
    ),
    PrayerMethodOption(
      id: 'dubai',
      name: 'Dubai (UAE)',
      apiMethod: 16,
      preset: _dubaiParameters,
    ),
    PrayerMethodOption(
      id: 'gulfRegion',
      name: 'Gulf Region',
      apiMethod: 8,
      preset: CalculationMethodParameters.gulfRegion,
    ),
    PrayerMethodOption(
      id: 'karachi',
      name: 'Univ. of Islamic Sciences, Karachi',
      apiMethod: 1,
      preset: CalculationMethodParameters.karachi,
    ),
    PrayerMethodOption(
      id: 'turkiye',
      name: 'Diyanet, Turkiye',
      apiMethod: 13,
      preset: CalculationMethodParameters.turkiye,
    ),
    PrayerMethodOption(
      id: 'singapore',
      name: 'Singapore / Malaysia',
      apiMethod: 11,
      preset: CalculationMethodParameters.singapore,
    ),
    PrayerMethodOption(
      id: 'indonesian',
      name: 'KEMENAG, Indonesia',
      apiMethod: 20,
      preset: CalculationMethodParameters.indonesian,
    ),
    PrayerMethodOption(
      id: 'northAmerica',
      name: 'ISNA, North America',
      apiMethod: 2,
      preset: CalculationMethodParameters.northAmerica,
    ),
    PrayerMethodOption(
      id: 'moonsightingCommittee',
      name: 'Moonsighting Committee',
      apiMethod: 15,
      preset: CalculationMethodParameters.moonsightingCommittee,
    ),
    PrayerMethodOption(
      id: 'france',
      name: 'UOIF, France',
      apiMethod: 12,
      preset: CalculationMethodParameters.france,
    ),
    PrayerMethodOption(
      id: 'morocco',
      name: 'Morocco',
      apiMethod: 21,
      preset: CalculationMethodParameters.morocco,
    ),
    PrayerMethodOption(
      id: 'algerian',
      name: 'Algeria',
      apiMethod: 19,
      preset: CalculationMethodParameters.algerian,
    ),
    PrayerMethodOption(
      id: 'tunisia',
      name: 'Tunisia',
      apiMethod: 18,
      preset: CalculationMethodParameters.tunisia,
    ),
    PrayerMethodOption(
      id: 'jordan',
      name: 'Jordan',
      apiMethod: 23,
      preset: CalculationMethodParameters.jordan,
    ),
    PrayerMethodOption(
      id: 'tehran',
      name: 'Tehran',
      apiMethod: 7,
      preset: CalculationMethodParameters.tehran,
    ),
    PrayerMethodOption(
      id: 'jafari',
      name: 'Shia Ithna-Ashari (Jafari)',
      apiMethod: 0,
      preset: CalculationMethodParameters.jafari,
    ),
    PrayerMethodOption(
      id: 'russia',
      name: 'Russia',
      apiMethod: 14,
      preset: CalculationMethodParameters.russia,
    ),
    PrayerMethodOption(
      id: 'portugal',
      name: 'Lisbon, Portugal',
      apiMethod: 22,
      preset: CalculationMethodParameters.portugal,
    ),
  ];

  static PrayerMethodOption byId(String? id) {
    for (final o in options) {
      if (o.id == id) return o;
    }
    return options.first; // Muslim World League
  }

  /// Official/default method per country. Unknown country -> MWL.
  static const Map<String, String> _countryMethod = {
    'EG': 'egyptian',
    'SA': 'ummAlQura',
    'YE': 'ummAlQura',
    'KW': 'kuwait',
    'QA': 'qatar',
    'AE': 'dubai',
    'BH': 'gulfRegion',
    'OM': 'gulfRegion',
    'JO': 'jordan',
    'PS': 'jordan',
    'PK': 'karachi',
    'IN': 'karachi',
    'BD': 'karachi',
    'AF': 'karachi',
    'LK': 'karachi',
    'NP': 'karachi',
    'TR': 'turkiye',
    'MY': 'singapore',
    'SG': 'singapore',
    'BN': 'singapore',
    'ID': 'indonesian',
    'US': 'northAmerica',
    'CA': 'northAmerica',
    'GB': 'moonsightingCommittee',
    'IE': 'moonsightingCommittee',
    'FR': 'france',
    'MA': 'morocco',
    'DZ': 'algerian',
    'TN': 'tunisia',
    'IR': 'tehran',
    'RU': 'russia',
    'PT': 'portugal',
  };

  /// Countries where the Hanafi Asr is the predominant/official practice.
  static const Set<String> _hanafiCountries = {
    'PK',
    'IN',
    'BD',
    'AF',
    'TR',
    'IQ',
    'SY',
    'JO',
    'LB',
    'UZ',
    'KZ',
    'KG',
    'TJ',
    'TM',
    'AZ',
    'AL',
    'XK',
    'BA',
    'RS',
    'ME',
    'MK',
    'BG',
  };

  static PrayerMethodOption optionForCountry(String code) =>
      byId(_countryMethod[code.toUpperCase()]);

  /// Explicit user override wins, otherwise the country's official method.
  static PrayerMethodOption resolve(String countryCode, PrayerSettings s) =>
      s.methodId != null ? byId(s.methodId) : optionForCountry(countryCode);

  static Madhab resolveMadhab(String countryCode, PrayerSettings s) {
    switch (s.madhab) {
      case 'hanafi':
        return Madhab.hanafi;
      case 'shafi':
        return Madhab.shafi;
      default:
        return _hanafiCountries.contains(countryCode.toUpperCase())
            ? Madhab.hanafi
            : Madhab.shafi;
    }
  }

  static HighLatitudeRule resolveHighLatitudeRule(
    double latitude,
    PrayerSettings s,
  ) {
    switch (s.highLatitudeRule) {
      case 'middle':
        return HighLatitudeRule.middleOfTheNight;
      case 'seventh':
        return HighLatitudeRule.seventhOfTheNight;
      case 'twilight':
        return HighLatitudeRule.twilightAngle;
      default:
        // Same guidance as adhan's recommended(): seventh above 48 degrees.
        return latitude.abs() > 48
            ? HighLatitudeRule.seventhOfTheNight
            : HighLatitudeRule.middleOfTheNight;
    }
  }

  /// Fully configured parameters. [isRamadan] only affects Umm Al-Qura:
  /// Isha is Maghrib + 120 minutes in Ramadan instead of +90.
  static CalculationParameters parametersFor({
    required String countryCode,
    required double latitude,
    required PrayerSettings settings,
    bool isRamadan = false,
  }) {
    final option = resolve(countryCode, settings);
    final params = option.parameters();
    // Inside the polar circle sunrise/sunset may not occur for weeks;
    // without a resolution strategy adhan_dart returns invalid times.
    // AqrabBalad (nearest latitude where the sun rises/sets) keeps
    // the actual date and season. No effect outside polar regions.
    params.polarCircleResolution = PolarCircleResolution.aqrabBalad;
    params.madhab = resolveMadhab(countryCode, settings);
    params.highLatitudeRule = resolveHighLatitudeRule(latitude, settings);
    if (option.id == 'ummAlQura' && isRamadan) {
      params.ishaInterval = 120;
    }
    const prayerByKey = <String, Prayer>{
      'fajr': Prayer.fajr,
      'sunrise': Prayer.sunrise,
      'dhuhr': Prayer.dhuhr,
      'asr': Prayer.asr,
      'maghrib': Prayer.maghrib,
      'isha': Prayer.isha,
    };
    prayerByKey.forEach((key, prayer) {
      final adj = settings.adjustmentFor(key);
      if (adj != 0) params.adjustments[prayer] = adj;
    });
    return params;
  }

  // Backwards-compatible helpers (existing callers).

  /// Aladhan method number matching the local preset for [code].
  /// Default is 3 (Muslim World League); previously this wrongly returned
  /// 2 (ISNA) under an MWL label, making times jump when the API failed.
  static int apiMethodForCountry(String code, {PrayerSettings? settings}) =>
      settings != null
      ? resolve(code, settings).apiMethod
      : optionForCountry(code).apiMethod;

  static String methodNameForCountry(String code, {PrayerSettings? settings}) =>
      settings != null
      ? resolve(code, settings).name
      : optionForCountry(code).name;
}
