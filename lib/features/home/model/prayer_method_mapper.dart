import 'package:adhan_dart/adhan_dart.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';

/// One calculation method: local preset + the matching Aladhan API number,
/// so local and API-verification results can never silently diverge.
class PrayerMethodOption {
  final String id;
  final String name;
  final int apiMethod;

  /// Aladhan `methodSettings` (FajrAngle,Maghrib,IshaAngle) sent
  /// with method 99 (custom) when Aladhan's named method does not
  /// reproduce the local/official preset. Only JAKIM needs this:
  /// Aladhan method 17 is Fajr 20°/Isha 18°, while JAKIM e-Solat
  /// uses 18°/18° (verified live 2026-12-23, see
  /// docs/prayer-accuracy.md), an 11-minute Fajr difference no
  /// `tune` should paper over.
  final String? apiMethodSettings;
  final CalculationParameters Function() _preset;

  const PrayerMethodOption({
    required this.id,
    required this.name,
    required this.apiMethod,
    this.apiMethodSettings,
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

  /// True JAKIM preset (Malaysia): Fajr/Isha 18°/18° with ihtiyat
  /// offsets. The Singapore preset (20°/18°) previously used for MY
  /// put Kuala Lumpur Fajr 11 minutes before the official JAKIM
  /// e-Solat table. Against e-Solat zone WLY01, 2026-12-23
  /// (06:02/07:13/13:15/16:38/19:12/20:27) this preset displays
  /// 06:01/07:13/13:15/16:38/19:12/20:27 — within 1 minute on
  /// every prayer (Sunrise floored, the rest ceiled).
  static CalculationParameters _jakimParameters() {
    final params = CalculationParameters(
      method: CalculationMethod.other,
      fajrAngle: 18,
      ishaAngle: 18,
    );
    params.methodAdjustments = {
      Prayer.fajr: 2,
      Prayer.dhuhr: 2,
      Prayer.asr: 1,
      Prayer.maghrib: 1,
      Prayer.isha: 1,
    };
    return params;
  }

  /// Kemenag preset with ihtiyat: the stock adhan_dart Indonesian
  /// preset (20°/18°, Dhuhr +1) ran a uniform −2 min (Sunrise +3)
  /// against the Kemenag-sourced Jakarta table, the signature of
  /// the missing 2-minute ihtiyat. Adding +2 to every prayer start
  /// (total Dhuhr +3 incl. the stock +1) and −2 to Sunrise (the
  /// end of Fajr, floored on display) reproduces Jakarta
  /// 2026-12-23 exactly: 04:14/05:34/11:55/15:21/18:09/19:25.
  static CalculationParameters _indonesianParameters() {
    final params = CalculationMethodParameters.indonesian();
    params.methodAdjustments = {
      Prayer.fajr: 2,
      Prayer.sunrise: -2,
      Prayer.dhuhr: 3,
      Prayer.asr: 2,
      Prayer.maghrib: 2,
      Prayer.isha: 2,
    };
    return params;
  }

  /// Qatar Calendar House / Awqaf alignment (2026-12-23):
  /// Fajr 18°, Isha Maghrib+90 all year, with the published
  /// table's ihtiyat/rounding reproduced as Fajr -2, Dhuhr +1,
  /// Maghrib/Isha +2 under this app's ceil display. Verified:
  /// Doha 2026-02-18 04:49/11:49/15:04/17:32/19:02 and
  /// 2026-03-19 04:22/17:47 (Ramadan table), and QNA's official
  /// 2026-12-23 infographic 04:53/06:16/11:34/14:31/16:52/18:22
  /// (local display matches every prayer; Sunrise floored 06:15).
  /// The stock 18°/90 with no ihtiyat put Ramadan iftar at
  /// 17:29-17:30, 2-3 min before the published table.
  static CalculationParameters _qatarParameters() {
    final params = CalculationParameters(
      method: CalculationMethod.other,
      fajrAngle: 18,
      ishaAngle: 0,
      ishaInterval: 90,
    );
    params.methodAdjustments = {
      Prayer.fajr: -2,
      Prayer.dhuhr: 1,
      Prayer.maghrib: 2,
      Prayer.isha: 2,
    };
    return params;
  }

  /// Bahrain official calendar (Supreme Council for Islamic
  /// Affairs, Zubarah/Bahrain methodology since 1443 AH):
  /// Fajr AND Isha at 18° below the horizon — explicitly NOT
  /// the old conventional Maghrib+90 (ministry statement
  /// 2021-07-31), and not Gulf 19.5° or Umm al-Qura 18.5°/90.
  /// BNA's official 2026-12-23 table (04:58/06:21/11:38/14:32/
  /// 16:52/18:13, Isha = Maghrib+81) proves it. The national
  /// table is unified from two reference points (Fajr/Sunrise
  /// far east, the rest far west; see AdhanPrayerService), and
  /// its rounding is reproduced under ceil display by
  /// Fajr -1 / Asr -1 / Isha -2. Ramadan Isha stays 18°
  /// (~Maghrib+75 at the equinox), never +90/+120.
  static CalculationParameters _bahrainParameters() {
    final params = CalculationParameters(
      method: CalculationMethod.other,
      fajrAngle: 18,
      ishaAngle: 18,
    );
    params.methodAdjustments = {
      Prayer.fajr: -1,
      Prayer.asr: -1,
      Prayer.isha: -2,
    };
    return params;
  }

  /// Oman Ministry of Endowments: Fajr/Isha 18°/18° with
  /// Dhuhr/Asr/Maghrib +5 ihtiyat. Gulf Region 19.5°/90 put
  /// Muscat Ramadan Fajr ~6 min early and Maghrib 5 min early
  /// vs the ministry table (2026-02-19 official
  /// 05:21/06:37/12:26/15:43/18:09/19:20). This preset
  /// reproduces that day within 1 min on every prayer.
  static CalculationParameters _omanParameters() {
    final params = CalculationParameters(
      method: CalculationMethod.other,
      fajrAngle: 18,
      ishaAngle: 18,
    );
    params.methodAdjustments = {
      Prayer.dhuhr: 5,
      Prayer.asr: 5,
      Prayer.maghrib: 5,
    };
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
      preset: _qatarParameters,
    ),
    PrayerMethodOption(
      id: 'bahrain',
      name: 'Bahrain',
      // Custom 18/18 (no Aladhan Bahrain method; Umm al-Qura
      // +90/+120 would corrupt Isha by 9-30 min).
      apiMethod: 99,
      apiMethodSettings: '18,0,18',
      preset: _bahrainParameters,
    ),
    PrayerMethodOption(
      id: 'oman',
      name: 'Oman',
      // Custom 18/18 (no Aladhan Oman method); tune adds +5s.
      apiMethod: 99,
      apiMethodSettings: '18,0,18',
      preset: _omanParameters,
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
      name: 'Singapore (MUIS)',
      apiMethod: 11,
      preset: CalculationMethodParameters.singapore,
    ),
    PrayerMethodOption(
      id: 'jakim',
      name: 'JAKIM, Malaysia',
      // NOT Aladhan 17 (Fajr 20°, ≠ e-Solat); custom 99 at 18/18.
      // Maghrib setting is 0 (minutes after sunset), not null:
      // Aladhan returns Maghrib≈midnight for '18,null,18' when a
      // latitudeAdjustmentMethod is also sent (verified live).
      apiMethod: 99,
      apiMethodSettings: '18,0,18',
      preset: _jakimParameters,
    ),
    PrayerMethodOption(
      id: 'indonesian',
      name: 'KEMENAG, Indonesia',
      apiMethod: 20,
      preset: _indonesianParameters,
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

  /// Default method per country. Honesty note (2026-12-23 audit):
  /// only some of these are verified against the authority's own
  /// published table (TR/Diyanet, MY/JAKIM e-Solat, SA/Umm al-Qura
  /// directly; EG/KW/AE/MA/ID via attributed republications). The
  /// rest are the named authority's standard preset or a regional
  /// default, NOT a verified official table — see
  /// docs/prayer-accuracy.md for the per-country status. The UI
  /// therefore says "Automatic by country", never "official".
  /// Unmapped countries get Muslim World League (18°/17°).
  static const Map<String, String> _countryMethod = {
    'EG': 'egyptian',
    'SA': 'ummAlQura',
    // YE: regional default, unverified — also inherits the Umm
    // al-Qura Ramadan Isha +120. Flagged in docs/prayer-accuracy.md.
    'YE': 'ummAlQura',
    'KW': 'kuwait',
    'QA': 'qatar',
    'AE': 'dubai',
    'BH': 'bahrain',
    'OM': 'oman',
    'JO': 'jordan',
    // PS: Jordan preset incl. Maghrib +5, unverified.
    'PS': 'jordan',
    'PK': 'karachi',
    'IN': 'karachi',
    'BD': 'karachi',
    'AF': 'karachi',
    'LK': 'karachi',
    'NP': 'karachi',
    // Central Asia: Hanafi-majority, Karachi angles (18°/18°) are
    // the regional convention; no verified official table.
    'UZ': 'karachi',
    'KZ': 'karachi',
    'KG': 'karachi',
    'TJ': 'karachi',
    'TM': 'karachi',
    'MM': 'karachi',
    'TR': 'turkiye',
    // Balkans stay on MWL (see intentionalMwlCountries): practice
    // is Diyanet-influenced, but the Turkiye preset's ihtiyat
    // adjustments are Turkey's own and unverified for the Balkans.
    'MY': 'jakim',
    'SG': 'singapore',
    // BN: Singapore preset (20°/18°) kept per product decision;
    // Brunei's own table was not verified in the 2026-12-23 audit.
    'BN': 'singapore',
    'ID': 'indonesian',
    'US': 'northAmerica',
    'CA': 'northAmerica',
    // GB/IE: Moonsighting Committee is a product choice, not "the"
    // UK/Irish official method (none exists nationally).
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

  /// Countries deliberately left on the MWL default: either MWL
  /// angles are the common convention there or no preset in the app
  /// is a defensible match for the local authority (e.g. IQ/AZ are
  /// Shia-majority — Jafari is available as a manual override, but
  /// imposing it country-wide on large Sunni populations would be
  /// its own error). Pinned by test so a mapping change is a
  /// deliberate diff. Any other unmapped country also gets MWL.
  static const Set<String> intentionalMwlCountries = {
    'IQ',
    'SY',
    'LB',
    'LY',
    'SD',
    'MR',
    'ML',
    'NE',
    'NG',
    'SN',
    'SO',
    'DJ',
    'ET',
    'AZ',
    'MV',
    'TH',
    'PH',
    'AU',
    'DE',
    'NL',
    'ES',
    'SE',
    'NO',
    'DK',
    'FI',
    'GR',
    'CY',
    'GE',
    'CN',
    'MN',
    'UA',
    'IS',
    'NZ',
    'ZA',
    'KE',
    'TZ',
    'GH',
    'CM',
    'CI',
    'BF',
    'BA',
    'AL',
    'XK',
    'MK',
    'ME',
    'RS',
    'BG',
  };

  /// True when [code] has an explicit entry in [_countryMethod]
  /// (as opposed to the MWL fallback).
  static bool isCountryMapped(String code) =>
      _countryMethod.containsKey(code.toUpperCase());

  /// Countries where the Hanafi (second) Asr is the predominant
  /// practice. Deliberately NOT here:
  /// - TR: Turkey is Hanafi-majority, but Diyanet's official
  ///   calendar publishes the FIRST (Shafi) Asr — auto-Hanafi put
  ///   Istanbul Asr +38 min vs Diyanet (2026-12-23). Auto follows
  ///   the official calendar; Hanafi remains a user override.
  /// - AZ/IQ: Shia-majority, shadow factor 1.
  /// - PS: Shafi practice (JO is Hanafi with the same preset).
  static const Set<String> _hanafiCountries = {
    'PK',
    'IN',
    'BD',
    'AF',
    'NP',
    'MM',
    'CN',
    'MN',
    'UA',
    'RU',
    'SY',
    'JO',
    'LB',
    'UZ',
    'KZ',
    'KG',
    'TJ',
    'TM',
    'AL',
    'XK',
    'BA',
    'RS',
    'ME',
    'MK',
    'BG',
  };

  /// Exposed for tests/documentation: the auto-madhab table.
  static bool isHanafiAutoCountry(String code) =>
      _hanafiCountries.contains(code.toUpperCase());

  static PrayerMethodOption optionForCountry(String code) =>
      byId(_countryMethod[code.toUpperCase()]);

  /// Explicit user override wins, otherwise the country's default method
  /// (see _countryMethod honesty note).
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
