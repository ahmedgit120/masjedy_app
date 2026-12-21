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

  /// Legacy shim for old callers. Country-derived timezones were removed;
  /// this now returns the device timezone and must not be used to decide
  /// prayer times for a location — use [fromCoordinates].
  @Deprecated('Use fromCoordinates(lat, lng)')
  static String fromCountryCode(String code, {String defaultTimezone = 'UTC'}) {
    final device = TimezoneService.deviceTimezone;
    return device == 'UTC' ? defaultTimezone : device;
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

  /// Last-resort representative zone for a UTC offset (device fallback).
  static String fromOffsetMinutes(int offsetMinutes) {
    const table = <int, String>{
      -720: 'Etc/GMT+12',
      -660: 'Pacific/Pago_Pago',
      -600: 'Pacific/Honolulu',
      -570: 'Pacific/Marquesas',
      -540: 'America/Anchorage',
      -480: 'America/Los_Angeles',
      -420: 'America/Denver',
      -360: 'America/Chicago',
      -300: 'America/New_York',
      -240: 'America/Halifax',
      -210: 'America/St_Johns',
      -180: 'America/Sao_Paulo',
      -120: 'Atlantic/South_Georgia',
      -60: 'Atlantic/Azores',
      0: 'Europe/London',
      60: 'Europe/Paris',
      120: 'Africa/Cairo',
      180: 'Asia/Riyadh',
      210: 'Asia/Tehran',
      240: 'Asia/Dubai',
      270: 'Asia/Kabul',
      300: 'Asia/Karachi',
      330: 'Asia/Kolkata',
      345: 'Asia/Kathmandu',
      360: 'Asia/Dhaka',
      390: 'Asia/Yangon',
      420: 'Asia/Bangkok',
      480: 'Asia/Shanghai',
      525: 'Australia/Eucla',
      540: 'Asia/Tokyo',
      570: 'Australia/Darwin',
      600: 'Australia/Sydney',
      630: 'Australia/Lord_Howe',
      660: 'Pacific/Noumea',
      720: 'Pacific/Auckland',
      765: 'Pacific/Chatham',
      780: 'Pacific/Apia',
      840: 'Pacific/Kiritimati',
    };
    if (table.containsKey(offsetMinutes)) return table[offsetMinutes]!;
    final nearest = table.keys.reduce(
      (a, b) => (a - offsetMinutes).abs() <= (b - offsetMinutes).abs() ? a : b,
    );
    return table[nearest]!;
  }
}
