import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/data/cities_data.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/shared_location_service.dart';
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

  OnboardingCubit() : super(OnboardingInitial());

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
    SharedLocationService.instance.invalidateCache();
    emit(OnboardingSaving());

    try {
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
      );
      await LocationUtils.saveManualCountry(
        current.country.code,
        current.city.lat,
        current.city.lng,
      );
      await AppPreferences.saveString(
        TimezoneResolver.ianaTimezonePrefsKey,
        TimezoneResolver.fromCoordinates(current.city.lat, current.city.lng),
      );
      await AppPreferences.saveString(kCachedCityName, current.city.name);
      await AppPreferences.saveString(kCachedCityNameAr, current.city.nameAr);
      await AppPreferences.saveString(kCachedCountryName, current.country.name);
      await AppPreferences.saveString(
        kCachedCountryNameAr,
        current.country.nameAr,
      );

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

      await AppPreferences.saveBool(_kDone, value: true);
    } catch (e, st) {
      AppLogger.exception('OnboardingCubit.confirm', e, stackTrace: st);
      // Back to the picked state so the user can retry; never leave
      // the UI stuck on Saving, and never emit after close.
      if (!isClosed) emit(current);
      return;
    }

    AppLogger.cubitEvent('OnboardingCubit', 'confirm:saved');
    if (isClosed) return;
    emit(OnboardingDone());
  }

  /// Skips city selection and lets HomeCubit fall through to GPS on first load.
  Future<void> skipWithGps() async {
    if (isClosed || state is OnboardingSaving || state is OnboardingDone) {
      return;
    }
    final previous = state;
    AppLogger.cubitEvent('OnboardingCubit', 'skipWithGps');
    SharedLocationService.instance.invalidateCache();
    emit(OnboardingSaving());
    try {
      // Returning to GPS: the manually picked city's names must not
      // survive and later be shown/shared as the GPS place's name.
      for (final key in const [
        kCachedCityName,
        kCachedCityNameAr,
        kCachedCountryName,
        kCachedCountryNameAr,
      ]) {
        await AppPreferences.remove(key);
      }
      // Manual flag first, done flag last (commit marker, as above).
      await AppPreferences.saveBool(
        BackgroundRescheduleService.prefsLocationManual,
        value: false,
      );
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(BackgroundRescheduleService.prefsLocationManual) !=
          false) {
        throw StateError('onboarding skip verification failed');
      }
      await AppPreferences.saveBool(_kDone, value: true);
    } catch (e, st) {
      AppLogger.exception('OnboardingCubit.skipWithGps', e, stackTrace: st);
      if (!isClosed) emit(previous);
      return;
    }
    if (isClosed) return;
    emit(OnboardingDone());
  }

  static Future<bool> isOnboardingDone() async =>
      (await AppPreferences.getBool(_kDone)) ?? false;
}
