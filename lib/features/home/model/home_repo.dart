import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/exceptions/app_exceptions.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/location_service.dart';
import 'package:mosques_app/core/services/prayer_api_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/prayer_validation_service.dart';
import 'package:mosques_app/core/services/shared_location_service.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'home_model.dart';

class HomeRepository {
  Future<Either<Failure, AladhanPrayerTimesModel>>
  getPrayerTimesForCurrentLocation() async {
    try {
      AppLogger.bgTaskStart('GetCurrentLocation');
      final position = await SharedLocationService.instance
          .getCurrentLocation();
      AppLogger.bgTaskComplete('GetCurrentLocation', durationMs: 0);

      return _calculatePrayerTime(
        position.latitude,
        position.longitude,
        altitude: position.altitude,
      );
    } catch (e, st) {
      AppLogger.exception(
        'HomeRepository.getPrayerTimesForCurrentLocation',
        e,
        stackTrace: st,
      );
      return Left(ServerFailure('Failed to get location: $e', 500));
    }
  }

  Future<Either<Failure, AladhanPrayerTimesModel>> getPrayerTimesForLocation({
    required double latitude,
    required double longitude,
    DateTime? date,
  }) => _calculatePrayerTime(latitude, longitude, date: date);

  Future<bool> hasLocationPermission() => LocationService.hasPermission();

  Future<bool> requestLocationPermission() =>
      LocationService.requestPermission();

  /// Fetches prayer times for multiple upcoming days (for multi-day scheduling).
  ///
  /// Returns a list of prayer times for the requested date range.
  /// Uses offline-first strategy: API → Cache → Local calculation
  /// Useful for prefetching future days to enable notifications without daily app opens.
  Future<Either<Failure, List<AladhanPrayerTimesModel>>>
  getPrayerTimesForMultipleDays({
    required double latitude,
    required double longitude,
    required String countryCode,
    required String ianaTimezone,
    required int numberOfDays,
    double altitude = 0,
  }) async {
    final results = <AladhanPrayerTimesModel>[];
    var currentDate = TimezoneResolver.todayAt(ianaTimezone);

    for (int i = 0; i < numberOfDays; i++) {
      final result = await _calculatePrayerTime(
        latitude,
        longitude,
        altitude: altitude,
        date: currentDate,
      );

      result.fold(
        (failure) {
          // Log the failure but continue with other dates
          AppLogger.bgTaskFailure(
            'getPrayerTimesForMultipleDays',
            error:
                'Failed to fetch for ${currentDate.toString().split(' ')[0]}: ${failure.message}',
          );
        },
        (prayerTime) {
          results.add(prayerTime);
        },
      );

      currentDate = currentDate.add(const Duration(days: 1));
    }

    if (results.isEmpty) {
      return Left(
        ServerFailure('No prayer times available for date range', 500),
      );
    }

    return Right(results);
  }

  /// Fetches prayer times using API-first strategy.
  ///
  /// Fallback Priority:
  /// 1. Aladhan API (primary source of truth)
  /// 2. Valid cached times (if fetching for today)
  /// 3. Local calculation using adhan_dart
  Future<Either<Failure, AladhanPrayerTimesModel>> _calculatePrayerTime(
    double latitude,
    double longitude, {
    double? altitude,
    DateTime? date,
  }) async {
    final countryCode = await LocationUtils.getCountryCode(latitude, longitude);
    final ianaTimezone = TimezoneResolver.fromCountryCode(countryCode);
    final effectiveDate = date ?? TimezoneResolver.todayAt(ianaTimezone);

    // ════════════════════════════════════════════════════════════════════════
    // STEP 1: Try Aladhan API (PRIMARY SOURCE OF TRUTH)
    // ════════════════════════════════════════════════════════════════════════

    AppLogger.apiCall('AlAdhan-API', {
      'latitude': latitude,
      'longitude': longitude,
      'countryCode': countryCode,
      'timezone': ianaTimezone,
      'date': effectiveDate.toString(),
    });

    try {
      final apiPrayer = await PrayerApiService.fetchPrayerTimes(
        latitude: latitude,
        longitude: longitude,
        altitude: altitude ?? 0,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        date: effectiveDate,
      );

      // Cache successful API response for offline use
      try {
        await PrayerCacheService.savePrayerTimes(apiPrayer);
        AppLogger.bgTaskStart('CachePrayerTimes');
      } catch (e) {
        AppLogger.exception('HomeRepository.cacheAfterApiSuccess', e);
      }

      AppLogger.apiSuccess('AlAdhan-API', statusCode: 200, durationMs: 0);
      return Right(apiPrayer);
    } on ApiException catch (apiError) {
      // API failed — try fallbacks
      AppLogger.apiFallback(
        'AlAdhan-API',
        reason: apiError.message,
        fallbackSource: 'cache or local calculation',
      );

      // ════════════════════════════════════════════════════════════════════
      // STEP 2: Try Cache (ONLY FOR TODAY'S DATE)
      // ════════════════════════════════════════════════════════════════════

      final todayDate = TimezoneResolver.todayAt(ianaTimezone);
      final isToday =
          effectiveDate.year == todayDate.year &&
          effectiveDate.month == todayDate.month &&
          effectiveDate.day == todayDate.day;

      if (isToday) {
        try {
          final cached = await PrayerCacheService.loadValidCachedPrayerTimes();
          if (cached != null) {
            AppLogger.locationCache(hit: true, ageSecs: 0);
            AppLogger.apiFallback(
              'AlAdhan-API',
              reason: 'Using valid cache',
              fallbackSource: 'PrayerCacheService',
            );
            return Right(cached);
          }
        } catch (e, st) {
          AppLogger.exception('HomeRepository.checkCache', e, stackTrace: st);
        }
      }

      // ════════════════════════════════════════════════════════════════════
      // STEP 3: Local Calculation (LAST RESORT)
      // ════════════════════════════════════════════════════════════════════

      try {
        AppLogger.apiFallback(
          'AlAdhan-API',
          reason: 'No valid cache found',
          fallbackSource: 'local calculation (adhan_dart)',
        );

        final result = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: latitude,
          longitude: longitude,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: effectiveDate,
        );

        // Validate local calculation
        final validation = PrayerValidationService.validate(result.prayerTimes);
        if (!validation.isValid) {
          if (kDebugMode) {
            debugPrint('[HomeRepo] Validation error: ${validation.error}');
          }
          return Left(
            ServerFailure(
              'Prayer time validation failed: ${validation.error}',
              500,
            ),
          );
        }

        if (validation.warnings != null && validation.warnings!.isNotEmpty) {
          if (kDebugMode) {
            for (final w in validation.warnings!) {
              debugPrint('[HomeRepo] ⚠ $w');
            }
          }
        }

        final fallbackPrayer =
            AladhanPrayerTimesModel.fromPrayerCalculationResult(
              result: result,
              latitude: latitude,
              longitude: longitude,
              countryCode: countryCode,
              altitude: altitude ?? 0,
              date: effectiveDate,
            );

        return Right(fallbackPrayer);
      } catch (calcError, st) {
        AppLogger.exception(
          'HomeRepository.localCalculation',
          calcError,
          stackTrace: st,
        );
        return Left(
          ServerFailure('Prayer time calculation failed: $calcError', 500),
        );
      }
    } catch (e, st) {
      // Unexpected error
      AppLogger.exception(
        'HomeRepository._calculatePrayerTime',
        e,
        stackTrace: st,
      );
      return Left(ServerFailure('Unexpected error: $e', 500));
    }
  }
}
