import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_api_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'azan_state.dart';

class AzanCubit extends Cubit<AzanState> {
  static const _key = 'azan_enabled';
  static const _prefsLat = 'last_known_lat';
  static const _prefsLng = 'last_known_lng';

  AzanCubit() : super(const AzanState()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    emit(AzanState(isAzanEnabled: prefs.getBool(_key) ?? false));
  }

  Future<void> toggleAzan() async {
    final newValue = !state.isAzanEnabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, newValue);
    emit(AzanState(isAzanEnabled: newValue));
    await _rescheduleWithNewPreference(newValue, prefs);
  }

  /// Recalculates today's and tomorrow's prayer times from the cached location
  /// and reschedules all notifications using the correct audio for [enabled].
  /// Uses the cached IANA timezone to convert times correctly.
  Future<void> _rescheduleWithNewPreference(
    bool enabled,
    SharedPreferences prefs,
  ) async {
    try {
      final lat = prefs.getDouble(_prefsLat);
      final lng = prefs.getDouble(_prefsLng);
      if (lat == null || lng == null) return;

      // Read cached country code and timezone — no network calls here.
      final countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? 'US';
      final ianaTimezone =
          prefs.getString(TimezoneResolver.ianaTimezonePrefsKey) ??
          TimezoneResolver.fromCountryCode(countryCode);

      final location = tz.getLocation(ianaTimezone);
      final todayCalcDate = TimezoneResolver.todayAt(ianaTimezone);
      final tomorrowCalcDate = todayCalcDate.add(const Duration(days: 1));

      // Try to load cached prayer times for today
      final cached = await PrayerCacheService.loadCachedPrayerTimes();

      Map<String, DateTime> buildDayMap(
        DateTime calcDate,
        AladhanPrayerTimesModel times,
      ) {
        tz.TZDateTime toSchedule(String hhmm) {
          final parts = hhmm.split(':');
          final h = int.tryParse(parts[0]) ?? 0;
          final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
          return tz.TZDateTime(
            location,
            calcDate.year,
            calcDate.month,
            calcDate.day,
            h,
            m,
          );
        }

        return {
          'Fajr': toSchedule(times.fajr),
          'Dhuhr': toSchedule(times.dhuhr),
          'Asr': toSchedule(times.asr),
          'Maghrib': toSchedule(times.maghrib),
          'Isha': toSchedule(times.isha),
        };
      }

      final todayMap = cached != null
          ? buildDayMap(todayCalcDate, cached)
          : buildDayMap(
              todayCalcDate,
              AladhanPrayerTimesModel.fromPrayerCalculationResult(
                result: AdhanPrayerService.calculatePrayerTimesSync(
                  latitude: lat,
                  longitude: lng,
                  countryCode: countryCode,
                  ianaTimezone: ianaTimezone,
                  date: todayCalcDate,
                ),
                latitude: lat,
                longitude: lng,
                countryCode: countryCode,
                date: todayCalcDate,
              ),
            );

      // Try fetching tomorrow's times from API, falling back to local calculation if it fails
      AladhanPrayerTimesModel tomorrowModel;
      try {
        tomorrowModel = await PrayerApiService.fetchPrayerTimes(
          latitude: lat,
          longitude: lng,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: tomorrowCalcDate,
        );
      } catch (e) {
        debugPrint(
          '[AzanCubit] Failed to fetch tomorrow prayer times from API, falling back to local calculation: $e',
        );
        final tomorrowResult = AdhanPrayerService.calculatePrayerTimesSync(
          latitude: lat,
          longitude: lng,
          countryCode: countryCode,
          ianaTimezone: ianaTimezone,
          date: tomorrowCalcDate,
        );
        tomorrowModel = AladhanPrayerTimesModel.fromPrayerCalculationResult(
          result: tomorrowResult,
          latitude: lat,
          longitude: lng,
          countryCode: countryCode,
          date: tomorrowCalcDate,
        );
      }

      final tomorrowMap = buildDayMap(tomorrowCalcDate, tomorrowModel);

      await NotificationService.instance.schedulePrayerNotifications(
        [todayMap, tomorrowMap],
        azanEnabled: enabled,
        ianaTimezone: ianaTimezone,
      );
    } catch (_) {
      // Fail silently — existing notifications remain until next app open.
    }
  }
}
