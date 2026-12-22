import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/cubit/location_permission_state.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/data_epoch.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/services/shared_location_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/home_repo.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'home_state.dart';

class HomeCubit extends Cubit<HomeState> with WidgetsBindingObserver {
  final HomeRepository repository;
  final LocationPermissionCubit _locationPermissionCubit;
  final Future<Position> Function() _currentPosition;

  /// Explicit horizon cancellation (injectable for tests). Used
  /// when there is no longer a valid place to adhan for: scheduling
  /// an empty plan is guarded into KEEPING the old horizon, so
  /// these paths must cancel directly or the previous city's adhan
  /// keeps firing for up to 30 days.
  final Future<bool> Function() _cancelNotifications;

  /// Monotonic token for notification schedule/cancel intent.
  /// Every [_scheduleNotifications] and every horizon cancel bumps
  /// it; a schedule still preparing (awaiting prefs/settings)
  /// when a newer schedule or a cancel lands must not enqueue
  /// after it and resurrect/overwrite the newer horizon.
  int _scheduleGeneration = 0;

  Future<void> _cancelStaleHorizon(String why) async {
    // The cancel is the newest intent: invalidate any schedule
    // preparation still in flight so it cannot land after it.
    _scheduleGeneration++;
    try {
      await _cancelNotifications();
    } catch (e) {
      AppLogger.exception('HomeCubit.cancelStaleHorizon.$why', e);
    }
  }

  AladhanPrayerTimesModel? _loadedPrayerTimes;

  /// Source mode of the currently loaded times (manual city vs GPS),
  /// so API corrections and cache saves keep the explicit mode.
  bool _loadedManual = false;
  StreamSubscription<AladhanPrayerTimesModel>? _apiCorrectionSub;
  Timer? _prayerTransitionTimer;
  String? _loadedSettingsKey;
  bool _resumeCheckInFlight = false;

  /// Monotonic token for load requests. Every new load bumps it;
  /// results, errors, and corrections belonging to an older token
  /// (previous place/settings) are discarded instead of racing the
  /// current request.
  int _loadGeneration = 0;
  DateTime? _lastSchedulingWarningAt;

  bool _isStale(int generation) => isClosed || generation != _loadGeneration;

  void _safeEmit(HomeState state) {
    if (!isClosed) emit(state);
  }

  /// Movement beyond this on resume means the shown times belong to a
  /// different place and must be recalculated (and notifications moved).
  static const double resumeRelocationThresholdMeters =
      SharedLocationService.relocationThresholdMeters;

  /// Minimum gap between GPS position checks on resume; rapid
  /// foreground/background flips must not spin the GPS each time.
  /// Permission/day/settings freshness is still checked every resume.
  static const Duration resumePositionCheckThrottle =
      SharedLocationService.positionCheckThrottle;
  DateTime? _lastResumePositionCheckAt;

  /// In-flight permission request, shared by concurrent callers so a
  /// load and a resume racing each other ask the system only once.
  Future<LocationPermissionState>? _permissionRequestInFlight;

  Future<LocationPermissionState> _ensurePermission() {
    final inFlight = _permissionRequestInFlight;
    if (inFlight != null) return inFlight;
    final future = _locationPermissionCubit.ensurePermissionForAppOpen();
    _permissionRequestInFlight = future;
    future.whenComplete(() {
      if (identical(_permissionRequestInFlight, future)) {
        _permissionRequestInFlight = null;
      }
    }).ignore();
    return future;
  }

  /// Only transient failures are worth retrying (network/timeout/
  /// rate-limit/server/GPS hiccup). A calculation or validation
  /// failure will fail identically three times.
  static bool isTransientFailure(Failure failure) {
    if (failure is! ServerFailure) return false;
    return const {0, 408, 429, 500, 502, 503, 504}.contains(failure.statusCode);
  }

  HomeCubit({
    required this.repository,
    required LocationPermissionCubit locationPermissionCubit,
    Future<Position> Function()? currentPosition,
    Future<bool> Function()? cancelNotifications,
  }) : _cancelNotifications =
           cancelNotifications ??
           NotificationService.instance.cancelAllPrayerNotifications,
       _locationPermissionCubit = locationPermissionCubit,
       _currentPosition =
           currentPosition ??
           (() {
             SharedLocationService.instance.invalidateCache();
             return SharedLocationService.instance.getCurrentLocation();
           }),
       super(const HomeInitial()) {
    WidgetsBinding.instance.addObserver(this);
    // Silent API swap: when verification finds different valid times,
    // replace what is shown in place (no loading, no message) and let
    // _onLoaded reschedule notifications on the new times.
    _apiCorrectionSub = repository.apiCorrections.listen((corrected) {
      if (isClosed) return;
      final loaded = _loadedPrayerTimes;
      if (loaded == null || state is! HomeLoaded) return;
      // A correction is only for what is on screen right now: same
      // day, timezone, place, method, and settings. Anything else is
      // a leftover from a previous load and must not overwrite it.
      final sameDay =
          loaded.date.year == corrected.date.year &&
          loaded.date.month == corrected.date.month &&
          loaded.date.day == corrected.date.day;
      final samePlace =
          (loaded.latitude - corrected.latitude).abs() <= 0.25 &&
          (loaded.longitude - corrected.longitude).abs() <= 0.25;
      if (!sameDay ||
          !samePlace ||
          loaded.ianaTimezone != corrected.ianaTimezone ||
          loaded.methodId != corrected.methodId ||
          corrected.settingsKey != _loadedSettingsKey ||
          corrected.settingsKey != loaded.settingsKey) {
        return;
      }
      _onLoaded(corrected, manual: _loadedManual);
    });
  }

  /// Loads prayer times for the user's current location, local-first:
  /// permission, then instant on-device calculation (the repository
  /// verifies silently against the API in the background). A manual
  /// city, when set, wins over GPS.
  Future<void> loadPrayerTimes() async {
    try {
      if (state is HomeLoading) {
        AppLogger.cubitEvent(
          'HomeCubit',
          'loadPrayerTimes [ignored: already loading]',
        );
        return; // The in-flight load keeps its generation token.
      }
      final generation = ++_loadGeneration;

      AppLogger.cubitEvent('HomeCubit', 'loadPrayerTimes');
      _safeEmit(const HomeLoading());

      // A manually picked city wins over GPS until the user changes it.
      final prefs0 = await SharedPreferences.getInstance();
      if (_isStale(generation)) return;
      if (prefs0.getBool(BackgroundRescheduleService.prefsLocationManual) ==
          true) {
        final shown = await _tryShowCachedLocationTimes(generation);
        if (shown || _isStale(generation)) return;
        // Manual city failed: explicit error with retry/change-city.
        // NEVER silently fall through to GPS — that saved the GPS
        // place as the manual city under the old city's name. The
        // previous place's horizon is cancelled explicitly: the new
        // city has no valid times to adhan for.
        await _cancelStaleHorizon('manualCityFailed');
        if (_isStale(generation)) return;
        _loadedPrayerTimes = null;
        _prayerTransitionTimer?.cancel();
        _safeEmit(
          HomeError(
            message: 'manual_city_failed'.tr(),
            statusCode: null,
            manualCityFailed: true,
          ),
        );
        return;
      }
      AppLogger.cubitEmit('HomeCubit', 'HomeLoading');

      // ── Step 1: Verify location permission for this app open ───────────
      // "Allow once" grants expire with the session, so every open
      // re-checks and re-asks until a lasting grant exists.
      // Permanently-denied / service-disabled show the accept screen
      // with a settings button instead of a request loop.
      final permission = await _ensurePermission();
      if (_isStale(generation)) return;
      if (permission is! LocationPermissionGranted) {
        // Permission denied: show the permission screen only. Cached
        // times must not be presented as if they were current, and
        // the previous place's adhan horizon is cancelled (return
        // to GPS + denied must not keep the old city's adhan).
        await _cancelStaleHorizon('permissionDenied');
        if (_isStale(generation)) return;
        _loadedPrayerTimes = null;
        _prayerTransitionTimer?.cancel();
        _emitPermissionDenied(permission);
        return;
      }

      // ── Step 2: Local calculation; retry transient failures only ───────

      Failure? lastFailure;
      for (int attempt = 0; attempt < 3; attempt++) {
        if (attempt > 0) {
          final delay = Duration(seconds: 2);
          AppLogger.apiRetry(
            'homeCubit.getPrayerTimes',
            attempt: attempt + 1,
            reason: 'Retry after ${delay.inSeconds}s',
          );
          await Future.delayed(delay);
        }

        final result = await repository.getPrayerTimesForCurrentLocation();
        if (_isStale(generation)) return;
        bool succeeded = false;
        result.fold(
          (failure) {
            lastFailure = failure;
            AppLogger.apiFailure(
              'homeCubit.getPrayerTimes',
              error: failure.message,
              statusCode: failure is ServerFailure ? failure.statusCode : 500,
              durationMs: 0,
            );
          },
          (prayerTimes) {
            _onLoaded(prayerTimes, manual: false);
            succeeded = true;
          },
        );
        if (succeeded) return;
        if (lastFailure != null && !isTransientFailure(lastFailure!)) {
          break;
        }
      }

      // ── Step 3: Emit error after all retries exhausted ───────────────────

      if (!_isStale(generation)) _emitError(lastFailure);
    } catch (e, st) {
      AppLogger.exception('HomeCubit.loadPrayerTimes', e, stackTrace: st);
      if (!isClosed && state is! HomeLoaded) {
        _safeEmit(
          HomeError(
            message: e.toString().replaceFirst('Exception: ', ''),
            statusCode: null,
          ),
        );
        AppLogger.cubitError('HomeCubit', 'loadPrayerTimes exception: $e');
      }
    }
  }

  Future<void> refreshPrayerTimes() => loadPrayerTimes();

  /// After any location change (manual city picked, or return to
  /// GPS): branches on the explicit mode flag.
  ///
  /// - Manual: calculate the picked city; failure is an explicit
  ///   manual-city error (retry / change city), never a GPS fallback.
  /// - GPS: full [loadPrayerTimes] — permission check (denied shows
  ///   the permission screen, never the old manual city), then a
  ///   fresh fix and country resolution. Saved manual coordinates
  ///   were already cleared by skipWithGps, and are never read here.
  Future<void> refreshAfterLocationChange() async {
    SharedLocationService.instance.invalidateCache();
    final generation = ++_loadGeneration;
    try {
      AppLogger.cubitEvent('HomeCubit', 'refreshAfterLocationChange');
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (_isStale(generation)) return;
      final manual =
          prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ==
          true;
      if (!manual) {
        _loadedPrayerTimes = null;
        _prayerTransitionTimer?.cancel();
        _safeEmit(const HomeInitial());
        await loadPrayerTimes();
        return;
      }
      _safeEmit(const HomeLoading());
      final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      if (lat == null || lng == null) {
        await _cancelStaleHorizon('manualCityMissing');
        if (_isStale(generation)) return;
        _safeEmit(
          HomeError(
            message: 'manual_city_failed'.tr(),
            statusCode: null,
            manualCityFailed: true,
          ),
        );
        return;
      }
      final country = LocationUtils.verifiedCachedCountry(prefs, lat, lng);
      final result = await repository.getPrayerTimesForLocation(
        latitude: lat,
        longitude: lng,
        countryCode: country.isEmpty ? null : country,
        requireExactLocation: true,
        manual: true,
      );
      if (_isStale(generation)) return;
      await result.fold((_) async {
        // New manual city could not be calculated: cancel the
        // previous place's horizon explicitly.
        await _cancelStaleHorizon('manualCityFailed');
        if (_isStale(generation)) return;
        _safeEmit(
          HomeError(
            message: 'manual_city_failed'.tr(),
            statusCode: null,
            manualCityFailed: true,
          ),
        );
      }, (times) async => _onLoaded(times, manual: true));
    } catch (e, st) {
      AppLogger.exception(
        'HomeCubit.refreshAfterLocationChange',
        e,
        stackTrace: st,
      );
      if (_isStale(generation)) return;
      final prefs = await SharedPreferences.getInstance();
      final manual =
          prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ==
          true;
      if (manual) {
        await _cancelStaleHorizon('manualCityFailed');
        if (_isStale(generation)) return;
        _safeEmit(
          HomeError(
            message: 'manual_city_failed'.tr(),
            statusCode: null,
            manualCityFailed: true,
          ),
        );
      } else {
        _safeEmit(const HomeInitial());
        await loadPrayerTimes();
      }
    }
  }

  /// Delete-my-data: invalidate any in-flight load, stop timers,
  /// forget loaded times/settings and repository caches, and return
  /// to the initial state. A stale async result landing afterwards
  /// is generation-discarded and cannot resurrect the old place.
  void resetForDelete() {
    _loadGeneration++;
    _scheduleGeneration++;
    _prayerTransitionTimer?.cancel();
    _loadedPrayerTimes = null;
    _loadedSettingsKey = null;
    _loadedManual = false;
    _lastSchedulingWarningAt = null;
    _lastResumePositionCheckAt = null;
    _resumeCheckInFlight = false;
    repository.reset();
    _safeEmit(const HomeInitial());
  }

  Future<void> loadPrayerTimesForLocation({
    required double latitude,
    required double longitude,
    required bool manual,
  }) async {
    final generation = ++_loadGeneration;
    try {
      AppLogger.cubitEvent('HomeCubit', 'loadPrayerTimesForLocation');
      _safeEmit(const HomeLoading());
      AppLogger.cubitEmit('HomeCubit', 'HomeLoading [for location]');

      final result = await repository.getPrayerTimesForLocation(
        latitude: latitude,
        longitude: longitude,
        manual: manual,
      );
      if (_isStale(generation)) return;
      result.fold((failure) {
        AppLogger.apiFailure(
          'homeCubit.getPrayerTimesForLocation',
          error: failure.message,
          statusCode: failure is ServerFailure ? failure.statusCode : 500,
          durationMs: 0,
        );
        _emitError(failure);
      }, (prayerTimes) => _onLoaded(prayerTimes, manual: manual));
    } catch (e, st) {
      AppLogger.exception(
        'HomeCubit.loadPrayerTimesForLocation',
        e,
        stackTrace: st,
      );
      if (_isStale(generation)) return;
      _safeEmit(
        HomeError(
          message: e.toString().replaceFirst('Exception: ', ''),
          statusCode: null,
        ),
      );
      AppLogger.cubitError(
        'HomeCubit',
        'loadPrayerTimesForLocation exception: $e',
      );
    }
  }

  // ── Error Emission Helper ──────────────────────────────────────────────────

  /// Emits appropriate error state based on failure type and status code.
  ///
  /// Status Code Mapping:
  /// - 0: Network error (no internet)
  /// - 403: Rate limited or auth error (not permission denied)
  /// - 408: Timeout
  /// - 429: Rate limited
  /// - 500+: Server error
  /// - null: Unknown error
  void _emitError(Failure? failure) {
    if (failure == null) {
      _safeEmit(const HomeError(message: 'Unknown error', statusCode: null));
      AppLogger.cubitEmit('HomeCubit', 'HomeError [unknown]');
      return;
    }

    if (failure is! ServerFailure) {
      _safeEmit(HomeError(message: failure.message, statusCode: null));
      AppLogger.cubitEmit('HomeCubit', 'HomeError', details: failure.message);
      return;
    }

    final statusCode = failure.statusCode;
    final message = failure.message;

    // Map 403 to rate limit (NOT permission denied)
    final mappedStatus = (statusCode == 403) ? 429 : statusCode;

    _safeEmit(HomeError(message: message, statusCode: mappedStatus));
    AppLogger.cubitEmit(
      'HomeCubit',
      'HomeError',
      details: 'statusCode=$mappedStatus',
    );
  }

  // ── Prayer Transition Timer ────────────────────────────────────────────────

  /// Called when prayer times are successfully loaded.
  ///
  /// Actions:
  /// 1. Emit HomeLoaded state
  /// 2. Cache location for background tasks
  /// 3. Cache timezone for future loads
  /// 4. Schedule notifications
  /// 5. Start prayer transition timer
  Future<bool> _tryShowCachedLocationTimes(int generation) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_isStale(generation)) return false;
      final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      if (lat == null || lng == null) return false;
      final country = LocationUtils.verifiedCachedCountry(prefs, lat, lng);
      final result = await repository.getPrayerTimesForLocation(
        latitude: lat,
        longitude: lng,
        countryCode: country.isEmpty ? null : country,
        requireExactLocation: true,
        manual: true,
      );
      if (_isStale(generation)) return false;
      return result.fold((_) => false, (times) {
        _onLoaded(times, manual: true);
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  void _onLoaded(AladhanPrayerTimesModel prayerTimes, {required bool manual}) {
    if (isClosed) return;
    _loadedPrayerTimes = prayerTimes;
    _loadedManual = manual;
    _loadedSettingsKey = prayerTimes.settingsKey;
    final currentPrayer = _getCurrentPrayerName(prayerTimes);
    final prayers = prayerTimes.toHousePrayerModels(currentPrayer);

    _safeEmit(
      HomeLoaded(
        prayerTimes: prayerTimes,
        prayers: prayers,
        currentPrayerName: currentPrayer,
      ),
    );
    AppLogger.cubitEmit(
      'HomeCubit',
      'HomeLoaded',
    );

    final epoch = DataEpoch.current;
    // Fallback zone: display only. Never replace the notification
    // horizon, cached location, or stored zone under a fallback.
    if (!prayerTimes.timezoneIsFallback) {
      _scheduleNotifications(prayerTimes, epoch: epoch);
      BackgroundRescheduleService.cacheLastLocation(
        prayerTimes.latitude,
        prayerTimes.longitude,
        manual: manual,
        epoch: epoch,
      );
      _cacheTimezone(prayerTimes.ianaTimezone, epoch: epoch);
    }
    _scheduleNextPrayerTransition(prayerTimes);
  }

  Future<void> _cacheTimezone(String ianaTimezone, {int? epoch}) async {
    try {
      if (epoch != null && !DataEpoch.isCurrent(epoch)) return;
      await AppPreferences.saveString(
        TimezoneResolver.ianaTimezonePrefsKey,
        ianaTimezone,
      );
    } catch (_) {
      // Non-critical — next load will resolve timezone again
    }
  }

  /// Sets a one-shot [Timer] that fires exactly when the next prayer starts.
  /// On firing it re-emits [HomeLoaded] with the updated active prayer and
  /// immediately schedules the timer for the prayer after that.
  ///
  /// After the last prayer of the day (Isha) the timer fires at midnight+1min
  /// so [loadPrayerTimes] can recalculate for the new date.
  ///
  /// Timer delay is computed using the prayer location's timezone so that
  /// the countdown is accurate regardless of the device's local timezone.
  void _scheduleNextPrayerTransition(AladhanPrayerTimesModel prayerTimes) {
    _prayerTransitionTimer?.cancel();
    if (isClosed) return;

    // Use the prayer location's timezone for "now" — this is critical when
    // the device is in a different timezone than the prayer location.
    final location = tz.getLocation(prayerTimes.ianaTimezone);
    final now = tz.TZDateTime.now(location);

    var ishaAt = _toLocationDateTime(prayerTimes.isha, location, now);
    if (_parseMinutes(prayerTimes.isha) <= _parseMinutes(prayerTimes.maghrib)) {
      // Isha crosses midnight: tonight's Isha is tomorrow 00:xx.
      ishaAt = ishaAt.add(const Duration(days: 1));
    }
    final upcomingPrayerTimes = [
      _toLocationDateTime(prayerTimes.fajr, location, now),
      _toLocationDateTime(prayerTimes.sunrise, location, now),
      _toLocationDateTime(prayerTimes.dhuhr, location, now),
      _toLocationDateTime(prayerTimes.asr, location, now),
      _toLocationDateTime(prayerTimes.maghrib, location, now),
      ishaAt,
    ].where((t) => t.isAfter(now)).toList()..sort();

    if (upcomingPrayerTimes.isNotEmpty) {
      final next = upcomingPrayerTimes.first;
      _prayerTransitionTimer = Timer(next.difference(now), _onPrayerTransition);
    } else {
      // All prayers done for today — reload at midnight+1min in the location tz
      final midnight = tz.TZDateTime(
        location,
        now.year,
        now.month,
        now.day + 1,
        0,
        1,
      );
      _prayerTransitionTimer = Timer(midnight.difference(now), loadPrayerTimes);
    }
  }

  void _onPrayerTransition() {
    if (isClosed) return;
    final prayerTimes = _loadedPrayerTimes;
    if (prayerTimes == null || state is! HomeLoaded) return;

    final currentPrayer = _getCurrentPrayerName(prayerTimes);
    final prayers = prayerTimes.toHousePrayerModels(currentPrayer);
    _safeEmit(
      HomeLoaded(
        prayerTimes: prayerTimes,
        prayers: prayers,
        currentPrayerName: currentPrayer,
      ),
    );
    AppLogger.cubitEmit('HomeCubit', 'HomeLoaded [prayer transition]');
    _scheduleNextPrayerTransition(prayerTimes);
  }

  /// Called on app resume to immediately correct any stale prayer indicator
  /// that resulted from the Dart timer being paused while the app was backgrounded.
  void _refreshCurrentPrayer() {
    if (isClosed) return;
    final prayerTimes = _loadedPrayerTimes;
    if (prayerTimes == null) return;

    final currentPrayer = _getCurrentPrayerName(prayerTimes);
    final currentState = state;
    if (currentState is HomeLoaded &&
        currentState.currentPrayerName == currentPrayer) {
      // Prayer hasn't changed but the timer may have missed its window — reschedule.
      _scheduleNextPrayerTransition(prayerTimes);
      return;
    }
    final prayers = prayerTimes.toHousePrayerModels(currentPrayer);
    _safeEmit(
      HomeLoaded(
        prayerTimes: prayerTimes,
        prayers: prayers,
        currentPrayerName: currentPrayer,
      ),
    );
    AppLogger.cubitEmit('HomeCubit', 'HomeLoaded [app resumed]');
    _scheduleNextPrayerTransition(prayerTimes);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onResumed();
    }
  }

  void _emitPermissionDenied(LocationPermissionState permission) {
    if (isClosed) return;
    _safeEmit(
      HomePermissionDenied(
        message: permission is LocationServiceDisabled
            ? 'location_services_disabled'.tr()
            : 'permission_denied_message'.tr(),
        permanentlyDenied:
            permission is LocationPermissionDeniedForever ||
            permission is LocationServiceDisabled,
      ),
    );
    AppLogger.cubitEmit('HomeCubit', 'HomePermissionDenied');
  }

  Future<bool> _isManualLocation() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ==
        true;
  }

  /// Every return to the app re-verifies location: permission first
  /// (one-time grants may have lapsed while backgrounded, and a grant
  /// made in system settings must take effect immediately), then the
  /// current position, then day/settings freshness.
  Future<void> _onResumed() async {
    if (_resumeCheckInFlight || isClosed) return;
    _resumeCheckInFlight = true;
    final generationAtStart = _loadGeneration;
    try {
      if (await _isManualLocation()) {
        // A load started meanwhile (e.g. manual city change) wins.
        if (_loadGeneration != generationAtStart || isClosed) return;
        final loaded = _loadedPrayerTimes;
        if (loaded == null) {
          await loadPrayerTimes();
          return;
        }
        final settings = await PrayerSettingsService.load(forceReload: true);
        final sameDay = TimezoneResolver.isSameCalendarDay(
          loaded.date,
          loaded.ianaTimezone,
        );
        if (!sameDay || settings.cacheKeyFragment != _loadedSettingsKey) {
          await loadPrayerTimes();
          return;
        }
        _refreshCurrentPrayer();
        _scheduleNotifications(loaded);
        return;
      }

      final permission = await _ensurePermission();
      if (_loadGeneration != generationAtStart || isClosed) return;
      if (permission is! LocationPermissionGranted) {
        // Never keep showing another place's times as current, and
        // cancel its adhan horizon explicitly.
        await _cancelStaleHorizon('permissionDeniedOnResume');
        if (_loadGeneration != generationAtStart || isClosed) return;
        _loadedPrayerTimes = null;
        _prayerTransitionTimer?.cancel();
        _emitPermissionDenied(permission);
        return;
      }

      final loaded = _loadedPrayerTimes;
      if (loaded == null) {
        await loadPrayerTimes();
        return;
      }

      final settings = await PrayerSettingsService.load(forceReload: true);
      final sameDay = TimezoneResolver.isSameCalendarDay(
        loaded.date,
        loaded.ianaTimezone,
      );
      if (!sameDay || settings.cacheKeyFragment != _loadedSettingsKey) {
        await loadPrayerTimes();
        return;
      }

      // Same day and settings: reload only if the user actually moved.
      // Throttled: quick app-switching must not re-run GPS each time.
      final lastCheck = _lastResumePositionCheckAt;
      if (lastCheck != null &&
          DateTime.now().difference(lastCheck) < resumePositionCheckThrottle) {
        _refreshCurrentPrayer();
        return;
      }
      _lastResumePositionCheckAt = DateTime.now();
      try {
        final position = await _currentPosition();
        final movedMeters = Geolocator.distanceBetween(
          loaded.latitude,
          loaded.longitude,
          position.latitude,
          position.longitude,
        );
        if (movedMeters > resumeRelocationThresholdMeters) {
          await loadPrayerTimes();
          return;
        }
      } catch (e) {
        // Position unavailable (GPS hiccup): same-day times for the last
        // verified place stay; next resume retries the check.
        AppLogger.exception('HomeCubit.resumePositionCheck', e);
      }
      _refreshCurrentPrayer();
      _scheduleNotifications(loaded);
    } finally {
      _resumeCheckInFlight = false;
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  /// Determines which prayer is currently active based on the current time
  /// in the prayer location's timezone.
  String? _getCurrentPrayerName(AladhanPrayerTimesModel prayerTimes) {
    try {
      final location = tz.getLocation(prayerTimes.ianaTimezone);
      final now = tz.TZDateTime.now(location);
      final currentMinutes = now.hour * 60 + now.minute;

      final prayers = [
        ('fajr'.tr(), _parseMinutes(prayerTimes.fajr)),
        ('sunrise'.tr(), _parseMinutes(prayerTimes.sunrise)),
        ('dhuhr'.tr(), _parseMinutes(prayerTimes.dhuhr)),
        ('asr'.tr(), _parseMinutes(prayerTimes.asr)),
        ('maghrib'.tr(), _parseMinutes(prayerTimes.maghrib)),
        ('isha'.tr(), _parseMinutes(prayerTimes.isha)),
      ];
      // Unwrap post-midnight Maghrib/Isha (high latitudes) onto the
      // following night, and pre-Fajr "now" likewise, so 23:00 is
      // still Asr/Maghrib and 00:10 has not reached Isha yet.
      final starts = <int>[];
      for (final prayer in prayers) {
        var v = prayer.$2;
        while (starts.isNotEmpty && v <= starts.last) {
          v += 24 * 60;
        }
        starts.add(v);
      }
      var nowMin = currentMinutes;
      if (nowMin < starts.first) nowMin += 24 * 60;
      var current = prayers.last.$1;
      for (int i = 0; i < prayers.length; i++) {
        if (nowMin >= starts[i]) current = prayers[i].$1;
      }
      return current;
    } catch (_) {
      return null;
    }
  }

  int _parseMinutes(String timeStr) {
    final parts = timeStr.split(':');
    if (parts.length != 2) return 0;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return h * 60 + m;
  }

  /// Converts an "HH:mm" string into a [TZDateTime] on [now]'s date in the
  /// prayer location's timezone. This is the timezone-aware replacement for the
  /// old [_toTodayDateTime] that used the device timezone.
  tz.TZDateTime _toLocationDateTime(
    String hhmm,
    tz.Location location,
    tz.TZDateTime now,
  ) {
    final parts = hhmm.split(':');
    final h = int.tryParse(parts[0]) ?? 0;
    final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    return tz.TZDateTime(location, now.year, now.month, now.day, h, m);
  }

  /// Schedules the full platform horizon (30d Android / 8d iOS, incl. Sunrise) by local
  /// calculation. No network is involved, so this is instant and works
  /// in airplane mode.
  void _scheduleNotifications(
    AladhanPrayerTimesModel prayerTimes, {
    int? epoch,
  }) async {
    if (prayerTimes.timezoneIsFallback) return;
    final startEpoch = epoch ?? DataEpoch.current;
    final generation = ++_scheduleGeneration;
    bool superseded() =>
        generation != _scheduleGeneration ||
        !DataEpoch.isCurrent(startEpoch) ||
        isClosed;
    try {
      final prefs = await SharedPreferences.getInstance();
      final azanEnabled = prefs.getBool('azan_enabled') ?? false;
      final settings = await PrayerSettingsService.load();
      // A newer load/cancel/delete landed while preparing: this
      // (older) place must not schedule after it.
      if (superseded()) return;
      final built = BackgroundRescheduleService.buildPrayerDaysDetailed(
        latitude: prayerTimes.latitude,
        longitude: prayerTimes.longitude,
        countryCode: prayerTimes.countryCode,
        ianaTimezone: prayerTimes.ianaTimezone,
        settings: settings,
      );
      final prayerDays = built.days;
      if (built.skippedDays.isNotEmpty) {
        // Polar day(s) isolated as empty maps; the rest schedules.
        // Only a fully uncalculable horizon is a user-visible failure.
        AppLogger.exception(
          'HomeCubit.polarDaysSkipped',
          '${built.skippedDays.length} day(s) skipped',
        );
      }
      if (prayerDays.every((d) => d.isEmpty)) {
        // All-polar horizon: cancel the previous place's adhan
        // explicitly (empty-plan scheduling is guarded into
        // keeping it), then surface the failure as before.
        await BackgroundRescheduleService.cancelNotificationsIfHorizonEmpty(
          prayerDays,
          cancelNotifications: _cancelNotifications,
          shouldCancel: () => !superseded(),
        );
        if (superseded()) return;
        throw StateError('no calculable day in notification horizon');
      }
      // If today's displayed times came from the API swap, today's
      // notifications must use exactly those times, not the local calc.
      if (prayerTimes.source == 'api-verification' && prayerDays.isNotEmpty) {
        final location = tz.getLocation(prayerTimes.ianaTimezone);
        tz.TZDateTime at(String hhmm, tz.TZDateTime? after) {
          final parts = hhmm.split(':');
          var dt = tz.TZDateTime(
            location,
            prayerTimes.date.year,
            prayerTimes.date.month,
            prayerTimes.date.day,
            int.parse(parts[0]),
            int.parse(parts[1]),
          );
          // Unwrap post-midnight Maghrib/Isha onto the next night.
          while (after != null && !dt.isAfter(after)) {
            dt = dt.add(const Duration(days: 1));
          }
          return dt;
        }

        final fajrAt = at(prayerTimes.fajr, null);
        final sunriseAt = at(prayerTimes.sunrise, fajrAt);
        final dhuhrAt = at(prayerTimes.dhuhr, sunriseAt);
        final asrAt = at(prayerTimes.asr, dhuhrAt);
        final maghribAt = at(prayerTimes.maghrib, asrAt);
        final ishaAt = at(prayerTimes.isha, maghribAt);
        prayerDays[0] = {
          'Fajr': fajrAt,
          'Sunrise': sunriseAt,
          'Dhuhr': dhuhrAt,
          'Asr': asrAt,
          'Maghrib': maghribAt,
          'Isha': ishaAt,
        };
      }
      if (superseded()) return; // newer schedule/cancel/delete won
      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: prayerTimes.ianaTimezone,
        epoch: startEpoch,
      );
      AppLogger.notifSchedule(
        'AllPrayers',
        count: prayerDays.length * 6,
      );
    } catch (e, st) {
      if (superseded()) return; // stale preparation; newer intent owns it
      AppLogger.exception(
        'HomeCubit._scheduleNotifications',
        e,
        stackTrace: st,
      );
      // Surface the failure once (throttled) instead of silently
      // leaving the user without adhan notifications.
      final current = state;
      final now = DateTime.now();
      final throttled =
          _lastSchedulingWarningAt != null &&
          now.difference(_lastSchedulingWarningAt!) < const Duration(hours: 1);
      if (!isClosed &&
          !throttled &&
          current is HomeLoaded &&
          identical(current.prayerTimes, prayerTimes)) {
        _lastSchedulingWarningAt = now;
        _safeEmit(
          HomeLoaded(
            prayerTimes: current.prayerTimes,
            prayers: current.prayers,
            currentPrayerName: current.currentPrayerName,
            schedulingFailed: true,
          ),
        );
      }
    }
  }

  @override
  Future<void> close() {
    _apiCorrectionSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _prayerTransitionTimer?.cancel();
    return super.close();
  }
}
