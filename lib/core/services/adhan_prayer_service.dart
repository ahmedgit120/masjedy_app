import 'package:adhan_dart/adhan_dart.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';

import '../calendar/hijri_calendar.dart';
import '../utils/timezone_resolver.dart';
import 'prayer_settings_service.dart';

/// Result of a prayer time calculation with everything callers need to
/// display, cache and schedule it consistently.
class PrayerCalculationResult {
  final PrayerTimes prayerTimes;
  final String ianaTimezone;
  final String countryCode; // '' when unknown
  final String methodId;
  final String methodName;
  final bool timezoneIsFallback;

  const PrayerCalculationResult({
    required this.prayerTimes,
    required this.ianaTimezone,
    required this.countryCode,
    this.methodId = 'muslimWorldLeague',
    this.methodName = 'Muslim World League',
    this.timezoneIsFallback = false,
  });
}

/// Local-first prayer calculation. No network is ever required here:
/// the timezone comes from the coordinates, the method/madhab from the
/// country plus the user's settings, and the math runs on-device.
class AdhanPrayerService {
  AdhanPrayerService._();

  static const String defaultMethodName = 'Muslim World League';

  /// Hijri month for a Gregorian date from the app's single Hijri
  /// source (Umm al-Qura table, [HijriCalendar]) — the same source
  /// every calendar label uses, so the Ramadan Isha interval can
  /// never disagree with the displayed Hijri date. The user's manual
  /// display offset is deliberately NOT applied here: it relabels
  /// days, it never changes a calculated prayer time.
  ///
  /// Outside the published Umm al-Qura range (1356-1500 AH) this
  /// falls back to the arithmetic (tabular) calendar so extreme-date
  /// calculations still produce a month instead of crashing.
  static int hijriMonth(DateTime date) {
    final hijri = HijriCalendar.fromGregorian(date);
    if (hijri != null) return hijri.month;
    return _tabularHijriMonth(date);
  }

  static int _tabularHijriMonth(DateTime date) {
    // Julian day number (Fliegel-Van Flandern), then Kuwaiti algorithm.
    final a = (14 - date.month) ~/ 12;
    final y = date.year + 4800 - a;
    final m = date.month + 12 * a - 3;
    final jdn =
        date.day +
        ((153 * m + 2) ~/ 5) +
        365 * y +
        y ~/ 4 -
        y ~/ 100 +
        y ~/ 400 -
        32045;
    var l = jdn - 1948440 + 10632;
    final n = (l - 1) ~/ 10631;
    l = l - 10631 * n + 354;
    final j =
        ((10985 - l) ~/ 5316) * ((50 * l) ~/ 17719) +
        (l ~/ 5670) * ((43 * l) ~/ 15238);
    l =
        l -
        ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) -
        (j ~/ 16) * ((15238 * j) ~/ 43) +
        29;
    return (24 * l) ~/ 709; // 1..12, 9 = Ramadan
  }

  static bool isRamadan(DateTime date) => hijriMonth(date) == 9;

  /// Sync version: no network, no geocoding. Safe in background isolates.
  ///
  /// [countryCode] '' means unknown -> Muslim World League default.
  /// [ianaTimezone] defaults to the timezone of the coordinates
  /// themselves, never a country-derived zone.
  static PrayerCalculationResult calculatePrayerTimesSync({
    required double latitude,
    required double longitude,
    String countryCode = '',
    String? ianaTimezone,
    String? previousCachedZone,
    bool isManual = false,
    String? manualZone,
    DateTime? date,
    PrayerSettings settings = const PrayerSettings(),
  }) {
    final resolution = ianaTimezone != null
        ? null
        : TimezoneResolver.resolve(
            latitude: latitude,
            longitude: longitude,
            previousCachedZone: previousCachedZone,
            isManual: isManual,
            manualZone: manualZone,
          );
    final resolvedTimezone = ianaTimezone != null
        ? TimezoneResolver.canonicalZoneName(ianaTimezone)
        : resolution!.zone;
    final resolvedDate = date ?? TimezoneResolver.todayAt(resolvedTimezone);
    final option = PrayerMethodMapper.resolve(countryCode, settings);
    final params = PrayerMethodMapper.parametersFor(
      countryCode: countryCode,
      latitude: latitude,
      settings: settings,
      isRamadan: isRamadan(resolvedDate),
    );
    final prayerTimes = PrayerTimes(
      coordinates: Coordinates(latitude, longitude),
      date: resolvedDate,
      calculationParameters: params,
      precision: true,
    );
    // Reject a broken local result (polar edge cases, extreme
    // adjustments) instead of displaying/scheduling nonsense times.
    // Instants are compared, so a post-midnight Isha is naturally
    // after Maghrib here.
    final instants = [
      prayerTimes.fajr,
      prayerTimes.sunrise,
      prayerTimes.dhuhr,
      prayerTimes.asr,
      prayerTimes.maghrib,
      prayerTimes.isha,
    ];
    for (var i = 1; i < instants.length; i++) {
      if (!instants[i].isAfter(instants[i - 1])) {
        throw StateError(
          'Local prayer calculation produced non-chronological times',
        );
      }
    }
    return PrayerCalculationResult(
      prayerTimes: prayerTimes,
      ianaTimezone: resolvedTimezone,
      countryCode: countryCode.toUpperCase(),
      methodId: option.id,
      methodName: option.name,
      timezoneIsFallback: resolution?.isFallback ?? false,
    );
  }
}
