import 'package:shared_preferences/shared_preferences.dart';
import 'package:mosques_app/core/services/prayer_api_service.dart';
import 'package:mosques_app/core/services/prayer_cache_service.dart';
import 'package:mosques_app/core/services/adhan_prayer_service.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import '../models/prayer_notification_config.dart';
import 'prayer_notification_scheduler.dart';
import 'app_logger.dart';

/// Service for syncing and prefetching prayer times.
///
/// Responsibilities:
/// - Fetch fresh prayer times from API when internet is available
/// - Prefetch multiple days of prayer times ahead
/// - Schedule notifications for prefetched data
/// - Run as background task periodically
/// - Handle location changes
///
/// Multi-day strategy:
/// - When online: fetch 30+ days from API
/// - When offline: use calculated times for future dates
/// - Always maintain cache for resilience
class PrayerSyncService {
  static const String _serviceName = 'PrayerSyncService';
  static const String _lastSyncKey = 'prayer_last_sync_time';
  static const String _lastLocationKey = 'prayer_last_location';

  final PrayerNotificationScheduler notificationScheduler;
  final SharedPreferences prefs;

  /// Minimum hours between syncs (avoid hammering API)
  static const int minSyncIntervalHours = 6;

  /// Number of days to prefetch
  static const int prefetchDays = 30;

  PrayerSyncService({required this.notificationScheduler, required this.prefs});

  /// Sync and schedule notifications for prayer times.
  ///
  /// This is the main orchestration method that:
  /// 1. Checks if sync is needed (time-based throttle)
  /// 2. Detects location changes
  /// 3. Fetches fresh prayer times (if online)
  /// 4. Schedules notifications for multiple days
  /// 5. Persists state for recovery
  Future<void> syncAndScheduleNotifications({
    required String country,
    required String? city,
    required double? latitude,
    required double? longitude,
    required String timezone,
    required PrayerNotificationConfig notificationConfig,
    bool forceSync = false,
  }) async {
    try {
      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Starting sync and schedule',
      );

      if (!forceSync && !_shouldSync()) {
        AppLogger.perfMeasure(
          _serviceName,
          durationMs: 0,
          details: 'Skipping sync (throttled by interval)',
        );
        return;
      }

      final locationKey = '$country:${city ?? ''}';
      final lastLocation = prefs.getString(_lastLocationKey);
      final locationChanged =
          lastLocation != null && lastLocation != locationKey;

      if (locationChanged) {
        AppLogger.perfMeasure(
          _serviceName,
          durationMs: 0,
          details: 'Location changed, clearing old notifications',
        );
        await notificationScheduler.cancelForLocation(lastLocation);
      }

      final startDate = TimezoneResolver.todayAt(timezone);
      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Fetching prayer times from $startDate for $prefetchDays days',
      );

      final prayerTimesList = await _fetchPrayerTimesBatch(
        country: country,
        city: city,
        latitude: latitude,
        longitude: longitude,
        timezone: timezone,
        days: prefetchDays,
      );

      if (prayerTimesList.isEmpty) {
        AppLogger.perfMeasure(
          _serviceName,
          durationMs: 0,
          details: 'No prayer times available after sync/prefetch',
        );
        return;
      }

      prayerTimesList.sort((a, b) => a.date.compareTo(b.date));

      await notificationScheduler.scheduleMultipleDays(
        prayerTimesList: prayerTimesList,
        config: notificationConfig,
        locationKey: locationKey,
      );

      await prefs.setString(_lastSyncKey, DateTime.now().toIso8601String());
      await prefs.setString(_lastLocationKey, locationKey);

      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Synced and scheduled ${prayerTimesList.length} days',
      );
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  Future<List<AladhanPrayerTimesModel>> _fetchPrayerTimesBatch({
    required String country,
    required String? city,
    required double? latitude,
    required double? longitude,
    required String timezone,
    required int days,
  }) async {
    final results = <AladhanPrayerTimesModel>[];
    final startDate = TimezoneResolver.todayAt(timezone);

    for (var index = 0; index < days; index++) {
      final date = startDate.add(Duration(days: index));

      try {
        final apiResult = await PrayerApiService.fetchPrayerTimes(
          latitude: latitude ?? 0.0,
          longitude: longitude ?? 0.0,
          altitude: 0,
          countryCode: country,
          ianaTimezone: timezone,
          date: date,
        );
        results.add(apiResult);
      } catch (e) {
        AppLogger.perfMeasure(
          _serviceName,
          durationMs: 0,
          details:
              'API fetch failed for $date: $e, falling back to local calculation',
        );
        try {
          final calcResult = AdhanPrayerService.calculatePrayerTimesSync(
            latitude: latitude ?? 0.0,
            longitude: longitude ?? 0.0,
            countryCode: country,
            ianaTimezone: timezone,
            date: date,
          );
          results.add(
            AladhanPrayerTimesModel.fromPrayerCalculationResult(
              result: calcResult,
              latitude: latitude ?? 0.0,
              longitude: longitude ?? 0.0,
              countryCode: country,
              date: date,
            ),
          );
        } catch (fallbackError) {
          AppLogger.perfMeasure(
            _serviceName,
            durationMs: 0,
            details: 'Local fallback failed for $date: $fallbackError',
          );
        }
      }
    }

    if (results.isNotEmpty) {
      await PrayerCacheService.saveMultipleDayPrayerTimes(
        prayerTimes: results,
        countryCode: country,
        ianaTimezone: timezone,
      );
    }

    return results;
  }

  /// Called when app detects internet connection
  /// Attempts to sync and refresh notifications
  Future<void> onInternetConnected({
    required String country,
    required String? city,
    required double? latitude,
    required double? longitude,
    required String timezone,
    required PrayerNotificationConfig notificationConfig,
  }) async {
    AppLogger.perfMeasure(
      _serviceName,
      durationMs: 0,
      details: 'Internet connected, syncing prayer times',
    );

    await syncAndScheduleNotifications(
      country: country,
      city: city,
      latitude: latitude,
      longitude: longitude,
      timezone: timezone,
      notificationConfig: notificationConfig,
      forceSync: true,
    );
  }

  /// Refresh notifications only (without syncing from API)
  /// Useful if prayer times settings changed
  Future<void> refreshNotificationsOnly({
    required List<AladhanPrayerTimesModel> prayerTimes,
    required PrayerNotificationConfig notificationConfig,
    required String locationKey,
  }) async {
    try {
      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Refreshing notifications only',
      );

      await notificationScheduler.scheduleMultipleDays(
        prayerTimesList: prayerTimes,
        config: notificationConfig,
        locationKey: locationKey,
      );

      AppLogger.perfMeasure(
        _serviceName,
        durationMs: 0,
        details: 'Refreshed notifications',
      );
    } catch (e) {
      AppLogger.exception(_serviceName, e, stackTrace: StackTrace.current);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Private helpers
  // ─────────────────────────────────────────────────────────────────────────

  /// Check if enough time has passed since last sync
  bool _shouldSync() {
    final lastSyncStr = prefs.getString(_lastSyncKey);
    if (lastSyncStr == null) {
      return true; // Never synced, do it now
    }

    try {
      final lastSync = DateTime.parse(lastSyncStr);
      final hoursSinceSync = DateTime.now().difference(lastSync).inHours;
      return hoursSinceSync >= minSyncIntervalHours;
    } catch (e) {
      return true; // Invalid timestamp, sync anyway
    }
  }

  /// Clear sync history (useful for testing or forced refresh)
  Future<void> clearSyncHistory() async {
    await prefs.remove(_lastSyncKey);
    await prefs.remove(_lastLocationKey);
  }
}
