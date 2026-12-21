import 'package:mosques_app/core/exceptions/app_exceptions.dart';
import 'package:mosques_app/core/network/dio_helper.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_method_mapper.dart';

import '../utils/timezone_resolver.dart';
import 'prayer_settings_service.dart';

/// Optional, silent verification against the free Aladhan API.
///
/// Local calculation is the source of truth (local-first). This service
/// is only called while API verification is enabled (on by default) in
/// prayer settings, and its result never blocks or replaces the local
/// times only through the repository's validated silent swap.
/// Coordinates are never logged.
class PrayerApiService {
  PrayerApiService._();

  static const _baseUrl = 'https://api.aladhan.com/v1/timings';

  static Future<AladhanPrayerTimesModel> fetchPrayerTimes({
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    DateTime? date,
    double altitude = 0,
    PrayerSettings settings = const PrayerSettings(),
  }) async {
    final effectiveDate = date ?? TimezoneResolver.todayAt(ianaTimezone);
    final option = PrayerMethodMapper.resolve(countryCode, settings);
    final hanafi =
        PrayerMethodMapper.resolveMadhab(countryCode, settings).name ==
        'hanafi';
    final timestamp = effectiveDate.toUtc().millisecondsSinceEpoch ~/ 1000;

    // Aladhan latitudeAdjustmentMethod: 1 Middle, 2 OneSeventh, 3 AngleBased.
    final latAdj = switch (settings.highLatitudeRule) {
      'middle' => 1,
      'seventh' => 2,
      'twilight' => 3,
      _ => latitude.abs() > 48 ? 2 : 1,
    };

    try {
      final response = await DioHelper.getData(
        endpoint: '$_baseUrl/$timestamp',
        queryParameters: {
          'latitude': latitude,
          'longitude': longitude,
          'method': option.apiMethod,
          'school': hanafi ? 1 : 0,
          'timezonestring': ianaTimezone,
          'latitudeAdjustmentMethod': latAdj,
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

      // Cross-check the response meta when present: a response for a
      // different timezone must not be trusted.
      final meta = data['meta'];
      if (meta is Map<String, dynamic>) {
        final metaTz = meta['timezone'];
        if (metaTz is String && metaTz.isNotEmpty && metaTz != ianaTimezone) {
          throw ApiException.invalidResponse(
            'aladhan.v1.timings',
            'Timezone mismatch in response meta',
          );
        }
      }

      // fromApiResponse strictly validates every prayer time and their
      // chronological order; anything incomplete throws FormatException.
      return AladhanPrayerTimesModel.fromApiResponse(
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        date: effectiveDate,
        ianaTimezone: ianaTimezone,
        countryCode: countryCode,
        methodName: option.name,
        methodId: option.id,
        settingsKey: settings.cacheKeyFragment,
        source: 'api-verification',
        timings: timings.map((k, v) => MapEntry(k, v.toString())),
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
