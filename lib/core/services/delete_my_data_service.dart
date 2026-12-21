import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/favorite/repo/favorite_repo.dart';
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
