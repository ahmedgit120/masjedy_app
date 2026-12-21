import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'azan_state.dart';

class AzanCubit extends Cubit<AzanState> {
  static const _key = 'azan_enabled';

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
    if (newValue) {
      // Azan must fire on the minute: without exact-alarm permission
      // Android 12+ silently degrades to inexact. Send the user to
      // the system page once, at the moment they enable azan.
      final canExact =
          await NotificationService.instance.canScheduleExactAlarms();
      if (!canExact) {
        await NotificationService.instance.openExactAlarmSettings();
      }
    }
    await _rescheduleWithNewPreference(newValue, prefs);
  }

  /// Reschedules the full horizon by local calculation for the last
  /// known location. No network, no unvalidated cache: times are always
  /// recomputed for today onward with the current settings.
  Future<void> _rescheduleWithNewPreference(
    bool enabled,
    SharedPreferences prefs,
  ) async {
    try {
      final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      if (lat == null || lng == null) return;
      final countryCode =
          prefs.getString(LocationUtils.countryCodePrefsKey) ?? '';
      final ianaTimezone = TimezoneResolver.fromCoordinates(lat, lng);
      final settings = await PrayerSettingsService.load();
      final prayerDays = BackgroundRescheduleService.buildPrayerDays(
        latitude: lat,
        longitude: lng,
        countryCode: countryCode,
        ianaTimezone: ianaTimezone,
        settings: settings,
      );
      await NotificationService.instance.schedulePrayerNotifications(
        prayerDays,
        azanEnabled: enabled,
        ianaTimezone: ianaTimezone,
      );
    } catch (e) {
      debugPrint('[AzanCubit] Reschedule failed: $e');
    }
  }
}
