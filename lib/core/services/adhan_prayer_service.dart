import 'package:adhan_dart/adhan_dart.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';

import '../calendar/hijri_calendar.dart';
import '../utils/timezone_resolver.dart';
import 'asr_correction.dart';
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
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      throw ArgumentError('Invalid coordinates: $latitude, $longitude');
    }
    // The requested local calendar date at the prayer place. The
    // Ramadan flag is decided from THIS date even when the solar
    // date fed to adhan_dart has to shift (date-line zones below).
    final requested = date ?? TimezoneResolver.todayAt(resolvedTimezone);
    final requestedDate = DateTime.utc(
      requested.year,
      requested.month,
      requested.day,
    );
    final option = PrayerMethodMapper.resolve(countryCode, settings);
    final params = PrayerMethodMapper.parametersFor(
      countryCode: countryCode,
      latitude: latitude,
      settings: settings,
      isRamadan: isRamadan(requestedDate),
    );

    PrayerTimes calculateAt(double lat, double lng, DateTime solarDate) {
      final times = PrayerTimes(
        coordinates: Coordinates(lat, lng),
        date: solarDate,
        calculationParameters: params,
        precision: true,
      );
      _correctAsr(times, params, lat, lng);
      // AqrabBalad boundary days can invert the seventh-of-night
      // caps (Fajr after Sunrise, Isha before Maghrib at 68°N) or
      // jump Maghrib before Dhuhr entirely (75°N, polar-day end).
      // At high latitude these are estimation discontinuities, not
      // user error: repair them instead of throwing the day away.
      // Below 48° an inversion means extreme user adjustments and
      // still throws below.
      if (latitude.abs() > 48) {
        if (times.fajr.isAfter(times.sunrise) &&
            times.fajr.difference(times.sunrise) <=
                const Duration(minutes: 60)) {
          times.fajr = times.sunrise.subtract(const Duration(minutes: 1));
        }
        if (!times.maghrib.isAfter(times.dhuhr) &&
            times.sunrise.isBefore(times.dhuhr)) {
          // Symmetric estimated sunset around transit.
          times.maghrib = times.dhuhr.add(
            times.dhuhr.difference(times.sunrise),
          );
          if (!times.asr.isAfter(times.dhuhr) ||
              !times.asr.isBefore(times.maghrib)) {
            times.asr = times.dhuhr.add(
              Duration(
                microseconds:
                    times.maghrib.difference(times.dhuhr).inMicroseconds ~/ 2,
              ),
            );
          }
        }
        if (times.isha.isBefore(times.maghrib) &&
            times.maghrib.difference(times.isha) <=
                const Duration(minutes: 60)) {
          times.isha = times.maghrib.add(const Duration(minutes: 1));
        } else if (!times.isha.isAfter(times.maghrib)) {
          // Mirror the morning twilight duration after Maghrib.
          final twilight = times.sunrise.difference(times.fajr);
          times.isha = times.maghrib.add(
            twilight > const Duration(minutes: 1)
                ? twilight
                : const Duration(minutes: 1),
          );
        }
      }
      return times;
    }

    PrayerTimes calculate(DateTime solarDate) {
      // Bahrain's official table is one unified national table:
      // Fajr/Sunrise from the far east (Dilmunia Island) so imsak
      // is never late anywhere in the kingdom, Dhuhr/Asr/Maghrib/
      // Isha from the far west (Salman City) so iftar is never
      // early (Supreme Council / Zubarah methodology). Only for
      // Bahrain itself; an explicit Bahrain-method choice abroad
      // keeps the user's own coordinates.
      if (option.id == 'bahrain' && countryCode.toUpperCase() == 'BH') {
        final east = calculateAt(26.27, 50.68, solarDate);
        final west = calculateAt(26.22, 50.44, solarDate);
        west.fajr = east.fajr;
        west.sunrise = east.sunrise;
        return west;
      }
      return calculateAt(latitude, longitude, solarDate);
    }

    var prayerTimes = calculate(requestedDate);
    // Date-line normalisation: adhan_dart computes solar events as
    // UTC instants on the given date from longitude. Where the zone
    // is far ahead of the longitude (Apia +13 at lng −171.75,
    // Kiritimati +14, Chatham +13:45, western Chukotka +12) every
    // instant lands on the FOLLOWING local day — the HH:mm strings
    // look right but today's notifications would never fire. Shift
    // the solar date so Dhuhr's local calendar date is the
    // requested date (Fajr/Maghrib/Isha may still legitimately
    // fall on neighbouring dates at high latitude).
    final dhuhrLocal = TimezoneResolver.utcToLocationLocal(
      prayerTimes.dhuhr,
      resolvedTimezone,
    );
    final dayShift = DateTime.utc(
      dhuhrLocal.year,
      dhuhrLocal.month,
      dhuhrLocal.day,
    ).difference(requestedDate).inDays;
    if (dayShift != 0) {
      prayerTimes = calculate(requestedDate.subtract(Duration(days: dayShift)));
    }
    // Reject a broken local result (extreme adjustments) instead of
    // displaying/scheduling nonsense times. Instants are compared,
    // so a post-midnight Isha is naturally after Maghrib here.
    // Polar-winter Asr degeneracy is handled in _correctAsr, so a
    // throw here means a genuinely unusable day.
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

  /// Replaces adhan_dart's Asr with the exact shadow solution
  /// (see asr_correction.dart), preserving the method + user Asr
  /// adjustments exactly. Skipped in polar day/night, where the
  /// AqrabBalad-estimated Asr stands — unless that estimate is
  /// degenerate (outside (Dhuhr, Maghrib), which in polar winter
  /// happens for weeks: Tromsø 44 days in 2026), in which case Asr
  /// is estimated as the midpoint of Dhuhr→Maghrib instead of
  /// throwing the whole day away. The midpoint is an estimation
  /// convention for a sun that never casts the shadow, chosen
  /// because it always lands inside the window and moves smoothly
  /// with the estimated Dhuhr/Maghrib.
  static void _correctAsr(
    PrayerTimes times,
    CalculationParameters params,
    double latitude,
    double longitude,
  ) {
    int adjustment(Prayer p) =>
        (params.adjustments[p] ?? 0) + (params.methodAdjustments[p] ?? 0);
    final exact = exactAsrUtc(
      latitude: latitude,
      longitude: longitude,
      // Unadjusted transit approximation for the solver window.
      approxTransitUtc: times.dhuhr.subtract(
        Duration(minutes: adjustment(Prayer.dhuhr)),
      ),
      shadowFactor: params.madhab == Madhab.hanafi ? 2 : 1,
    );
    if (exact != null) {
      final corrected = exact.add(Duration(minutes: adjustment(Prayer.asr)));
      if (corrected.isAfter(times.dhuhr) && corrected.isBefore(times.maghrib)) {
        times.asr = corrected;
        return;
      }
      // The exact Asr landed outside (Dhuhr, Maghrib): near the
      // polar circle in winter the noon sun is a fraction of a
      // degree high, the shadow Asr is ~1 minute after transit,
      // and even the preset Dhuhr +1 adjustment puts adjusted
      // Dhuhr after it (Kiruna/Rovaniemi, Dec 2026). Fall through
      // to the midpoint estimate below rather than throwing the
      // whole day away; on such degenerate days the estimate also
      // overrides an extreme user Asr adjustment, by design.
    }
    // Polar day/night (exact == null): keep the AqrabBalad Asr
    // when it is usable; estimate the midpoint only when the
    // resulting Asr is degenerate.
    if (!times.asr.isAfter(times.dhuhr) || !times.asr.isBefore(times.maghrib)) {
      if (times.maghrib.isAfter(times.dhuhr)) {
        times.asr = times.dhuhr.add(
          Duration(
            microseconds:
                times.maghrib.difference(times.dhuhr).inMicroseconds ~/ 2,
          ),
        );
      }
    }
  }
}
