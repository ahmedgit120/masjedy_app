import 'package:lat_lng_to_timezone/lat_lng_to_timezone.dart';
import 'package:timezone/timezone.dart' as tz;

import '../services/timezone_service.dart';

/// Timezone resolution for prayer locations.
///
/// The timezone always comes from the coordinates themselves (offline
/// polygon lookup) or, for the user's own GPS position, the device
/// timezone. It is NEVER derived from the country: multi-zone countries
/// (US, AU, ID, BR...) and border cities were silently wrong before.
class TimezoneResolver {
  TimezoneResolver._();

  static const ianaTimezonePrefsKey = 'cached_iana_timezone';

  /// IANA timezone for a coordinate pair, resolved fully offline.
  /// Falls back to the device timezone if the lookup ever fails.
  static String fromCoordinates(double latitude, double longitude) {
    try {
      final name = latLngToTimezoneString(latitude, longitude);
      // Validate against the tz database before trusting it.
      tz.getLocation(name);
      return name;
    } catch (_) {
      return TimezoneService.deviceTimezone;
    }
  }

  static DateTime utcToLocationLocal(DateTime utcTime, String ianaTimezone) {
    final location = tz.getLocation(ianaTimezone);
    return tz.TZDateTime.from(utcTime, location);
  }

  static tz.TZDateTime nowAt(String ianaTimezone) {
    final location = tz.getLocation(ianaTimezone);
    return tz.TZDateTime.now(location);
  }

  /// "Today" in the prayer location's timezone, as a UTC-midnight
  /// [DateTime] suitable for adhan_dart's PrayerTimes constructor.
  static DateTime todayAt(String ianaTimezone) {
    final locationNow = nowAt(ianaTimezone);
    return DateTime.utc(locationNow.year, locationNow.month, locationNow.day);
  }

  static bool isSameCalendarDay(DateTime date, String ianaTimezone) {
    final now = nowAt(ianaTimezone);
    return date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
  }

  /// Formats a UTC [DateTime] as HH:mm in [ianaTimezone], rounding UP to
  /// the next minute whenever there are leftover seconds, so a displayed
  /// or notified time never precedes the calculated instant.
  static String formatHhMm(DateTime? utcTime, String ianaTimezone) {
    if (utcTime == null) return '00:00';
    var local = utcToLocationLocal(utcTime, ianaTimezone);
    if (local.second > 0 || local.millisecond > 0) {
      local = local.add(
        Duration(seconds: 60 - local.second, milliseconds: -local.millisecond),
      );
    }
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

}
