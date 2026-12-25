import 'dart:async';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/app_lock/app_lock_service.dart';
import '../../features/favorite/repo/favorite_repo.dart';
import '../calendar/calendar_location_context.dart';
import '../calendar/hijri_calendar.dart';
import '../calendar/share_temp_cleanup.dart';
import '../utils/location_utils.dart';
import 'background_reschedule_service.dart';
import 'home_widget_service.dart';
import 'data_epoch.dart';
import 'notification_service.dart';
import 'prayer_settings_service.dart';
import 'shared_location_service.dart';

/// Structured outcome of delete-my-data: every step reports its own
/// success so the UI never shows a success message for a partial
/// wipe, and a retry knows what remains.
class DeleteMyDataResult {
  final bool backgroundTasksCancelled;
  final bool notificationsCancelled;
  final bool shareTempCleaned;
  final bool favoritesCleared;
  final bool imageCacheCleared;
  final bool preferencesCleared;

  /// Native app-lock stores cleared (QA-C2): Android prefs +
  /// alarms + overlay service; iOS App Group selection/shield/
  /// schedules. False means apps may still lock after the wipe —
  /// reported as a partial failure, never hidden.
  final bool appLockCleared;

  const DeleteMyDataResult({
    required this.backgroundTasksCancelled,
    required this.notificationsCancelled,
    required this.shareTempCleaned,
    required this.favoritesCleared,
    required this.imageCacheCleared,
    required this.preferencesCleared,
    this.appLockCleared = true,
  });

  bool get isComplete =>
      backgroundTasksCancelled &&
      notificationsCancelled &&
      shareTempCleaned &&
      favoritesCleared &&
      imageCacheCleared &&
      preferencesCleared &&
      appLockCleared;

  List<String> get failedSteps => [
    if (!backgroundTasksCancelled) 'backgroundTasks',
    if (!notificationsCancelled) 'notifications',
    if (!shareTempCleaned) 'shareTemp',
    if (!favoritesCleared) 'favorites',
    if (!imageCacheCleared) 'imageCache',
    if (!preferencesCleared) 'preferences',
    if (!appLockCleared) 'appLock',
  ];
}

/// "Delete my data from this device": wipes saved location, caches,
/// favorites, settings, mosque-photo caches and scheduled
/// notifications, cancels background maintenance, and returns the
/// app to a first-run state (the UI coordinator resets live cubits
/// and navigates to onboarding). Nothing leaves the device; there
/// is no account or server copy to delete.
///
/// Order matters:
/// 1. Bump the data epoch first, so async work started before the
///    delete cannot write results back after the wipe.
/// 2. Cancel WorkManager (periodic + one-off) so maintenance cannot
///    rewrite location/notifications mid-wipe; its gate also refuses
///    to run without onboarding/location.
/// 3. Cancel notifications. Stored signatures are removed ONLY on
///    confirmed cancellation (inside NotificationService); if
///    cancellation fails, the signature record is preserved across
///    the preferences wipe so a retry can still find those IDs.
/// 4. Clear the native app-lock stores (QA-C2), share-temp copies,
///    Hive favorites (+ compact), mosque
///    photo disk/memory caches, then all preferences.
class DeleteMyDataService {
  DeleteMyDataService._();

  static const _signaturesKey = 'scheduled_notification_signatures_v1';

  /// In-flight wipe, shared by concurrent callers: a second
  /// delete started while one is running (double tap, second
  /// dialog) joins the same wipe instead of racing it — two
  /// interleaved wipes could resurrect signatures/preferences
  /// the other just cleared.
  static Future<DeleteMyDataResult>? _inFlight;

  static bool get isDeleting => _inFlight != null;

  static Future<DeleteMyDataResult> deleteAll({
    Future<bool> Function()? cancelNotifications,
    Future<bool> Function()? cancelBackgroundTasks,
    Future<void> Function()? clearImageCache,
    Future<void> Function()? clearWidgetPayload,
    Future<bool> Function()? clearAppLock,
    // Injectable share-temp roots for tests; null = platform roots.
    Directory? shareTempRoot,
    Directory? shareCacheRoot,
  }) {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;
    final future = _deleteAll(
      cancelNotifications: cancelNotifications,
      cancelBackgroundTasks: cancelBackgroundTasks,
      clearImageCache: clearImageCache,
      clearWidgetPayload: clearWidgetPayload,
      clearAppLock: clearAppLock,
      shareTempRoot: shareTempRoot,
      shareCacheRoot: shareCacheRoot,
    );
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    }).ignore();
    return future;
  }

  static Future<DeleteMyDataResult> _deleteAll({
    Future<bool> Function()? cancelNotifications,
    Future<bool> Function()? cancelBackgroundTasks,
    Future<void> Function()? clearImageCache,
    Future<void> Function()? clearWidgetPayload,
    Future<bool> Function()? clearAppLock,
    Directory? shareTempRoot,
    Directory? shareCacheRoot,
  }) async {
    DataEpoch.bump();

    var backgroundOk = false;
    try {
      backgroundOk =
          await (cancelBackgroundTasks ??
              BackgroundRescheduleService.cancelTasks)();
    } catch (_) {
      backgroundOk = false;
    }

    // Preserve signatures if cancellation cannot be confirmed.
    String? preservedSignatures;
    var notificationsOk = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      preservedSignatures = prefs.getString(_signaturesKey);
      notificationsOk =
          await (cancelNotifications ??
              NotificationService.instance.cancelAllPrayerNotifications)();
    } catch (_) {
      notificationsOk = false;
    }
    if (notificationsOk) preservedSignatures = null;

    // Widget payload clear is unconditional: cancelAll clears it
    // on its normal path, but if cancellation threw (or an
    // injected cancel bypassed NotificationService) the payload
    // — including the iOS App Group copy prefs.clear() cannot
    // reach — would keep showing the deleted place's times.
    // HomeWidgetService.clear is best-effort and never throws.
    try {
      await (clearWidgetPayload ?? HomeWidgetService.clear)();
    } catch (_) {}

    // Native app-lock clear (QA-C2): the Dart prefs wipe cannot
    // reach the Android lock prefs/alarm or the iOS App Group
    // selection/shield/schedules, so without this step the wipe
    // left chosen apps still locking with the selection retained.
    // Runs before the prefs wipe so a failure is reported while
    // the settings that describe the lock still exist for retry.
    var appLockOk = false;
    try {
      appLockOk = await (clearAppLock ?? AppLockService().clearAll)();
    } catch (_) {
      appLockOk = false;
    }

    // In-memory caches (live cubit state is reset by the UI
    // coordinator, which owns those objects).
    SharedLocationService.instance.reset();
    PrayerSettingsService.invalidateCache();
    HijriOffsetService.invalidateCache();
    LocationUtils.resetCaches();
    CalendarLocationContext.resetFreshCheck();
    NotificationService.instance.resetDiagnostics();

    var shareOk = true;
    try {
      if (shareTempRoot != null || shareCacheRoot != null) {
        await ShareTempCleanup.clean(
          tempRoot: shareTempRoot,
          cacheRoot: shareCacheRoot,
        );
      } else {
        await ShareTempCleanup.cleanPlatformShareTemp();
      }
    } catch (_) {
      shareOk = false;
    }

    var favoritesOk = true;
    // Zone guard like the image cache below: Hive's openBox can
    // surface errors through zone callbacks that escape a plain
    // try/catch (observed in tests with Hive uninitialized);
    // they must mark this step failed, never crash the wipe.
    await runZonedGuarded(() async {
      try {
        final box = Hive.isBoxOpen(FavoriteRepo.boxName)
            ? Hive.box<Map>(FavoriteRepo.boxName)
            : await Hive.openBox<Map>(FavoriteRepo.boxName);
        await box.clear();
        await box.compact();
      } catch (_) {
        favoritesOk = false;
      }
    }, (_, _) => favoritesOk = false);

    var imageOk = true;
    // Zone guard: DefaultCacheManager's constructor starts async
    // file-system work whose errors can escape a plain try/catch
    // (e.g. missing path_provider in a background isolate); they
    // must mark this step failed, never crash the wipe.
    await runZonedGuarded(() async {
      try {
        if (clearImageCache != null) {
          await clearImageCache();
        } else {
          // Mosque photos are implicit location data (places near
          // the user): empty the disk cache CachedNetworkImage uses
          // and Flutter's in-memory image cache.
          await DefaultCacheManager().emptyCache();
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
        }
      } catch (_) {
        imageOk = false;
      }
    }, (_, _) => imageOk = false);

    var prefsOk = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      await prefs.reload();
      if (preservedSignatures != null) {
        // Cancellation was not confirmed: keep the signature record
        // (and only it) so a retry can cancel those notifications.
        await prefs.setString(_signaturesKey, preservedSignatures);
      }
    } catch (_) {
      prefsOk = false;
    }

    return DeleteMyDataResult(
      backgroundTasksCancelled: backgroundOk,
      notificationsCancelled: notificationsOk,
      shareTempCleaned: shareOk,
      favoritesCleared: favoritesOk,
      imageCacheCleared: imageOk,
      preferencesCleared: prefsOk,
      appLockCleared: appLockOk,
    );
  }
}
