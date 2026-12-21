import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/cubit/location_permission_state.dart';
import 'package:mosques_app/core/errors/failures.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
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

  AladhanPrayerTimesModel? _loadedPrayerTimes;
  StreamSubscription<AladhanPrayerTimesModel>? _apiCorrectionSub;
  Timer? _prayerTransitionTimer;
  String? _loadedSettingsKey;

  HomeCubit({
    required this.repository,
    required LocationPermissionCubit locationPermissionCubit,
  }) : _locationPermissionCubit = locationPermissionCubit,
       super(const HomeInitial()) {
    WidgetsBinding.instance.addObserver(this);
    // Silent API swap: when verification finds different valid times,
    // replace what is shown in place (no loading, no message) and let
    // _onLoaded reschedule notifications on the new times.
    _apiCorrectionSub = repository.apiCorrections.listen((corrected) {
      final loaded = _loadedPrayerTimes;
      if (loaded == null || state is! HomeLoaded) return;
      final sameDay =
          loaded.date.year == corrected.date.year &&
          loaded.date.month == corrected.date.month &&
          loaded.date.day == corrected.date.day;
      if (!sameDay || loaded.ianaTimezone != corrected.ianaTimezone) return;
      _onLoaded(corrected);
    });
  }

  /// Loads prayer times for the user's current location with API-first strategy.
  ///
  /// Flow:
  /// 1. Check location permission
  /// 2. Get current location
  /// 3. Fetch from Aladhan API (with 3 retries)
  /// 4. Emit HomeLoaded on success
  /// 5. Emit HomeError or HomePermissionDenied on failure
  Future<void> loadPrayerTimes() async {
    try {
      if (state is HomeLoading) {
        AppLogger.cubitEvent(
          'HomeCubit',
          'loadPrayerTimes [ignored: already loading]',
        );
        return; // Prevent duplicate loading states
      }

      AppLogger.cubitEvent('HomeCubit', 'loadPrayerTimes');
      emit(const HomeLoading());

      // A manually picked city wins over GPS until the user changes it.
      final prefs0 = await SharedPreferences.getInstance();
      if (prefs0.getBool(BackgroundRescheduleService.prefsLocationManual) ==
          true) {
        final shown = await _tryShowCachedLocationTimes();
        if (shown) return;
      }
      AppLogger.cubitEmit('HomeCubit', 'HomeLoading');

      // ── Step 1: Check location permission ───────────────────────────────

      await _locationPermissionCubit.checkPermission();
      if (_locationPermissionCubit.state is! LocationPermissionGranted) {
        AppLogger.cubitEvent('HomeCubit', 'requestPermission');
        await _locationPermissionCubit.requestPermission();
        if (_locationPermissionCubit.state is! LocationPermissionGranted) {
          // Permission denied: show the permission screen only. Cached
          // times must not be presented as if they were current.
          emit(
            HomePermissionDenied(
              message: 'permission_denied_message'.tr(),
              permanentlyDenied:
                  _locationPermissionCubit.state
                      is LocationPermissionDeniedForever,
            ),
          );
          AppLogger.cubitEmit('HomeCubit', 'HomePermissionDenied');
          return;
        }
      }

      // ── Step 2: Fetch prayer times with retries ──────────────────────────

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
            _onLoaded(prayerTimes);
            succeeded = true;
          },
        );
        if (succeeded) return;
      }

      // ── Step 3: Emit error after all retries exhausted ───────────────────

      _emitError(lastFailure);
    } catch (e, st) {
      AppLogger.exception('HomeCubit.loadPrayerTimes', e, stackTrace: st);
      if (state is! HomeLoaded) {
        emit(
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

  Future<void> refreshAfterManualLocationChange() async {
    SharedLocationService.instance.invalidateCache();
    try {
      AppLogger.cubitEvent('HomeCubit', 'refreshAfterManualLocationChange');
      emit(const HomeLoading());
      AppLogger.cubitEmit('HomeCubit', 'HomeLoading [manual location change]');

      final prefs = await SharedPreferences.getInstance();
      final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      if (lat == null || lng == null) {
        await loadPrayerTimes();
        return;
      }
      final country = prefs.getString(LocationUtils.countryCodePrefsKey) ?? '';
      final result = await repository.getPrayerTimesForLocation(
        latitude: lat,
        longitude: lng,
        countryCode: country,
      );
      result.fold((f) => _emitError(f), _onLoaded);
    } catch (e, st) {
      AppLogger.exception(
        'HomeCubit.refreshAfterManualLocationChange',
        e,
        stackTrace: st,
      );
      await loadPrayerTimes();
    }
  }

  Future<void> loadPrayerTimesForLocation({
    required double latitude,
    required double longitude,
  }) async {
    try {
      AppLogger.cubitEvent('HomeCubit', 'loadPrayerTimesForLocation');
      emit(const HomeLoading());
      AppLogger.cubitEmit('HomeCubit', 'HomeLoading [for location]');

      final result = await repository.getPrayerTimesForLocation(
        latitude: latitude,
        longitude: longitude,
      );
      result.fold((failure) {
        AppLogger.apiFailure(
          'homeCubit.getPrayerTimesForLocation',
          error: failure.message,
          statusCode: failure is ServerFailure ? failure.statusCode : 500,
          durationMs: 0,
        );
        _emitError(failure);
      }, (prayerTimes) => _onLoaded(prayerTimes));
    } catch (e, st) {
      AppLogger.exception(
        'HomeCubit.loadPrayerTimesForLocation',
        e,
        stackTrace: st,
      );
      emit(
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
      emit(const HomeError(message: 'Unknown error', statusCode: null));
      AppLogger.cubitEmit('HomeCubit', 'HomeError [unknown]');
      return;
    }

    if (failure is! ServerFailure) {
      emit(HomeError(message: failure.message, statusCode: null));
      AppLogger.cubitEmit('HomeCubit', 'HomeError', details: failure.message);
      return;
    }

    final statusCode = failure.statusCode;
    final message = failure.message;

    // Map 403 to rate limit (NOT permission denied)
    final mappedStatus = (statusCode == 403) ? 429 : statusCode;

    emit(HomeError(message: message, statusCode: mappedStatus));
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
  Future<bool> _tryShowCachedLocationTimes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      if (lat == null || lng == null) return false;
      final country = prefs.getString(LocationUtils.countryCodePrefsKey) ?? '';
      final result = await repository.getPrayerTimesForLocation(
        latitude: lat,
        longitude: lng,
        countryCode: country,
      );
      return result.fold((_) => false, (times) {
        _onLoaded(times);
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  void _onLoaded(AladhanPrayerTimesModel prayerTimes) {
    _loadedPrayerTimes = prayerTimes;
    _loadedSettingsKey = prayerTimes.settingsKey;
    final currentPrayer = _getCurrentPrayerName(prayerTimes);
    final prayers = prayerTimes.toHousePrayerModels(currentPrayer);

    emit(
      HomeLoaded(
        prayerTimes: prayerTimes,
        prayers: prayers,
        currentPrayerName: currentPrayer,
      ),
    );
    AppLogger.cubitEmit(
      'HomeCubit',
      'HomeLoaded',
      details: 'prayers loaded for ${prayerTimes.countryCode}',
    );

    _scheduleNotifications(prayerTimes);
    BackgroundRescheduleService.cacheLastLocation(
      prayerTimes.latitude,
      prayerTimes.longitude,
    );
    _cacheTimezone(prayerTimes.ianaTimezone);
    _scheduleNextPrayerTransition(prayerTimes);
  }

  Future<void> _cacheTimezone(String ianaTimezone) async {
    try {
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

    // Use the prayer location's timezone for "now" — this is critical when
    // the device is in a different timezone than the prayer location.
    final location = tz.getLocation(prayerTimes.ianaTimezone);
    final now = tz.TZDateTime.now(location);

    final upcomingPrayerTimes = [
      _toLocationDateTime(prayerTimes.fajr, location, now),
      _toLocationDateTime(prayerTimes.sunrise, location, now),
      _toLocationDateTime(prayerTimes.dhuhr, location, now),
      _toLocationDateTime(prayerTimes.asr, location, now),
      _toLocationDateTime(prayerTimes.maghrib, location, now),
      _toLocationDateTime(prayerTimes.isha, location, now),
    ].where((t) => t.isAfter(now)).toList();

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
    final prayerTimes = _loadedPrayerTimes;
    if (prayerTimes == null || state is! HomeLoaded) return;

    final currentPrayer = _getCurrentPrayerName(prayerTimes);
    final prayers = prayerTimes.toHousePrayerModels(currentPrayer);
    emit(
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
    emit(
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

  Future<void> _onResumed() async {
    final loaded = _loadedPrayerTimes;
    if (loaded == null) return;
    // New calendar day at the prayer location, or changed calculation
    // settings, means yesterday's model must not be shown or scheduled.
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

      for (int i = 0; i < prayers.length; i++) {
        final (name, startMin) = prayers[i];
        if (i < prayers.length - 1) {
          final endMin = prayers[i + 1].$2;
          if (currentMinutes >= startMin && currentMinutes < endMin) {
            return name;
          }
        } else {
          if (currentMinutes >= startMin) return name;
        }
      }
      // midnight → fajr: still within Isha's time period
      return prayers.last.$1;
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
  void _scheduleNotifications(AladhanPrayerTimesModel prayerTimes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final azanEnabled = prefs.getBool('azan_enabled') ?? false;
      final settings = await PrayerSettingsService.load();
      final prayerDays = BackgroundRescheduleService.buildPrayerDays(
        latitude: prayerTimes.latitude,
        longitude: prayerTimes.longitude,
        countryCode: prayerTimes.countryCode,
        ianaTimezone: prayerTimes.ianaTimezone,
        settings: settings,
      );
      // If today's displayed times came from the API swap, today's
      // notifications must use exactly those times, not the local calc.
      if (prayerTimes.source == 'api-verification' && prayerDays.isNotEmpty) {
        final location = tz.getLocation(prayerTimes.ianaTimezone);
        tz.TZDateTime at(String hhmm, {bool afterMaghrib = false}) {
          final parts = hhmm.split(':');
          var dt = tz.TZDateTime(
            location,
            prayerTimes.date.year,
            prayerTimes.date.month,
            prayerTimes.date.day,
            int.parse(parts[0]),
            int.parse(parts[1]),
          );
          if (afterMaghrib && !dt.isAfter(prayerDays.first['Maghrib']!)) {
            dt = dt.add(const Duration(days: 1));
          }
          return dt;
        }

        prayerDays[0] = {
          'Fajr': at(prayerTimes.fajr),
          'Sunrise': at(prayerTimes.sunrise),
          'Dhuhr': at(prayerTimes.dhuhr),
          'Asr': at(prayerTimes.asr),
          'Maghrib': at(prayerTimes.maghrib),
          'Isha': at(prayerTimes.isha, afterMaghrib: true),
        };
      }
      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: azanEnabled,
        ianaTimezone: prayerTimes.ianaTimezone,
      );
      AppLogger.notifSchedule(
        'AllPrayers',
        count: prayerDays.length * 6,
        timezone: prayerTimes.ianaTimezone,
      );
    } catch (e, st) {
      AppLogger.exception(
        'HomeCubit._scheduleNotifications',
        e,
        stackTrace: st,
      );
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
