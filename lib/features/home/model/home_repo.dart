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
/// 3. Silent API verification in the background (on by default, can be
///    turned off in settings). It never blocks display; a complete,
///    valid API result that differs silently replaces the displayed
///    times via [apiCorrections], updates the cache, and the caller
///    reschedules notifications so adhan matches what is shown.
class HomeRepository {
  final StreamController<AladhanPrayerTimesModel> _apiCorrections =
      StreamController<AladhanPrayerTimesModel>.broadcast();

  /// Valid API times that differ from what was displayed. The UI swaps
  /// to these silently (no message, no loading state).
  Stream<AladhanPrayerTimesModel> get apiCorrections =>
      _apiCorrections.stream;

  /// Returns the API model (with the user's minute adjustments applied)
  /// when it is a complete, same-context result that differs from
  /// [local]; otherwise null (identical, or mismatched date/timezone/
  /// method/settings/location — local times stay).
  static AladhanPrayerTimesModel? apiCorrectionFor(
    AladhanPrayerTimesModel local,
    AladhanPrayerTimesModel api, {
    required PrayerSettings settings,
  }) {
    final sameDay =
        local.date.year == api.date.year &&
        local.date.month == api.date.month &&
        local.date.day == api.date.day;
    if (!sameDay ||
        local.ianaTimezone != api.ianaTimezone ||
        local.methodId != api.methodId ||
        local.settingsKey != api.settingsKey ||
        local.settingsKey != settings.cacheKeyFragment ||
        (local.latitude - api.latitude).abs() > 0.25 ||
        (local.longitude - api.longitude).abs() > 0.25) {
      return null;
    }
    String shifted(String hhmm, int delta) {
      final total =
          (int.parse(hhmm.substring(0, 2)) * 60 +
              int.parse(hhmm.substring(3, 5)) +
              delta) %
          (24 * 60);
      final h = (total ~/ 60).toString().padLeft(2, '0');
      final m = (total % 60).toString().padLeft(2, '0');
      return '$h:$m';
    }

    final corrected = AladhanPrayerTimesModel(
      fajr: shifted(api.fajr, settings.adjustmentFor('fajr')),
      sunrise: shifted(api.sunrise, settings.adjustmentFor('sunrise')),
      dhuhr: shifted(api.dhuhr, settings.adjustmentFor('dhuhr')),
      asr: shifted(api.asr, settings.adjustmentFor('asr')),
      maghrib: shifted(api.maghrib, settings.adjustmentFor('maghrib')),
      isha: shifted(api.isha, settings.adjustmentFor('isha')),
      latitude: api.latitude,
      longitude: api.longitude,
      altitude: api.altitude,
      date: api.date,
      countryCode: api.countryCode,
      methodName: api.methodName,
      methodId: api.methodId,
      settingsKey: api.settingsKey,
      ianaTimezone: api.ianaTimezone,
      source: api.source,
    );
    final identical =
        corrected.fajr == local.fajr &&
        corrected.sunrise == local.sunrise &&
        corrected.dhuhr == local.dhuhr &&
        corrected.asr == local.asr &&
        corrected.maghrib == local.maghrib &&
        corrected.isha == local.isha;
    return identical ? null : corrected;
  }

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

  /// Fire-and-forget API cross-check (on by default). A complete, valid
  /// result that differs silently replaces the displayed times: cache is
  /// updated first, then [apiCorrections] emits so the UI swaps in place
  /// and reschedules notifications. Any failure keeps the local times.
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
        final corrected = apiCorrectionFor(local, api, settings: settings);
        if (corrected == null) return;
        await PrayerCacheService.savePrayerTimes(corrected);
        if (kDebugMode) {
          debugPrint('[ApiVerification] times updated from API');
        }
        _apiCorrections.add(corrected);
      } catch (_) {
        // Silent by design: local times stay on any API failure.
      }
    }());
  }
}
