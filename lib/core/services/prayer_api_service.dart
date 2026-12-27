import 'package:mosques_app/core/exceptions/app_exceptions.dart';
import 'package:mosques_app/core/network/dio_helper.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';

import '../utils/timezone_resolver.dart';
import 'prayer_settings_service.dart';

/// Silent verification against the free Aladhan API (always on by
/// product decision; there is no settings toggle).
///
/// Local calculation is shown instantly (local-first) and is never
/// blocked by this call. A complete, validated API result may replace
/// the displayed times only through the repository's silent swap,
/// which also bounds how far it may differ from the local times.
/// Coordinates are rounded before sending and never logged.
class PrayerApiService {
  PrayerApiService._();

  static const _baseUrl = 'https://api.aladhan.com/v1/timings';

  /// Explicit calendar-date endpoint (DD-MM-YYYY) for [date]'s
  /// year/month/day. A Unix timestamp must NOT be used here: midnight
  /// UTC is still the previous evening west of UTC, so Aladhan would
  /// return the previous day's times for the Americas. The explicit
  /// date is unambiguous in every timezone.
  static String timingsEndpointFor(DateTime date) {
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    return '$_baseUrl/$d-$m-${date.year}';
  }

  /// Rounds a coordinate to 3 decimal places (~111 m) before it leaves
  /// the device: plenty for prayer times, far less revealing than a
  /// raw GPS fix.
  static double roundCoordinate(double value) =>
      (value * 1000).roundToDouble() / 1000;

  /// Aladhan `tune` offsets (Imsak,Fajr,Sunrise,Dhuhr,Asr,Maghrib,
  /// Sunset,Isha,Midnight) needed to align Aladhan with the local
  /// preset (its ihtiyat/method adjustments plus this app's
  /// ceil-display / floor-Sunrise rounding vs Aladhan's
  /// nearest-minute). Verified live 2026-12-23 for jakim and
  /// indonesian (docs/prayer-accuracy.md); Dubai method 16 already
  /// carries Dhuhr +3 and Maghrib +3 in its meta offsets, so those
  /// must NOT be repeated (double-counting); it lacks Sunrise -3
  /// and our custom Asr +1. Methods absent here are assumed to
  /// need no tune — that assumption is UNVERIFIED for jordan,
  /// algerian, tunisia, france, gulfRegion, qatar, kuwait, russia,
  /// tehran, jafari, ummAlQura and turkiye (their Aladhan meta
  /// offsets were not all recorded); the 10-minute swap bound and
  /// the never-swap-Asr rule limit the damage, see
  /// docs/prayer-accuracy.md.
  static const _tuneByMethodId = <String, String>{
    // Local preset Dhuhr +1, Aladhan offset 0.
    'muslimWorldLeague': '0,0,0,1,0,0,0,0,0',
    'egyptian': '0,0,0,1,0,0,0,0,0',
    'karachi': '0,0,0,1,0,0,0,0,0',
    'singapore': '0,0,0,1,0,0,0,0,0',
    'northAmerica': '0,0,0,1,0,0,0,0,0',
    // JAKIM via custom method 99 (18/18): local ihtiyat
    // Fajr+2/Dhuhr+2/Asr+1/Maghrib+1/Isha+1 plus rounding
    // alignment. Live KL 2026-12-23: raw API
    // 05:59/07:14/13:12/16:36/19:10/20:25 -> tuned
    // 06:01/07:13/13:15/16:38/19:12/20:27 = local display,
    // within 1 min of e-Solat WLY01 on every prayer.
    'jakim': '0,2,-1,3,2,2,0,2,0',
    // Kemenag ihtiyat +2 (Sunrise -2) on top of stock Dhuhr +1,
    // plus rounding alignment. Live Jakarta 2026-12-23: raw API
    // method 20 04:12/05:37/11:52/15:19/18:06/19:22 -> tuned
    // 04:14/05:34/11:55/15:21/18:09/19:25 = local display =
    // Kemenag-sourced official table.
    'indonesian': '0,2,-3,3,2,3,0,3,0',
    // Local Dhuhr +5 / Maghrib +3, Aladhan offsets 0.
    'moonsightingCommittee': '0,0,0,5,0,3,3,0,0',
    // Aladhan already carries Dhuhr/Maghrib +3; Sunrise/Asr missing.
    'dubai': '0,0,-3,0,1,0,0,0,0',
    // Qatar local Fajr-2/Dhuhr+1/Maghrib+2/Isha+2 vs Aladhan
    // method 10 raw nearest-minute (Doha Ramadan + QNA Dec).
    'qatar': '0,-1,0,1,0,2,2,2,0',
    // Bahrain custom 18/18 raw at user coords vs official
    // unified reference-point table (Fajr/Sunrise -1, Dhuhr/
    // Maghrib +1, Isha -1; BNA 2026-12-23 + Ramadan rebuild).
    'bahrain': '0,-1,-1,1,0,1,0,-1,0',
    // Oman ihtiyat Dhuhr/Asr/Maghrib +5 via custom 18/18.
    'oman': '0,0,0,5,5,5,5,0,0',
    // Aladhan already carries Dhuhr/Maghrib +5; Sunrise -3 missing.
    'morocco': '0,0,-3,0,0,0,0,0,0',
    // Aladhan carries Dhuhr +5 that the local preset does not.
    'portugal': '0,0,0,0,0,0,0,-2,0',
  };

  static String? tuneForMethodId(String methodId) => _tuneByMethodId[methodId];

  /// Shifts an "HH:mm" time by [minutes] (wrapping within the day).
  static String shiftHhMm(String value, int minutes) {
    final parts = value.split(':');
    final total =
        (int.parse(parts[0]) * 60 + int.parse(parts[1]) + minutes) % 1440;
    final h = (total ~/ 60).toString().padLeft(2, '0');
    final m = (total % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Cross-checks the response against what was requested, using
  /// whatever meta the API actually returned. A field that is absent
  /// (or in a form we do not recognise) is not held against the
  /// response; a field that is present and contradicts the request
  /// rejects the whole response via [FormatException].
  static void validateResponseMeta({
    required Map<String, dynamic> data,
    required DateTime expectedDate,
    required int expectedMethod,
    required bool hanafi,
    required String ianaTimezone,
  }) {
    // Date: data.date.gregorian.date is "DD-MM-YYYY".
    final dateNode = data['date'];
    if (dateNode is Map) {
      final gregorian = dateNode['gregorian'];
      if (gregorian is Map) {
        final raw = gregorian['date'];
        if (raw is String) {
          final parts = raw.split('-');
          final parsed = parts.length == 3
              ? (
                  int.tryParse(parts[0]),
                  int.tryParse(parts[1]),
                  int.tryParse(parts[2]),
                )
              : (null, null, null);
          if (parsed.$1 != null && parsed.$2 != null && parsed.$3 != null) {
            if (parsed.$1 != expectedDate.day ||
                parsed.$2 != expectedDate.month ||
                parsed.$3 != expectedDate.year) {
              throw const FormatException('Date mismatch in response meta');
            }
          }
        }
      }
    }

    final meta = data['meta'];
    if (meta is! Map) return;

    final metaTz = meta['timezone'];
    if (metaTz is String && metaTz.isNotEmpty && metaTz != ianaTimezone) {
      throw const FormatException('Timezone mismatch in response meta');
    }

    // Method: meta.method.id (number) when present.
    final method = meta['method'];
    final methodId = switch (method) {
      Map m => m['id'],
      num n => n,
      _ => null,
    };
    final methodNum = switch (methodId) {
      num n => n.toInt(),
      String s => int.tryParse(s),
      _ => null,
    };
    if (methodNum != null && methodNum != expectedMethod) {
      throw const FormatException('Method mismatch in response meta');
    }

    // School: 0 = Shafi/standard, 1 = Hanafi; the API has also been
    // seen returning the strings "STANDARD"/"HANAFI".
    final school = meta['school'];
    final schoolHanafi = switch (school) {
      num n => n.toInt() == 1 ? true : (n.toInt() == 0 ? false : null),
      String s => switch (s.trim().toUpperCase()) {
        'HANAFI' || '1' => true,
        'STANDARD' || 'SHAFI' || '0' => false,
        _ => null,
      },
      _ => null,
    };
    if (schoolHanafi != null && schoolHanafi != hanafi) {
      throw const FormatException('School mismatch in response meta');
    }
  }

  static Future<AladhanPrayerTimesModel> fetchPrayerTimes({
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    DateTime? date,
    PrayerSettings settings = const PrayerSettings(),
  }) async {
    final effectiveDate = date ?? TimezoneResolver.todayAt(ianaTimezone);
    final option = PrayerMethodMapper.resolve(countryCode, settings);
    final hanafi =
        PrayerMethodMapper.resolveMadhab(countryCode, settings).name ==
        'hanafi';

    // Aladhan latitudeAdjustmentMethod: 1 Middle, 2 OneSeventh, 3 AngleBased.
    final latAdj = switch (settings.highLatitudeRule) {
      'middle' => 1,
      'seventh' => 2,
      'twilight' => 3,
      _ => latitude.abs() > 48 ? 2 : 1,
    };

    try {
      final response = await DioHelper.getData(
        endpoint: timingsEndpointFor(effectiveDate),
        queryParameters: {
          'latitude': roundCoordinate(latitude),
          'longitude': roundCoordinate(longitude),
          'method': option.apiMethod,
          if (option.apiMethodSettings != null)
            'methodSettings': option.apiMethodSettings,
          'school': hanafi ? 1 : 0,
          'timezonestring': ianaTimezone,
          'latitudeAdjustmentMethod': latAdj,
          if (tuneForMethodId(option.id) != null)
            'tune': tuneForMethodId(option.id),
        },
      );

      final status = response.statusCode ?? 0;
      if (status != 200) {
        throw ApiException(
          message: 'Aladhan API returned status $status',
          statusCode: status,
          endpoint: 'aladhan.v1.timings',
        );
      }

      final payload = response.data;
      if (payload is! Map<String, dynamic>) {
        throw ApiException.invalidResponse(
          'aladhan.v1.timings',
          'Response is not a Map',
        );
      }
      final data = payload['data'];
      if (data is! Map<String, dynamic>) {
        throw ApiException.invalidResponse(
          'aladhan.v1.timings',
          "Missing or invalid 'data' field",
        );
      }
      final timings = data['timings'];
      if (timings is! Map<String, dynamic>) {
        throw ApiException.invalidResponse(
          'aladhan.v1.timings',
          "Missing or invalid 'timings' field",
        );
      }

      // Cross-check date/timezone/method/school against the request
      // whenever the response carries them; a response for another
      // day or method must not be trusted.
      validateResponseMeta(
        data: data,
        expectedDate: effectiveDate,
        expectedMethod: option.apiMethod,
        hanafi: hanafi,
        ianaTimezone: ianaTimezone,
      );

      // fromApiResponse strictly validates every prayer time and their
      // chronological order; anything incomplete throws FormatException.
      return AladhanPrayerTimesModel.fromApiResponse(
        latitude: latitude,
        longitude: longitude,
        altitude: 0, // sea-level convention; see docs/prayer-accuracy.md
        date: effectiveDate,
        ianaTimezone: ianaTimezone,
        countryCode: countryCode,
        methodName: option.name,
        methodId: option.id,
        settingsKey: settings.cacheKeyFragment,
        source: 'api-verification',
        timings: timings.map(
          (k, v) => MapEntry(
            k,
            // Aladhan method 22 forces Dhuhr +5 and ignores tune for
            // it (verified live 2026-12-23); the local preset has no
            // such adjustment, so remove it here.
            k == 'Dhuhr' && option.id == 'portugal'
                ? shiftHhMm(v.toString().substring(0, 5), -5)
                : v.toString(),
          ),
        ),
      );
    } on ApiException {
      rethrow;
    } on FormatException catch (e) {
      throw ApiException.invalidResponse('aladhan.v1.timings', e.message);
    } catch (e, st) {
      throw ApiException.fromDio('aladhan.v1.timings', e, st);
    }
  }
}
