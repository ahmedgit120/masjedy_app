import "package:mosques_app/core/network/dio_helper.dart";
import "package:mosques_app/core/services/app_logger.dart";
import "package:mosques_app/core/services/api_retry_service.dart";
import "package:mosques_app/core/exceptions/app_exceptions.dart";
import "package:mosques_app/features/home/model/prayer_method_mapper.dart";
import "package:mosques_app/core/utils/timezone_resolver.dart";
import "package:mosques_app/features/home/model/home_model.dart";

class PrayerApiService {
  PrayerApiService._();

  static const _baseUrl = "https://api.aladhan.com/v1/timings";
  static final _retryService = ApiRetryService(
    maxRetries: 3,
    baseDelay: const Duration(milliseconds: 500),
    maxDelay: const Duration(seconds: 30),
  );

  static Future<AladhanPrayerTimesModel> fetchPrayerTimes({
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    DateTime? date,
    double altitude = 0,
  }) async {
    final effectiveDate = date ?? TimezoneResolver.todayAt(ianaTimezone);
    final method = PrayerMethodMapper.apiMethodForCountry(countryCode);
    final methodName = PrayerMethodMapper.methodNameForCountry(countryCode);
    final timestamp = effectiveDate.toUtc().millisecondsSinceEpoch ~/ 1000;

    AppLogger.apiCall("fetchPrayerTimes", {
      "latitude": latitude,
      "longitude": longitude,
      "countryCode": countryCode,
      "timezone": ianaTimezone,
      "method": method,
      "date": effectiveDate.toString(),
    });

    try {
      final startTime = DateTime.now();

      // Use retry service with circuit breaker
      final response = await _retryService.retryCall(
        endpointName: "aladhan.v1.timings",
        call: () => DioHelper.getData(
          endpoint: "$_baseUrl/$timestamp",
          queryParameters: {
            "latitude": latitude,
            "longitude": longitude,
            "method": method,
            "school": 0,
            "timezonestring": ianaTimezone,
          },
        ),
      );

      final durationMs = DateTime.now().difference(startTime).inMilliseconds;

      // Validate response status (Dio Response.statusCode may be nullable)
      final status = response.statusCode ?? 0;
      if (status != 200) {
        AppLogger.apiFailure(
          "aladhan.v1.timings",
          error: "HTTP $status",
          statusCode: status,
          durationMs: durationMs,
        );
        throw ApiException(
          message: "Aladhan API returned status $status",
          statusCode: status,
          endpoint: "aladhan.v1.timings",
        );
      }

      // Validate response structure
      final payload = response.data;
      if (payload == null || payload is! Map<String, dynamic>) {
        AppLogger.apiFailure(
          "aladhan.v1.timings",
          error: "Malformed response structure",
          statusCode: 502,
          durationMs: durationMs,
        );
        throw ApiException.invalidResponse(
          "aladhan.v1.timings",
          "Response is not a Map",
        );
      }

      final data = payload["data"];
      if (data == null || data is! Map<String, dynamic>) {
        AppLogger.apiFailure(
          "aladhan.v1.timings",
          error: "Missing 'data' field",
          statusCode: 502,
          durationMs: durationMs,
        );
        throw ApiException.invalidResponse(
          "aladhan.v1.timings",
          "Missing or invalid 'data' field",
        );
      }

      final timings = data["timings"];
      if (timings == null || timings is! Map<String, dynamic>) {
        AppLogger.apiFailure(
          "aladhan.v1.timings",
          error: "Missing 'timings' field",
          statusCode: 502,
          durationMs: durationMs,
        );
        throw ApiException.invalidResponse(
          "aladhan.v1.timings",
          "Missing or invalid 'timings' field",
        );
      }

      // Log success
      AppLogger.apiSuccess(
        "aladhan.v1.timings",
        statusCode: status,
        durationMs: durationMs,
      );

      return AladhanPrayerTimesModel.fromApiResponse(
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        date: effectiveDate,
        ianaTimezone: ianaTimezone,
        countryCode: countryCode,
        methodName: methodName,
        source: "api",
        timings: timings.map((key, value) => MapEntry(key, value.toString())),
      );
    } on ApiException {
      rethrow;
    } catch (e, st) {
      AppLogger.exception(
        "PrayerApiService.fetchPrayerTimes",
        e,
        stackTrace: st,
      );
      throw ApiException.fromDio("aladhan.v1.timings", e, st);
    }
  }
}
