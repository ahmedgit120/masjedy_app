import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'dart:async';

import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/data_epoch.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/shared_location_service.dart';
import 'package:mosques_app/core/services/timezone_service.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'onboarding_state.dart';

class OnboardingCubit extends Cubit<OnboardingState> {
  static const _kDone = 'onboarding_done';
  static const kCachedCityName = 'cached_city_name';
  static const kCachedCityNameAr = 'cached_city_name_ar';
  static const kCachedCountryName = 'cached_country_name';
  static const kCachedCountryNameAr = 'cached_country_name_ar';

  /// Explicit horizon cancellation on return-to-GPS (injectable
  /// for tests): the old manual city's adhan must not keep firing
  /// while GPS permission/a fix is still outstanding.
  final Future<bool> Function() _cancelNotifications;

  OnboardingCubit({Future<bool> Function()? cancelNotifications})
    : _cancelNotifications =
          cancelNotifications ??
          NotificationService.instance.cancelAllPrayerNotifications,
      super(OnboardingInitial());

  void pickCountry(CountryModel country) {
    if (isClosed || state is OnboardingSaving || state is OnboardingDone) {
      return;
    }
    emit(OnboardingCountryPicked(country));
  }

  void pickCity(CityModel city) {
    if (isClosed || state is OnboardingSaving || state is OnboardingDone) {
      return;
    }
    final current = state;
    final country = switch (current) {
      OnboardingCountryPicked(:final country) => country,
      OnboardingCityPicked(:final country) => country,
      _ => null,
    };
    if (country == null) return; // city picked before country: ignore
    emit(OnboardingCityPicked(country: country, city: city));
  }

  /// Pre-populates the picker with the previously saved country + city so the
  /// user sees their current selection when opening the change-location screen.
  Future<void> initFromCache() async {
    try {
      final countryNameEn = await AppPreferences.getString(kCachedCountryName);
      final cityNameEn = await AppPreferences.getString(kCachedCityName);

      if (countryNameEn == null) {
        AppLogger.cubitEvent('OnboardingCubit', 'initFromCache:miss');
        return;
      }

      CountryModel? country;
      for (final c in kCountries) {
        if (c.name == countryNameEn) {
          country = c;
          break;
        }
      }
      if (country == null) {
        // Do not log the cached place name: location details stay
        // out of logs entirely (AppLogger is debug-only, but still).
        AppLogger.cubitEvent('OnboardingCubit', 'initFromCache:unknownCountry');
        return;
      }

      if (cityNameEn != null) {
        CityModel? city;
        for (final c in country.cities) {
          if (c.name == cityNameEn) {
            city = c;
            break;
          }
        }
        if (city != null) {
          AppLogger.cubitEvent('OnboardingCubit', 'initFromCache:restoredCity');
          if (isClosed) return;
          emit(OnboardingCityPicked(country: country, city: city));
          return;
        }
      }

      AppLogger.cubitEvent('OnboardingCubit', 'initFromCache:restoredCountry');
      if (isClosed) return;
      emit(OnboardingCountryPicked(country));
    } catch (e, st) {
      // A cache read failure must not crash the picker; the user can
      // still pick manually from the initial state.
      AppLogger.exception('OnboardingCubit.initFromCache', e, stackTrace: st);
    }
  }

  /// Saves the selected city coordinates + country code into the same
  /// SharedPreferences keys that HomeCubit reads on startup, so the home
  /// screen loads instantly without any GPS wait.
  Future<void> confirm() async {
    final current = state;
    if (current is! OnboardingCityPicked || isClosed) return;

    // Never log the picked place or its coordinates.
    AppLogger.cubitEvent('OnboardingCubit', 'confirm');
    // Captured before the multi-write save and checked before
    // every write: delete-my-data landing mid-save must stop the
    // remaining writes (incl. the done commit marker).
    final startEpoch = DataEpoch.current;
    bool epochOk() => DataEpoch.isCurrent(startEpoch);
    SharedLocationService.instance.invalidateCache();
    emit(OnboardingSaving());

    try {
      // Manual city must resolve from its own coordinates; a
      // fallback (never the device zone) aborts the save retryably
      // instead of persisting a wrong zone for the picked city.
      await TimezoneService.ensureInitialized();
      final manualResolution = TimezoneResolver.resolve(
        latitude: current.city.lat,
        longitude: current.city.lng,
        isManual: true,
      );
      if (manualResolution.isFallback) {
        throw StateError('manual city timezone unresolved');
      }
      // Sequential writes with the done flag LAST as the commit
      // marker: SharedPreferences has no multi-key transaction, so
      // this is as atomic as it gets — a failure or process death
      // mid-save leaves onboarding not-done and the picker retryable,
      // instead of "done" with a half-saved location. (Previously
      // all writes raced in Future.wait, done flag included.)
      await BackgroundRescheduleService.cacheLastLocation(
        current.city.lat,
        current.city.lng,
        manual: true,
        epoch: startEpoch,
      );
      if (!epochOk()) throw StateError('deleted during onboarding save');
      await LocationUtils.saveManualCountry(
        current.country.code,
        current.city.lat,
        current.city.lng,
        epoch: startEpoch,
      );
      if (!epochOk()) throw StateError('deleted during onboarding save');
      await AppPreferences.saveString(
        TimezoneResolver.ianaTimezonePrefsKey,
        manualResolution.zone,
      );
      if (!epochOk()) throw StateError('deleted during onboarding save');
      await AppPreferences.saveString(kCachedCityName, current.city.name);
      if (!epochOk()) throw StateError('deleted during onboarding save');
      await AppPreferences.saveString(kCachedCityNameAr, current.city.nameAr);
      if (!epochOk()) throw StateError('deleted during onboarding save');
      await AppPreferences.saveString(kCachedCountryName, current.country.name);
      if (!epochOk()) throw StateError('deleted during onboarding save');
      await AppPreferences.saveString(
        kCachedCountryNameAr,
        current.country.nameAr,
      );
      if (!epochOk()) throw StateError('deleted during onboarding save');

      // Verify before committing: some helpers swallow write errors
      // internally, so read the essential keys back.
      final prefs = await SharedPreferences.getInstance();
      final savedOk =
          prefs.getDouble(BackgroundRescheduleService.prefsLat) != null &&
          prefs.getDouble(BackgroundRescheduleService.prefsLng) != null &&
          (prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ??
              false) &&
          prefs.getString(LocationUtils.countryCodePrefsKey) ==
              current.country.code.toUpperCase() &&
          prefs.getString(kCachedCityName) == current.city.name &&
          prefs.getString(kCachedCountryName) == current.country.name;
      if (!savedOk) {
        throw StateError('onboarding save verification failed');
      }

      if (!epochOk()) throw StateError('deleted during onboarding save');
      await AppPreferences.saveBool(_kDone, value: true);
    } catch (e, st) {
      AppLogger.exception('OnboardingCubit.confirm', e, stackTrace: st);
      // Back to the picked state so the user can retry; never leave
      // the UI stuck on Saving, and never emit after close.
      if (!isClosed) emit(current);
      return;
    }

    AppLogger.cubitEvent('OnboardingCubit', 'confirm:saved');
    _registerBackgroundTasks();
    if (isClosed) return;
    emit(OnboardingDone());
  }

  /// Skips city selection (first run) or returns to GPS after a
  /// manual city (change-location screen).
  ///
  /// Returning to GPS is a COMPLETE transition: manual coordinates,
  /// names, country+anchor, saved-at and the manual city's prayer
  /// cache are all cleared, so no screen can present the old city
  /// as the current place and savedAt is never renewed without a
  /// real fix. The next home/calendar load must pass the permission
  /// gate and take a fresh fix (resolving its country) — denied
  /// permission shows the permission screen, not the old city.
  /// First-time onboarding has nothing to clear and simply records
  /// GPS mode + done, as before.
  Future<void> skipWithGps() async {
    if (isClosed || state is OnboardingSaving || state is OnboardingDone) {
      return;
    }
    final previous = state;
    AppLogger.cubitEvent('OnboardingCubit', 'skipWithGps');
    final startEpoch = DataEpoch.current;
    bool epochOk() => DataEpoch.isCurrent(startEpoch);
    SharedLocationService.instance.invalidateCache();
    emit(OnboardingSaving());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      for (final key in const [
        kCachedCityName,
        kCachedCityNameAr,
        kCachedCountryName,
        kCachedCountryNameAr,
        BackgroundRescheduleService.prefsLat,
        BackgroundRescheduleService.prefsLng,
        BackgroundRescheduleService.prefsLocationSavedAt,
        BackgroundRescheduleService.prefsLocationStale,
        LocationUtils.countryCodePrefsKey,
        LocationUtils.anchorLatPrefsKey,
        LocationUtils.anchorLngPrefsKey,
        TimezoneResolver.ianaTimezonePrefsKey,
        'cached_prayer_times_json',
        'cached_prayer_times_saved_at',
      ]) {
        if (!epochOk()) throw StateError('deleted during return to GPS');
        await prefs.remove(key);
      }
      // Return to GPS is complete only when the old manual city's
      // adhan horizon is cancelled too — permission may be denied
      // next, or the app killed, and the old city must not keep
      // firing for up to 30 days. (First-run skip: nothing to
      // cancel, harmless no-op.)
      try {
        await _cancelNotifications();
      } catch (e) {
        AppLogger.exception('OnboardingCubit.skipCancelHorizon', e);
      }
      if (!epochOk()) throw StateError('deleted during return to GPS');
      // Manual flag, then done flag last (commit marker, as above).
      if (!epochOk()) throw StateError('deleted during return to GPS');
      await AppPreferences.saveBool(
        BackgroundRescheduleService.prefsLocationManual,
        value: false,
      );
      await prefs.reload();
      if (prefs.getBool(BackgroundRescheduleService.prefsLocationManual) !=
              false ||
          prefs.getDouble(BackgroundRescheduleService.prefsLat) != null ||
          prefs.getDouble(BackgroundRescheduleService.prefsLng) != null) {
        throw StateError('onboarding skip verification failed');
      }
      if (!epochOk()) throw StateError('deleted during return to GPS');
      await AppPreferences.saveBool(_kDone, value: true);
    } catch (e, st) {
      AppLogger.exception('OnboardingCubit.skipWithGps', e, stackTrace: st);
      if (!isClosed) emit(previous);
      return;
    }
    _registerBackgroundTasks();
    if (isClosed) return;
    emit(OnboardingDone());
  }

  /// After delete-my-data cancelled the maintenance tasks,
  /// completing onboarding again re-registers them. Best-effort:
  /// registration failure must not block entering the app (the
  /// background gate also refuses to run without onboarding/location).
  void _registerBackgroundTasks() {
    unawaited(
      BackgroundRescheduleService.registerTasks().catchError((Object e) {
        AppLogger.exception('OnboardingCubit.registerTasks', e);
      }),
    );
  }

  static Future<bool> isOnboardingDone() async =>
      (await AppPreferences.getBool(_kDone)) ?? false;
}
