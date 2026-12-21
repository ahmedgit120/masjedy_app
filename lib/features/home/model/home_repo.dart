import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/location_service.dart';
import 'package:mosques_app/core/services/prayer_api_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/services/shared_location_service.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';

import 'home_model.dart';
import 'prayer_method_mapper.dart';

/// Local-first prayer times repository.
///
/// Order of sources:
/// 1. Valid cache for today (full key: day + place + timezone + method
///    + settings), validated against the CURRENT location.
/// 2. Instant on-device calculation (adhan_dart) — the source of truth.
/// 3. Optional silent API verification in the background, only when the
///    user enabled it. It never blocks display and never replaces the
///    local times by itself.
class HomeRepository {
  Future<Either<Failure, AladhanPrayerTimesModel>>
  getPrayerTimesForCurrentLocation() async {
    try {
      final position = await SharedLocationService.instance
          .getCurrentLocation();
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
    String? countryCode,
    String? ianaTimezone,
  }) => _calculatePrayerTime(
    latitude,
    longitude,
    date: date,
    countryOverride: countryCode,
    timezoneOverride: ianaTimezone,
  );

  Future<bool> hasLocationPermission() => LocationService.hasPermission();

  Future<bool> requestLocationPermission() =>
      LocationService.requestPermission();

  /// Multiple upcoming days, calculated locally (no network per day).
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
    for (var i = 0; i < numberOfDays; i++) {
      final result = await _calculatePrayerTime(
        latitude,
        longitude,
        altitude: altitude,
        date: currentDate,
        countryOverride: countryCode,
        timezoneOverride: ianaTimezone,
        useCache: i == 0,
      );
      result.fold(
        (failure) => AppLogger.bgTaskFailure(
          'getPrayerTimesForMultipleDays',
          error: failure.message,
        ),
        results.add,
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

  Future<Either<Failure, AladhanPrayerTimesModel>> _calculatePrayerTime(
    double latitude,
    double longitude, {
    double? altitude,
    DateTime? date,
    String? countryOverride,
    String? timezoneOverride,
    bool useCache = true,
  }) async {
    try {
      final settings = await PrayerSettingsService.load();
      final ianaTimezone =
          timezoneOverride ??
          TimezoneResolver.fromCoordinates(latitude, longitude);
      final countryCode =
          countryOverride ??
          await LocationUtils.getCountryCode(latitude, longitude);
      final effectiveDate = date ?? TimezoneResolver.todayAt(ianaTimezone);
      final option = PrayerMethodMapper.resolve(countryCode, settings);
      final isToday = TimezoneResolver.isSameCalendarDay(
        effectiveDate,
        ianaTimezone,
      );

      // 1) Valid cache for today, checked against the current request.
      if (useCache && isToday) {
        final cached = await PrayerCacheService.loadValidCachedPrayerTimes(
          latitude: latitude,
          longitude: longitude,
          ianaTimezone: ianaTimezone,
          methodId: option.id,
          settingsKey: settings.cacheKeyFragment,
          date: effectiveDate,
        );
        if (cached != null) {
          _maybeVerifySilently(
            cached,
            countryCode: countryCode,
            settings: settings,
          );
          return Right(cached);
        }
      }

      // 2) Local calculation — instant, offline, source of truth.
      final result = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: latitude,
        longitude: longitude,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        date: effectiveDate,
        settings: settings,
      );
      final model = AladhanPrayerTimesModel.fromPrayerCalculationResult(
        result: result,
        latitude: latitude,
        longitude: longitude,
        countryCode: countryCode,
        altitude: altitude ?? 0,
        date: effectiveDate,
        settingsKey: settings.cacheKeyFragment,
      );

      if (isToday) {
        unawaited(
          PrayerCacheService.savePrayerTimes(model).catchError((Object e) {
            AppLogger.exception('HomeRepository.saveCache', e);
          }),
        );
        _maybeVerifySilently(
          model,
          countryCode: countryCode,
          settings: settings,
        );
      }
      return Right(model);
    } catch (e, st) {
      AppLogger.exception(
        'HomeRepository._calculatePrayerTime',
        e,
        stackTrace: st,
      );
      return Left(ServerFailure('Prayer time calculation failed: $e', 500));
    }
  }

  /// Fire-and-forget API cross-check. Only runs when the user opted in.
  /// A consistent difference is logged for diagnosis; displayed times
  /// stay local so a flaky network can never make times jump.
  void _maybeVerifySilently(
    AladhanPrayerTimesModel local, {
    required String countryCode,
    required PrayerSettings settings,
  }) {
    if (!settings.apiVerificationEnabled) return;
    unawaited(() async {
      try {
        final api = await PrayerApiService.fetchPrayerTimes(
          latitude: local.latitude,
          longitude: local.longitude,
          altitude: local.altitude,
          countryCode: countryCode,
          ianaTimezone: local.ianaTimezone,
          date: local.date,
          settings: settings,
        );
        int mins(String t) =>
            int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3, 5));
        final diffs = <String, int>{
          'fajr': mins(api.fajr) - mins(local.fajr),
          'sunrise': mins(api.sunrise) - mins(local.sunrise),
          'dhuhr': mins(api.dhuhr) - mins(local.dhuhr),
          'asr': mins(api.asr) - mins(local.asr),
          'maghrib': mins(api.maghrib) - mins(local.maghrib),
          'isha': mins(api.isha) - mins(local.isha),
        };
        if (kDebugMode) {
          debugPrint('[ApiVerification] minute diffs (api-local): $diffs');
        }
      } catch (_) {
        // Silent by design: verification must never affect the user.
      }
    }());
  }
}
