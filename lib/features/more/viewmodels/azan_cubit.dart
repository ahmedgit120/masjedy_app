import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'azan_state.dart';

class AzanCubit extends Cubit<AzanState> {
  static const _key = 'azan_enabled';

  AzanCubit() : super(const AzanState()) {
    _loadFuture = _load();
  }

  late final Future<void> _loadFuture;
  bool _loaded = false;
  int _generation = 0;
  bool _toggling = false;

  /// Taps that arrived while a toggle was in flight. Only parity
  /// matters: an even number cancels out, an odd number means one
  /// more flip is owed. Rapid taps are never swallowed and never
  /// race two reschedules against each other.
  int _queuedTaps = 0;

  Future<void> _load() async {
    final generation = _generation;
    try {
      final prefs = await SharedPreferences.getInstance();
      _loaded = true;
      if (isClosed || generation != _generation) return;
      emit(AzanState(isAzanEnabled: prefs.getBool(_key) ?? false));
    } catch (e, st) {
      _loaded = true;
      AppLogger.exception('AzanCubit.load', e, stackTrace: st);
    }
  }

  /// Re-read the stored value (the adhan-sound picker syncs the
  /// toggle when a voice / sound-only is chosen there).
  Future<void> reload() async {
    _generation++;
    _loaded = false;
    _loadFuture = _load();
    await _loadFuture;
  }

  /// Delete-my-data: back to the first-run default; a load landing
  /// afterwards cannot restore the deleted preference.
  void resetForDelete() {
    _generation++;
    _queuedTaps = 0;
    if (!isClosed) emit(const AzanState());
  }

  Future<void> toggleAzan() async {
    if (isClosed) return;
    if (_toggling) {
      _queuedTaps++;
      return;
    }
    _toggling = true;
    try {
      // A tap before the initial load finishes must flip the stored
      // value, not the default false — and must not be overwritten
      // by the load's emit landing afterwards.
      if (!_loaded) await _loadFuture;
      do {
        _queuedTaps = 0;
        await _toggleOnce();
        // Taps queued during _toggleOnce: flip again only if odd.
      } while (!isClosed && _queuedTaps.isOdd);
    } finally {
      _toggling = false;
      _queuedTaps = 0;
    }
  }

  Future<void> _toggleOnce() async {
    try {
      final newValue = !state.isAzanEnabled;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, newValue);
      if (!isClosed) emit(AzanState(isAzanEnabled: newValue));
      if (newValue) {
        // Enabling azan is the explicit user action where a denied
        // notification permission is actionable: request it if the
        // system will still show the dialog, otherwise open the
        // app's system settings page. Without this the toggle would
        // silently schedule notifications that can never appear.
        var enabled = await NotificationService.instance
            .areNotificationsEnabled();
        if (!enabled) {
          enabled = await NotificationService.instance
              .requestNotificationPermissionOrOpenSettings();
        }
        if (enabled) {
          // Azan must fire on the minute: without exact-alarm
          // permission Android 12+ silently degrades to inexact.
          // Send the user to the system page once, at the moment
          // they enable azan. Skipped while notifications are off,
          // so the user is not bounced through two settings pages.
          final canExact = await NotificationService.instance
              .canScheduleExactAlarms();
          if (!canExact) {
            await NotificationService.instance.openExactAlarmSettings();
          }
        }
      }
      // Unified reschedule path (same as background maintenance and
      // prayer-settings changes): fresh location/country handling,
      // current settings, and today's API-verified times preserved.
      // The old local copy recomputed from cached coordinates only
      // and could overwrite API-verified times / a travelled-to
      // country's method. It reads the azan preference just saved.
      final ok = await BackgroundRescheduleService.rescheduleNow();
      if (!ok) {
        AppLogger.exception(
          'AzanCubit.reschedule',
          'rescheduleNow reported failure; existing horizon kept',
        );
      }
    } catch (e, st) {
      AppLogger.exception('AzanCubit.toggleAzan', e, stackTrace: st);
    }
  }
}
