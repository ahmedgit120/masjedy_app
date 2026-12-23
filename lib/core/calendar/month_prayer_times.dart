import '../services/adhan_prayer_service.dart';
import '../../features/home/model/prayer_method_mapper.dart';
import '../services/prayer_settings_service.dart';
import '../utils/timezone_resolver.dart';
import 'hijri_calendar.dart';

/// One immutable snapshot of everything a month table is calculated
/// from: the user's current prayer location + calculation settings,
/// captured once. The month service below is pure — no network, no
/// geocoding, no GPS, no writes — so a whole month is consistent with
/// a single context even if the user travels mid-render.
///
/// Coordinates live only inside this in-memory snapshot: they are
/// never put in a route, a share image/PDF, or a file name.
class PrayerLocationSnapshot {
  final double latitude;
  final double longitude;
  final String countryCode; // '' when unknown
  final String ianaTimezone;
  final String? cityNameEn;
  final String? cityNameAr;
  final String? countryNameEn;
  final String? countryNameAr;
  final bool isManual;
  final bool timezoneIsFallback;
  final PrayerSettings settings;

  const PrayerLocationSnapshot({
    required this.latitude,
    required this.longitude,
    required this.countryCode,
    required this.ianaTimezone,
    this.cityNameEn,
    this.cityNameAr,
    this.countryNameEn,
    this.countryNameAr,
    this.isManual = false,
    this.timezoneIsFallback = false,
    this.settings = const PrayerSettings(),
  });

  /// Identifies the exact context a table was built from. If the
  /// reloaded context's key differs (location or settings changed),
  /// the table must be rebuilt instead of silently going stale.
  String get contextKey =>
      '${latitude.toStringAsFixed(4)},${longitude.toStringAsFixed(4)}'
      '|$countryCode|$ianaTimezone|${settings.cacheKeyFragment}'
      '|fallback=$timezoneIsFallback';

  String? cityLabel({required bool arabic}) {
    // Names belong to a manually picked city only; a GPS snapshot
    // must never label/share a stale manual name. A fallback-zone
    // snapshot must never pair the city name with that zone either:
    // the snapshot does not prove the zone is the city's own.
    if (!isManual || timezoneIsFallback) return null;
    final city = arabic ? (cityNameAr ?? cityNameEn) : cityNameEn;
    final country = arabic ? (countryNameAr ?? countryNameEn) : countryNameEn;
    if (city != null && country != null) {
      return arabic ? '$city، $country' : '$city, $country';
    }
    return city ?? country;
  }
}

/// One row of a month table. [times] is null when that single day
/// could not be calculated (polar edge cases, extreme adjustments):
/// one bad day renders as placeholders, it never drops the month.
class MonthDayTimes {
  /// The Gregorian day the times were calculated for (UTC midnight).
  /// The Hijri offset never moves this.
  final DateTime gregorianDay;

  /// Hijri label of [gregorianDay] under the user's display offset.
  final HijriDateValue? hijriLabel;

  /// fajr, sunrise, dhuhr, asr, maghrib, isha as HH:mm in the prayer
  /// location's timezone, rounded exactly like the home screen
  /// (ceil, except Sunrise floored as the end of Fajr).
  final List<String>? times;

  final bool isToday;

  const MonthDayTimes({
    required this.gregorianDay,
    required this.hijriLabel,
    required this.times,
    required this.isToday,
  });
}

class MonthPrayerTable {
  final List<MonthDayTimes> days;
  final String methodName;
  final String contextKey;

  /// True when the snapshot's zone is a fallback, not resolved
  /// from the place's coordinates: UI must label the table and
  /// must not share/export it as the place's times.
  final bool timezoneIsFallback;

  const MonthPrayerTable({
    required this.days,
    required this.methodName,
    required this.contextKey,
    this.timezoneIsFallback = false,
  });
}

/// Pure local month calculation on top of the same engine, method,
/// madhab, adjustments and timezone the home screen uses. This is a
/// LOCAL calculation: the home screen may silently replace today's
/// times with a verified API response, so the UI labels the table as
/// locally calculated rather than promising it matches home to the
/// minute after such a replacement.
class MonthPrayerTimesService {
  MonthPrayerTimesService._();

  static MonthPrayerTable build({
    required PrayerLocationSnapshot snapshot,
    required List<DateTime> gregorianDays,
    required int hijriOffset,
    required DateTime todayAtLocation,
  }) {
    final today = DateTime.utc(
      todayAtLocation.year,
      todayAtLocation.month,
      todayAtLocation.day,
    );
    // Name the method the settings/country actually resolve to,
    // even if every day fails to calculate (polar edge cases):
    // defaulting to MWL here would mislabel e.g. an Egyptian user's
    // all-placeholder month.
    var methodName = PrayerMethodMapper.resolve(
      snapshot.countryCode,
      snapshot.settings,
    ).name;
    final days = <MonthDayTimes>[];
    for (final rawDay in gregorianDays) {
      final day = DateTime.utc(rawDay.year, rawDay.month, rawDay.day);
      List<String>? times;
      try {
        final result = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: snapshot.latitude,
          longitude: snapshot.longitude,
          countryCode: snapshot.countryCode,
          ianaTimezone: snapshot.ianaTimezone,
          date: day,
          settings: snapshot.settings,
        );
        methodName = result.methodName;
        final tzName = result.ianaTimezone;
        final pt = result.prayerTimes;
        final fajrHhMm = TimezoneResolver.formatHhMm(pt.fajr, tzName);
        var sunriseHhMm = TimezoneResolver.formatHhMm(
          pt.sunrise,
          tzName,
          floor: true,
        );
        // Polar seconds-apart Fajr/Sunrise: never display Sunrise
        // before Fajr (see home_model.dart).
        int mins(String t) =>
            int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3, 5));
        if (mins(sunriseHhMm) < mins(fajrHhMm) &&
            mins(fajrHhMm) - mins(sunriseHhMm) <= 1) {
          sunriseHhMm = fajrHhMm;
        }
        times = [
          fajrHhMm,
          sunriseHhMm,
          TimezoneResolver.formatHhMm(pt.dhuhr, tzName),
          TimezoneResolver.formatHhMm(pt.asr, tzName),
          TimezoneResolver.formatHhMm(pt.maghrib, tzName),
          TimezoneResolver.formatHhMm(pt.isha, tzName),
        ];
      } catch (_) {
        times = null; // one invalid day must not sink the month
      }
      days.add(
        MonthDayTimes(
          gregorianDay: day,
          hijriLabel: HijriCalendar.fromGregorian(day, offset: hijriOffset),
          times: times,
          isToday: day == today,
        ),
      );
    }
    return MonthPrayerTable(
      days: days,
      methodName: methodName,
      contextKey: snapshot.contextKey,
      timezoneIsFallback: snapshot.timezoneIsFallback,
    );
  }
}
