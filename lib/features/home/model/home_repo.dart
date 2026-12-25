import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/data_epoch.dart';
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
///    adhan matches what is shown. Asr is exempt: it is never taken
///    from the API (see apiCorrectionFor). Anything further off is
///    treated as a wrong-day/wrong-method response and local times
///    stay.
typedef CountryGeocoder = Future<String> Function(double lat, double lng);

typedef PrayerApiFetcher =
    Future<AladhanPrayerTimesModel> Function({
      required double latitude,
      required double longitude,
      required String countryCode,
      required String ianaTimezone,
      DateTime? date,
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

  /// Negative geocode caching lives in LocationUtils (shared with
  /// the calendar/background under one anchor policy).
  static const Duration geocodeNegativeCacheTtl =
      LocationUtils.geocodeNegativeCacheTtl;

  /// Delete-my-data: drop every in-memory trace (verification
  /// dedup/throttle, negative geocode cache). In-flight verifications
  /// are additionally epoch-guarded and will not save or emit.
  void reset() {
    _verificationsInFlight.clear();
    _lastVerification.clear();
    _latestVerificationKey = null;
    LocationUtils.resetCaches();
  }

  /// A manually picked city must match the cache this closely;
  /// the general 5 km cache radius would otherwise swallow a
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
    // A fallback-zone local model must never be API-corrected into
    // a (seemingly) verified one, cached, or rescheduled.
    if (local.timezoneIsFallback) return null;
    final sameDay =
        local.date.year == api.date.year &&
        local.date.month == api.date.month &&
        local.date.day == api.date.day;
    if (!sameDay ||
        TimezoneResolver.canonicalZoneName(local.ianaTimezone) !=
            TimezoneResolver.canonicalZoneName(api.ianaTimezone) ||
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
      // Asr is NEVER swapped from the API: Aladhan's Asr carries a
      // declination-epoch error that reaches ~7 min at high
      // latitude (Reykjavik 2026-01-15: API −7.3 min vs exact),
      // while the corrected local Asr is exact. The local Asr
      // already includes method + user adjustments.
      asr: local.asr,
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
      ianaTimezone: TimezoneResolver.canonicalZoneName(api.ianaTimezone),
      source: api.source,
      timezoneIsFallback: local.timezoneIsFallback,
    );
    final identical =
        corrected.fajr == local.fajr &&
        corrected.sunrise == local.sunrise &&
        corrected.dhuhr == local.dhuhr &&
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
      // Asr excluded from the bound too: a far-off API Asr must not
      // veto an otherwise valid correction of the other prayers.
      (local.maghrib, corrected.maghrib),
      (local.isha, corrected.isha),
    ];
    for (final (localTime, apiTime) in pairs) {
      var diff = (mins(localTime) - mins(apiTime)).abs();
      if (diff > 720) diff = 1440 - diff;
      if (diff > maxApiDifferenceMinutes) return null;
    }
    // Instant-order guard: Asr stays local while its neighbours
    // come from the API, so at polar latitudes (Asr-Maghrib gap
    // under the 10-minute bound) an API Maghrib a few minutes
    // earlier can land BEFORE the local Asr, inverting the day
    // and losing/misordering the adhan. Anchor every corrected
    // time to its local counterpart's unwrapped instant (signed
    // circular difference) and require the corrected sequence to
    // stay non-decreasing in that frame; any inversion rejects
    // the whole swap and local times stay.
    List<int> unwrap(List<String> times) {
      final out = <int>[mins(times.first)];
      for (var i = 1; i < times.length; i++) {
        var v = mins(times[i]);
        if (v < out.last && out.last - v <= 1 && out.last < 24 * 60) {
          v = out.last;
        }
        while (v < out.last) {
          v += 24 * 60;
        }
        out.add(v);
      }
      return out;
    }

    final localTimes = [
      local.fajr,
      local.sunrise,
      local.dhuhr,
      local.asr,
      local.maghrib,
      local.isha,
    ];
    final correctedTimes = [
      corrected.fajr,
      corrected.sunrise,
      corrected.dhuhr,
      corrected.asr,
      corrected.maghrib,
      corrected.isha,
    ];
    final localUnwrapped = unwrap(localTimes);
    var previous = -1 << 30;
    for (var i = 0; i < localTimes.length; i++) {
      var signed = mins(correctedTimes[i]) - mins(localTimes[i]);
      if (signed > 720) signed -= 1440;
      if (signed < -720) signed += 1440;
      final instant = localUnwrapped[i] + signed;
      if (instant < previous) return null;
      previous = instant;
    }
    return corrected;
  }

  Future<Either<Failure, AladhanPrayerTimesModel>>
  getPrayerTimesForCurrentLocation() async {
    try {
      final position = await SharedLocationService.instance
          .getCurrentLocation();
      // GPS altitude is deliberately not read: sea-level
      // convention, see docs/prayer-accuracy.md.
      return _calculatePrayerTime(
        position.latitude,
        position.longitude,
        manual: false,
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
    /// somewhere within the general 5 km cache radius.
    bool requireExactLocation = false,

    /// Explicit source of these coordinates: true only for a
    /// user-picked city, false for a GPS/explicit fix. Threaded to
    /// every cache/location save so mode is never guessed.
    bool manual = false,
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
    manual: manual,
  );

  Future<String> _resolveCountryCode(
    double latitude,
    double longitude,
    String? override, {
    int? epoch,
  }) async {
    if (override != null && override.isNotEmpty) {
      return override.toUpperCase();
    }
    // Unified anchor policy, shared with calendar + background:
    // same-place anchor reuses, a moved fix re-geocodes (bounded,
    // negative-cached), travel + failure yields '' — never the
    // previous country's method, never a pinned ''.
    return LocationUtils.resolveCountryForFix(
      latitude,
      longitude,
      geocoder: _geocoder,
      timeout: _geocodeTimeout,
      clock: _clock,
      epoch: epoch,
    );
  }

  Future<Either<Failure, AladhanPrayerTimesModel>> _calculatePrayerTime(
    double latitude,
    double longitude, {
    DateTime? date,
    String? countryOverride,
    String? timezoneOverride,
    bool useCache = true,
    bool requireExactLocation = false,
    required bool manual,
  }) async {
    // Captured before any await: writes below (country, cache,
    // location) must not land after a delete that started mid-load.
    final startEpoch = DataEpoch.current;
    try {
      final settings = await PrayerSettingsService.load();
      final prefs = await SharedPreferences.getInstance();
      // Manual city: only a zone anchored to that same city may be
      // reused as fallback; the global stored zone may belong to a
      // previous GPS place or a different picked city.
      final anchoredPreviousZone = TimezoneResolver.anchoredPreviousCachedZone(
        storedZone: prefs.getString(TimezoneResolver.ianaTimezonePrefsKey),
        storedLatitude: prefs.getDouble(BackgroundRescheduleService.prefsLat),
        storedLongitude: prefs.getDouble(BackgroundRescheduleService.prefsLng),
        storedIsManual:
            prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ??
            false,
        latitude: latitude,
        longitude: longitude,
        isManual: manual,
      );
      final resolution = timezoneOverride != null
          ? null
          : TimezoneResolver.resolve(
              latitude: latitude,
              longitude: longitude,
              previousCachedZone: anchoredPreviousZone,
              isManual: manual,
            );
      // Manual failure with no anchored zone is an error, never
      // UTC (or any unrelated zone) times under the city's name.
      if (manual &&
          resolution != null &&
          resolution.isFallback &&
          resolution.source != TimezoneResolutionSource.previousCached) {
        return Left(
          ServerFailure('Manual city timezone could not be resolved', 422),
        );
      }
      final ianaTimezone = timezoneOverride != null
          ? TimezoneResolver.canonicalZoneName(timezoneOverride)
          : resolution!.zone;
      final timezoneIsFallback = resolution?.isFallback ?? false;
      final effectiveDate = date ?? TimezoneResolver.todayAt(ianaTimezone);
      final isToday = TimezoneResolver.isSameCalendarDay(
        effectiveDate,
        ianaTimezone,
      );

      // 0) Same-place cache shortcut BEFORE geocoding: a cache entry
      // for today/settings/timezone at (essentially) this exact place
      // already carries its country/method, so a slow reverse
      // geocode must not block showing it.
      if (useCache && isToday && !timezoneIsFallback) {
        final raw = await PrayerCacheService.loadCachedPrayerTimes();
        if (raw != null &&
            TimezoneResolver.canonicalZoneName(raw.ianaTimezone) ==
                ianaTimezone &&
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
            manual: manual,
          );
          return Right(raw);
        }
      }

      final countryCode = await _resolveCountryCode(
        latitude,
        longitude,
        countryOverride,
        epoch: startEpoch,
      );
      final option = PrayerMethodMapper.resolve(countryCode, settings);

      // 1) Valid cache for today, checked against the current request.
      // For a manually picked city the 5 km radius is too loose: a
      // nearby-but-different city must recalculate, not reuse.
      // Fallback resolution must not return the cached (non-fallback)
      // model either: that would silently un-flag fallback times and
      // trigger API verification / cache save / rescheduling below.
      if (useCache && isToday && !timezoneIsFallback) {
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
            manual: manual,
          );
          return Right(cached);
        }
      }

      // 2) Local calculation — instant, offline, source of truth.
      final result = AdhanPrayerService.calculatePrayerTimesSync(
        latitude: latitude,
        longitude: longitude,
        countryCode: countryCode,
        ianaTimezone: timezoneOverride,
        previousCachedZone: anchoredPreviousZone,
        isManual: manual,
        date: effectiveDate,
        settings: settings,
      );
      final model = AladhanPrayerTimesModel.fromPrayerCalculationResult(
        result: result,
        latitude: latitude,
        longitude: longitude,
        countryCode: countryCode,
        altitude: 0,
        date: effectiveDate,
        settingsKey: settings.cacheKeyFragment,
      );

      if (isToday && !timezoneIsFallback) {
        unawaited(
          PrayerCacheService.savePrayerTimes(
            model,
            manual: manual,
            epoch: startEpoch,
          ).catchError((Object e) {
            AppLogger.exception('HomeRepository.saveCache', e);
          }),
        );
        _maybeVerifySilently(
          model,
          countryCode: countryCode,
          settings: settings,
          manual: manual,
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
    required bool manual,
  }) {
    // Defence in depth: no API verification on a fallback zone,
    // whichever path produced the model.
    if (local.timezoneIsFallback) return;
    if (!settings.apiVerificationEnabled) return;
    final key = _verificationKey(
      local,
      countryCode: countryCode,
      settings: settings,
    );
    _latestVerificationKey = key;
    final epoch = DataEpoch.current;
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
          countryCode: countryCode,
          ianaTimezone: local.ianaTimezone,
          date: local.date,
          settings: settings,
        );
        succeeded = true;
        final corrected = apiCorrectionFor(local, api, settings: settings);
        if (corrected == null) return;
        if (_latestVerificationKey != key) return; // superseded
        if (!DataEpoch.isCurrent(epoch)) return; // deleted meanwhile
        await PrayerCacheService.savePrayerTimes(
          corrected,
          manual: manual,
          epoch: epoch,
        );
        if (_latestVerificationKey != key) return; // superseded
        if (!DataEpoch.isCurrent(epoch)) return; // deleted meanwhile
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
