import 'dart:io';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/favorite/repo/favorite_repo.dart';
import '../calendar/hijri_calendar.dart';
import '../calendar/share_temp_cleanup.dart';
import 'notification_service.dart';
import 'prayer_settings_service.dart';
import 'shared_location_service.dart';

/// "Delete my data from this device": wipes saved location, caches,
/// favorites, settings and scheduled notifications. Nothing leaves the
/// device; there is no account or server copy to delete.
class DeleteMyDataService {
  DeleteMyDataService._();

  static Future<void> deleteAll({
    Future<void> Function()? cancelNotifications,
    // Injectable share-temp roots for tests; null = platform roots.
    Directory? shareTempRoot,
    Directory? shareCacheRoot,
  }) async {
    // Cancel first so no adhan fires for a place the user just erased.
    try {
      await (cancelNotifications ??
          NotificationService.instance.cancelAllPrayerNotifications)();
    } catch (_) {
      // Continue wiping local data even if the plugin is unavailable.
    }
    SharedLocationService.instance.invalidateCache();
    PrayerSettingsService.invalidateCache();
    HijriOffsetService.invalidateCache();
    // share_plus materialises every shared PNG/PDF under
    // <temp>/<UUID>/masjedy-*.png|pdf (plus cache/share_plus on
    // Android) and never deletes it. Those are copies of the user's
    // prayer times, so delete-my-data removes exactly our files
    // there — other apps'/plugins' temp files stay untouched.
    try {
      if (shareTempRoot != null || shareCacheRoot != null) {
        await ShareTempCleanup.clean(
          tempRoot: shareTempRoot,
          cacheRoot: shareCacheRoot,
        );
      } else {
        await ShareTempCleanup.cleanPlatformShareTemp();
      }
    } catch (_) {}
    try {
      if (Hive.isBoxOpen(FavoriteRepo.boxName)) {
        await Hive.box<Map>(FavoriteRepo.boxName).clear();
      } else {
        final box = await Hive.openBox<Map>(FavoriteRepo.boxName);
        await box.clear();
      }
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await prefs.reload();
  }
}
