import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/app_logger.dart';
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
/// 3. Silent API verification in the background (always on; there is
///    no settings toggle). It never blocks display; a complete, valid
///    API result that differs — but by no more than
///    [HomeRepository.maxApiDifferenceMinutes] for any prayer —
///    silently replaces the displayed times via [apiCorrections],
///    updates the cache, and the caller reschedules notifications so
///    adhan matches what is shown. Anything further off is treated as
///    a wrong-day/wrong-method response and local times stay.
typedef CountryGeocoder = Future<String> Function(double lat, double lng);

typedef PrayerApiFetcher =
    Future<AladhanPrayerTimesModel> Function({
      required double latitude,
      required double longitude,
      required String countryCode,
      required String ianaTimezone,
      DateTime? date,
      double altitude,
      PrayerSettings settings,
    });

class HomeRepository {
  HomeRepository({
    PrayerApiFetcher? apiFetcher,
    DateTime Function()? clock,
    CountryGeocoder? geocoder,
    Duration geocodeTimeout = const Duration(seconds: 2),
  }) : _apiFetcher = apiFetcher ?? PrayerApiService.fetchPrayerTimes,
       _clock = clock ?? DateTime.now,
       _geocoder = geocoder ?? LocationUtils.getCountryCode,
       _geocodeTimeout = geocodeTimeout;

  final PrayerApiFetcher _apiFetcher;
  final DateTime Function() _clock;
  final CountryGeocoder _geocoder;
  final Duration _geocodeTimeout;

  /// Negative geocode cache: rounded coordinates -> retry-after.
  /// A place whose country cannot be resolved must not pay a slow
  /// reverse-geocode on every load/resume.
  final Map<String, DateTime> _geocodeNegativeCache = {};
  static const Duration geocodeNegativeCacheTtl = Duration(hours: 1);

  /// A manually picked city must match the cache this closely;
  /// the general 25 km cache radius would otherwise swallow a
  /// deliberate move to a nearby city and keep showing the old one.
  static const double exactLocationCacheRadiusKm = 1;

  /// Largest per-prayer difference (minutes) an API result may have
  /// from the local calculation and still replace it. Legitimate
  /// method/rounding differences are a few minutes; more means the
  /// response is for another day, place, or method.
  static const int maxApiDifferenceMinutes = 10;

  /// After a successful verification of a context, re-verifying the
  /// identical context is skipped for this long. Failures may retry
  /// sooner, but not on every rebuild/resume.
  static const Duration verificationSuccessThrottle = Duration(hours: 6);
  static const Duration verificationFailureThrottle = Duration(minutes: 15);

  final StreamController<AladhanPrayerTimesModel> _apiCorrections =
      StreamController<AladhanPrayerTimesModel>.broadcast();

  /// In-flight verifications by context key (dedup), last attempt per
  /// key (throttle), and the most recently requested context: a
  /// correction for a superseded place/settings must never be
  /// emitted over the current one.
  final Map<String, Future<void>> _verificationsInFlight = {};
  final Map<String, ({DateTime at, bool succeeded})> _lastVerification = {};
  String? _latestVerificationKey;

  /// Valid API times that differ from what was displayed. The UI swaps
  /// to these silently (no message, no loading state).
  Stream<AladhanPrayerTimesModel> get apiCorrections => _apiCorrections.stream;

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
        (local.longitude - api.longitude).abs() > 0.25 ||
        (local.countryCode.isNotEmpty &&
            api.countryCode.isNotEmpty &&
            local.countryCode.toUpperCase() != api.countryCode.toUpperCase())) {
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
    if (identical) return null;
    // Bound the swap: any prayer further than the limit from the
    // local calculation rejects the whole response. The difference
    // is circular so a post-midnight Isha (00:05 vs 23:58) counts
    // as 7 minutes, not 23h53.
    int mins(String t) =>
        int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3, 5));
    final pairs = [
      (local.fajr, corrected.fajr),
      (local.sunrise, corrected.sunrise),
      (local.dhuhr, corrected.dhuhr),
      (local.asr, corrected.asr),
      (local.maghrib, corrected.maghrib),
      (local.isha, corrected.isha),
    ];
    for (final (localTime, apiTime) in pairs) {
      var diff = (mins(localTime) - mins(apiTime)).abs();
      if (diff > 720) diff = 1440 - diff;
      if (diff > maxApiDifferenceMinutes) return null;
    }
    return corrected;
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

    /// True for a manually picked city: cached times are reused only
    /// when they belong to (essentially) that exact place, not merely
    /// somewhere within the general 25 km cache radius.
    bool requireExactLocation = false,
  }) => _calculatePrayerTime(
    latitude,
    longitude,
    date: date,
    // M4: an empty country means "unknown", not a country: pass null
    // so it is resolved instead of forcing the global default method.
    countryOverride: (countryCode == null || countryCode.isEmpty)
        ? null
        : countryCode,
    timezoneOverride: ianaTimezone,
    requireExactLocation: requireExactLocation,
  );

  Future<String> _resolveCountryCode(
    double latitude,
    double longitude,
    String? override,
  ) async {
    if (override != null && override.isNotEmpty) {
      return override.toUpperCase();
    }
    final key =
        '${latitude.toStringAsFixed(2)},${longitude.toStringAsFixed(2)}';
    final retryAfter = _geocodeNegativeCache[key];
    if (retryAfter != null && _clock().isBefore(retryAfter)) return '';
    try {
      // Bounded wait: reverse geocoding must never hold up the local
      // calculation for long; unknown country falls back to MWL.
      final code = await _geocoder(
        latitude,
        longitude,
      ).timeout(_geocodeTimeout);
      if (code.isEmpty) {
        _geocodeNegativeCache[key] = _clock().add(geocodeNegativeCacheTtl);
      } else {
        _geocodeNegativeCache.remove(key);
      }
      return code.toUpperCase();
    } catch (_) {
      _geocodeNegativeCache[key] = _clock().add(geocodeNegativeCacheTtl);
      return '';
    }
  }

  Future<Either<Failure, AladhanPrayerTimesModel>> _calculatePrayerTime(
    double latitude,
    double longitude, {
    double? altitude,
    DateTime? date,
    String? countryOverride,
    String? timezoneOverride,
    bool useCache = true,
    bool requireExactLocation = false,
  }) async {
    try {
      final settings = await PrayerSettingsService.load();
      final ianaTimezone =
          timezoneOverride ??
          TimezoneResolver.fromCoordinates(latitude, longitude);
      final effectiveDate = date ?? TimezoneResolver.todayAt(ianaTimezone);
      final isToday = TimezoneResolver.isSameCalendarDay(
        effectiveDate,
        ianaTimezone,
      );

      // 0) Same-place cache shortcut BEFORE geocoding: a cache entry
      // for today/settings/timezone at (essentially) this exact place
      // already carries its country/method, so a slow reverse
      // geocode must not block showing it.
      if (useCache && isToday) {
        final raw = await PrayerCacheService.loadCachedPrayerTimes();
        if (raw != null &&
            raw.ianaTimezone == ianaTimezone &&
            raw.settingsKey == settings.cacheKeyFragment &&
            raw.date.year == effectiveDate.year &&
            raw.date.month == effectiveDate.month &&
            raw.date.day == effectiveDate.day &&
            LocationUtils.distanceKm(
                  latitude,
                  longitude,
                  raw.latitude,
                  raw.longitude,
                ) <=
                exactLocationCacheRadiusKm) {
          _maybeVerifySilently(
            raw,
            countryCode: raw.countryCode,
            settings: settings,
          );
          return Right(raw);
        }
      }

      final countryCode = await _resolveCountryCode(
        latitude,
        longitude,
        countryOverride,
      );
      final option = PrayerMethodMapper.resolve(countryCode, settings);

      // 1) Valid cache for today, checked against the current request.
      // For a manually picked city the 25 km radius is too loose: a
      // nearby-but-different city must recalculate, not reuse.
      if (useCache && isToday) {
        var cached = await PrayerCacheService.loadValidCachedPrayerTimes(
          latitude: latitude,
          longitude: longitude,
          ianaTimezone: ianaTimezone,
          methodId: option.id,
          settingsKey: settings.cacheKeyFragment,
          date: effectiveDate,
        );
        if (cached != null &&
            requireExactLocation &&
            LocationUtils.distanceKm(
                  latitude,
                  longitude,
                  cached.latitude,
                  cached.longitude,
                ) >
                exactLocationCacheRadiusKm) {
          cached = null;
        }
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
      return Left(ServerFailure('Prayer time calculation failed: $e', 422));
    }
  }

  static String _verificationKey(
    AladhanPrayerTimesModel local, {
    required String countryCode,
    required PrayerSettings settings,
  }) {
    String coord(double v) => ((v * 1000).round() / 1000).toStringAsFixed(3);
    final d = local.date;
    return '${d.year}-${d.month}-${d.day}'
        '|${coord(local.latitude)},${coord(local.longitude)}'
        '|${local.ianaTimezone}|${countryCode.toUpperCase()}'
        '|${local.methodId}|${settings.cacheKeyFragment}';
  }

  /// Fire-and-forget API cross-check (always on). A complete, valid
  /// result that differs within the allowed bound silently replaces
  /// the displayed times: cache is updated first, then
  /// [apiCorrections] emits so the UI swaps in place and reschedules
  /// notifications. Any failure keeps the local times.
  ///
  /// Identical contexts are deduplicated while in flight and
  /// throttled after an attempt, so resumes/rebuilds do not hammer
  /// the free API. A result whose context is no longer the latest
  /// requested one (user moved / changed settings meanwhile) is
  /// dropped instead of overwriting the current times.
  void _maybeVerifySilently(
    AladhanPrayerTimesModel local, {
    required String countryCode,
    required PrayerSettings settings,
  }) {
    if (!settings.apiVerificationEnabled) return;
    final key = _verificationKey(
      local,
      countryCode: countryCode,
      settings: settings,
    );
    _latestVerificationKey = key;
    if (_verificationsInFlight.containsKey(key)) return;
    final last = _lastVerification[key];
    if (last != null) {
      final window = last.succeeded
          ? verificationSuccessThrottle
          : verificationFailureThrottle;
      if (_clock().difference(last.at) < window) return;
    }
    final future = () async {
      var succeeded = false;
      try {
        final api = await _apiFetcher(
          latitude: local.latitude,
          longitude: local.longitude,
          altitude: local.altitude,
          countryCode: countryCode,
          ianaTimezone: local.ianaTimezone,
          date: local.date,
          settings: settings,
        );
        succeeded = true;
        final corrected = apiCorrectionFor(local, api, settings: settings);
        if (corrected == null) return;
        if (_latestVerificationKey != key) return; // superseded
        await PrayerCacheService.savePrayerTimes(corrected);
        if (_latestVerificationKey != key) return; // superseded
        if (kDebugMode) {
          debugPrint('[ApiVerification] times updated from API');
        }
        if (!_apiCorrections.isClosed) _apiCorrections.add(corrected);
      } catch (_) {
        // Silent by design: local times stay on any API failure.
      } finally {
        _lastVerification[key] = (at: _clock(), succeeded: succeeded);
        _verificationsInFlight.remove(key);
      }
    }();
    _verificationsInFlight[key] = future;
    unawaited(future);
  }
}
