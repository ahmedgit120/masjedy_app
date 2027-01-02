import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/cubit/location_permission_cubit.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';
import 'package:mosques_app/core/services/initialization_guard.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/core/services/prayer_notification_config.dart';
import 'package:mosques_app/core/services/prayer_settings_service.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

/// Programmatic device-scenario simulations for the timezone-change
/// path, added 2026-12-22 in the isolated tree only.
///
/// What is real here: the Dart registration contract
/// (registerTasks/cancelTasks against a fake WorkmanagerPlatform),
/// the Dart reschedule leg after a simulated travel fix / manual
/// city (rescheduleNow with its documented injectables), the
/// notification plan under a clock jump, the Java/manifest source
/// exactness, and the raw-sound inventory.
///
/// What is modelled, not real: Android's enqueueUniqueWork
/// REPLACE/KEEP/cancel semantics (the fake below mirrors the
/// documented platform behaviour for the two unique names), and
/// broadcast delivery itself. No Android device/emulator is
/// available in this environment, so TIME_SET / TIMEZONE_CHANGED
/// delivery, WorkManager actually running the worker in Doze/OEM
/// conditions, AlarmManager movement, and adhan playback remain
/// Not Verified on hardware.
class _FakeWorkmanagerPlatform extends WorkmanagerPlatform {
  final oneOffCalls = <Map<String, Object?>>[];
  final periodicCalls = <Map<String, Object?>>[];
  final cancelled = <String>[];

  /// uniqueName -> taskName, mirroring Android unique-work state.
  final pendingUnique = <String, String>{};
  bool failPeriodicOnce = false;

  /// Mirrors TimeChangeReceiver.onReceive + Android
  /// enqueueUniqueWork(REPLACE): only the two protected actions
  /// enqueue, under the same unique name Dart registers, so a
  /// TIME_SET + TIMEZONE_CHANGED pair coalesces into one pending
  /// run. The Java/manifest exactness test below ties this model
  /// to the shipped source.
  bool simulateReceiverBroadcast(String? action) {
    if (action != 'android.intent.action.TIME_SET' &&
        action != 'android.intent.action.TIMEZONE_CHANGED') {
      return false;
    }
    pendingUnique[BackgroundRescheduleService.oneOffUniqueName] =
        BackgroundRescheduleService.oneOffTaskName;
    return true;
  }

  @override
  Future<void> registerOneOffTask(
    String uniqueName,
    String taskName, {
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    OutOfQuotaPolicy? outOfQuotaPolicy,
  }) async {
    oneOffCalls.add({
      'uniqueName': uniqueName,
      'taskName': taskName,
      'inputData': inputData,
      'initialDelay': initialDelay,
      'networkType': constraints?.networkType,
      'policy': existingWorkPolicy,
    });
    // REPLACE (the only policy registerTasks uses): supersedes
    // any pending receiver-enqueued run under the same name.
    pendingUnique[uniqueName] = taskName;
  }

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
  }) async {
    periodicCalls.add({
      'uniqueName': uniqueName,
      'taskName': taskName,
      'frequency': frequency,
      'networkType': constraints?.networkType,
      'policy': existingWorkPolicy,
    });
    if (failPeriodicOnce) {
      failPeriodicOnce = false;
      throw StateError('simulated periodic registration failure');
    }
    // KEEP: an existing periodic task is left untouched.
    pendingUnique.putIfAbsent(uniqueName, () => taskName);
  }

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    cancelled.add(uniqueName);
    pendingUnique.remove(uniqueName);
  }
}

class _Gateway implements LocationPermissionGateway {
  _Gateway(this.check);
  final LocationPermission check;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => check;
  @override
  Future<LocationPermission> requestPermission() async => check;
}

Position _pos(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime.now(),
  accuracy: 50,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Future<void> _seed({
  required bool manual,
  double lat = 30.0444, // Cairo
  double lng = 31.2357,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('onboarding_done', true);
  await prefs.setDouble(BackgroundRescheduleService.prefsLat, lat);
  await prefs.setDouble(BackgroundRescheduleService.prefsLng, lng);
  await prefs.setBool(BackgroundRescheduleService.prefsLocationManual, manual);
  await prefs.setInt(
    BackgroundRescheduleService.prefsLocationSavedAt,
    DateTime.now().millisecondsSinceEpoch,
  );
  await prefs.setString(LocationUtils.countryCodePrefsKey, 'EG');
  await prefs.setDouble(LocationUtils.anchorLatPrefsKey, lat);
  await prefs.setDouble(LocationUtils.anchorLngPrefsKey, lng);
  await prefs.setString(TimezoneResolver.ianaTimezonePrefsKey, 'Africa/Cairo');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  late WorkmanagerPlatform originalPlatform;
  late _FakeWorkmanagerPlatform fake;

  setUp(() {
    originalPlatform = WorkmanagerPlatform.instance;
    fake = _FakeWorkmanagerPlatform();
    WorkmanagerPlatform.instance = fake;
    InitializationGuard.resetAll();
    SharedPreferences.setMockInitialValues({});
    PrayerSettingsService.invalidateCache();
    LocationUtils.resetCaches();
  });

  tearDown(() {
    WorkmanagerPlatform.instance = originalPlatform;
    InitializationGuard.resetAll();
  });

  group('WorkManager registration simulation', () {
    test('registerTasks exact contract; second call no-op; cancelTasks '
        'also cancels receiver-enqueued work; re-register works', () async {
      await BackgroundRescheduleService.registerTasks();
      expect(fake.oneOffCalls, hasLength(1));
      expect(fake.oneOffCalls.single, {
        'uniqueName': BackgroundRescheduleService.oneOffUniqueName,
        'taskName': BackgroundRescheduleService.oneOffTaskName,
        'inputData': null,
        'initialDelay': const Duration(minutes: 1),
        'networkType': NetworkType.notRequired,
        'policy': ExistingWorkPolicy.replace,
      });
      expect(fake.periodicCalls, hasLength(1));
      expect(fake.periodicCalls.single, {
        'uniqueName': BackgroundRescheduleService.periodicUniqueName,
        'taskName': BackgroundRescheduleService.periodicTaskName,
        'frequency': const Duration(hours: 6),
        'networkType': NetworkType.notRequired,
        'policy': ExistingPeriodicWorkPolicy.keep,
      });

      // Guard: a second registration in the same process (main +
      // onboarding) must not enqueue duplicates.
      await BackgroundRescheduleService.registerTasks();
      expect(fake.oneOffCalls, hasLength(1));
      expect(fake.periodicCalls, hasLength(1));

      // Travel: TIME_SET + TIMEZONE_CHANGED pair coalesces into
      // the single pending one-off; unrelated/null actions do not.
      expect(
        fake.simulateReceiverBroadcast('android.intent.action.TIME_SET'),
        isTrue,
      );
      expect(
        fake.simulateReceiverBroadcast(
          'android.intent.action.TIMEZONE_CHANGED',
        ),
        isTrue,
      );
      expect(
        fake.simulateReceiverBroadcast('android.intent.action.BOOT_COMPLETED'),
        isFalse,
      );
      expect(fake.simulateReceiverBroadcast(null), isFalse);
      expect(fake.pendingUnique, hasLength(2)); // one-off + periodic

      // Delete-my-data path: cancelling by unique name removes
      // the receiver-enqueued run too (shared unique name).
      expect(await BackgroundRescheduleService.cancelTasks(), isTrue);
      expect(fake.cancelled, [
        BackgroundRescheduleService.oneOffUniqueName,
        BackgroundRescheduleService.periodicUniqueName,
      ]);
      expect(fake.pendingUnique, isEmpty);

      // Guard was reset: completing onboarding again re-registers.
      await BackgroundRescheduleService.registerTasks();
      expect(fake.oneOffCalls, hasLength(2));
      expect(fake.periodicCalls, hasLength(2));
      expect(fake.pendingUnique, hasLength(2));
    });

    test('periodic registration failure propagates and a retry succeeds '
        'without duplicating unique work', () async {
      fake.failPeriodicOnce = true;
      await expectLater(
        BackgroundRescheduleService.registerTasks(),
        throwsStateError,
      );
      // One-off landed before the failure; periodic did not.
      expect(fake.pendingUnique.keys, [
        BackgroundRescheduleService.oneOffUniqueName,
      ]);

      await BackgroundRescheduleService.registerTasks();
      expect(fake.oneOffCalls, hasLength(2)); // REPLACE, not a duplicate
      expect(fake.periodicCalls, hasLength(2));
      expect(fake.pendingUnique, hasLength(2));
    });
  });

  group('receiver source exactness (model <-> shipped source)', () {
    test('Java: exactly one immediate REPLACE enqueue, no extras', () {
      final source = File(
        'android/app/src/main/java/com/masjedy/app/timechange/'
        'TimeChangeReceiver.java',
      ).readAsStringSync();
      final code = source
          .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
          .replaceAll(RegExp(r'//.*'), '');
      expect('enqueueUniqueWork'.allMatches(code), hasLength(1));
      expect(code, contains('ExistingWorkPolicy.REPLACE'));
      expect(code, contains('NetworkType.NOT_REQUIRED'));
      expect(code, contains('BackgroundWorker.DART_TASK_KEY'));
      // Immediate after a clock/zone change: no initial delay, and
      // no backoff/tag/expedited divergence from the plugin builder.
      expect(code, isNot(contains('setInitialDelay')));
      expect(code, isNot(contains('setBackoffCriteria')));
      expect(code, isNot(contains('addTag')));
      expect(code, isNot(contains('setExpedited')));
      // Null-intent and foreign-action guards.
      expect(code, contains('intent == null'));
      expect(code, contains('Intent.ACTION_TIME_CHANGED'));
      expect(code, contains('Intent.ACTION_TIMEZONE_CHANGED'));
      // Enqueue failure is swallowed, never a crash on time change.
      expect(code, contains('catch (Exception e)'));
    });

    test('manifest: receiver actions are exactly the two, exported=false', () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
      final blocks = RegExp(
        r'<receiver\b[^>]*(?:/>|>.*?</receiver>)',
        dotAll: true,
      ).allMatches(manifest).map((m) => m.group(0)!).toList();
      final ours = blocks.singleWhere(
        (b) => b.contains('com.masjedy.app.timechange.TimeChangeReceiver'),
      );
      expect(ours, contains('android:exported="false"'));
      final actions = RegExp(
        r'<action android:name="([^"]+)"/>',
      ).allMatches(ours).map((m) => m.group(1)).toSet();
      expect(actions, {
        'android.intent.action.TIME_SET',
        'android.intent.action.TIMEZONE_CHANGED',
      });
      // The only other receiver allowed to claim the time actions
      // is AppLockReceiver (it re-arms prayer lock windows after
      // boot/time/timezone changes); no other double run.
      for (final block in blocks.where((b) => b != ours)) {
        if (block.contains('applock.AppLockReceiver')) {
          expect(block, contains('android:exported="false"'));
          final lockActions = RegExp(
            r'<action android:name="([^"]+)"/>',
          ).allMatches(block).map((m) => m.group(1)).toSet();
          expect(lockActions, {
            'android.intent.action.BOOT_COMPLETED',
            'android.intent.action.TIME_SET',
            'android.intent.action.TIMEZONE_CHANGED',
            'android.intent.action.MY_PACKAGE_REPLACED',
          });
        } else {
          expect(block, isNot(contains('TIME_SET')));
          expect(block, isNot(contains('TIMEZONE_CHANGED')));
        }
      }
    });
  });

  group('reschedule leg after a timezone change', () {
    test('GPS travel Cairo -> Kuwait City: horizon rebuilt in Asia/Kuwait, '
        'stored place/zone updated, old country dropped', () async {
      await _seed(manual: false);
      List<Map<String, tz.TZDateTime>>? captured;
      final ok = await BackgroundRescheduleService.rescheduleNow(
        permissionGateway: _Gateway(LocationPermission.whileInUse),
        // Kuwait City fix, as the receiver-triggered run would get
        // after landing.
        positionProvider: () async => _pos(29.3759, 47.9774),
        cancelNotifications: () async => true,
        scheduleNotifications: (days) async => captured = days,
      );
      expect(ok, isTrue);
      expect(captured, isNotNull);
      // Test host is not iOS, so the Android 30-day horizon applies.
      expect(captured, hasLength(30));
      for (final day in captured!) {
        expect(day.keys.toSet(), kPrayerOrder.toSet());
        expect(day['Dhuhr']!.location.name, 'Asia/Kuwait');
        expect(day['Dhuhr']!.timeZoneOffset, const Duration(hours: 3));
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(
        prefs.getDouble(BackgroundRescheduleService.prefsLat),
        closeTo(29.3759, 0.0001),
      );
      expect(
        prefs.getDouble(BackgroundRescheduleService.prefsLng),
        closeTo(47.9774, 0.0001),
      );
      expect(
        prefs.getString(TimezoneResolver.ianaTimezonePrefsKey),
        'Asia/Kuwait',
      );
      // The Egyptian method anchor must not follow the user to
      // Kuwait: country is cleared/unknown until re-geocoded.
      expect(prefs.getString(LocationUtils.countryCodePrefsKey), isNot('EG'));
      expect(
        prefs.getBool(BackgroundRescheduleService.prefsLocationStale),
        isFalse,
      );
    });

    test('manual city: device timezone change never overrides it and no '
        'GPS fix is attempted, even with permission denied', () async {
      await _seed(manual: true);
      var fixes = 0;
      List<Map<String, tz.TZDateTime>>? captured;
      final ok = await BackgroundRescheduleService.rescheduleNow(
        permissionGateway: _Gateway(LocationPermission.denied),
        positionProvider: () async {
          fixes++;
          return _pos(29.3759, 47.9774);
        },
        cancelNotifications: () async => true,
        scheduleNotifications: (days) async => captured = days,
      );
      expect(ok, isTrue);
      expect(fixes, 0);
      expect(captured, isNotNull);
      expect(captured!.first['Dhuhr']!.location.name, 'Africa/Cairo');
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(
        prefs.getDouble(BackgroundRescheduleService.prefsLat),
        closeTo(30.0444, 0.0001),
      );
    });

    test('clock jump +2 days: elapsed IDs drop out, overlapping IDs are '
        'stable, no duplicates', () {
      final days = BackgroundRescheduleService.buildPrayerDays(
        latitude: 30.0444,
        longitude: 31.2357,
        countryCode: 'EG',
        ianaTimezone: 'Africa/Cairo',
        settings: const PrayerSettings(),
        days: 4,
        startDate: DateTime.utc(2027, 6, 1),
      );
      const policy = NotificationHorizonPolicy(atTimeDays: 4, preAlertDays: 4);
      final before = NotificationService.planNotifications(
        days,
        DateTime.utc(2027, 5, 31, 12),
        policy: policy,
      );
      // TIME_SET jumps the clock two days forward; the same built
      // horizon is re-planned against the new "now".
      final after = NotificationService.planNotifications(
        days,
        DateTime.utc(2027, 6, 2, 12),
        policy: policy,
      );
      final beforeIds = before.map((e) => e.id).toList();
      final afterIds = after.map((e) => e.id).toList();
      expect(beforeIds.toSet(), hasLength(beforeIds.length));
      expect(afterIds.toSet(), hasLength(afterIds.length));
      expect(afterIds.length, lessThan(beforeIds.length));
      // Every surviving notification keeps its ID (diff cancels
      // only the elapsed ones, recreates nothing).
      expect(beforeIds.toSet().containsAll(afterIds), isTrue);
      expect(
        after.every((e) => e.time.isAfter(DateTime.utc(2027, 6, 2, 12))),
        isTrue,
      );
    });
  });

  group('adhan raw-sound inventory', () {
    test('packaged sounds are exactly the referenced ones; the three '
        'no-player files (azan, sunrise_azan, sunrise_call) are gone '
        'from android res/raw and ios/Runner', () {
      final referenced = <String>{
        for (final c in [...kPrayerConfigs.values, kFallbackPrayerConfig]) ...[
          c.callSound,
          c.azanSound,
        ],
        for (final v in kAdhanVoices) v.id,
      };
      final rawDir = Directory('android/app/src/main/res/raw');
      final packaged = rawDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.mp3'))
          .map((f) => f.uri.pathSegments.last.replaceAll('.mp3', ''))
          .toSet();
      expect(packaged, hasLength(21));
      // Every sound the code can name is packaged and non-empty.
      for (final name in referenced) {
        final file = File('${rawDir.path}/$name.mp3');
        expect(file.existsSync(), isTrue, reason: name);
        expect(file.lengthSync(), greaterThan(0), reason: name);
      }
      // Deleted 2026-12-23 (isolated tree): azan, sunrise_azan and
      // sunrise_call had no player/reference in code. No orphan
      // may come back silently.
      expect(packaged.difference(referenced), isEmpty);
      expect(packaged, referenced);
      for (final orphan in ['azan', 'sunrise_azan', 'sunrise_call']) {
        expect(
          File('${rawDir.path}/$orphan.mp3').existsSync(),
          isFalse,
          reason: 'android $orphan',
        );
        expect(
          File('ios/Runner/$orphan.mp3').existsSync(),
          isFalse,
          reason: 'ios $orphan',
        );
      }
      // keep.xml is an explicit list of exactly the packaged
      // files (not @raw/*): a future raw file is packaged only
      // by deliberately adding it, and dropping a name here
      // would strip that sound from release builds.
      final keep = File('${rawDir.path}/keep.xml').readAsStringSync();
      expect(keep, isNot(contains('tools:keep="@raw/*"')));
      final kept = RegExp(
        r'@raw/([a-z_]+)',
      ).allMatches(keep).map((m) => m.group(1)).toSet();
      // The tools:keep attribute itself must list all 21.
      final keepAttr = RegExp(
        r'tools:keep="([^"]+)"',
      ).firstMatch(keep)!.group(1)!;
      final keptInAttr = keepAttr
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.startsWith('@raw/'))
          .map((s) => s.replaceFirst('@raw/', ''))
          .toSet();
      expect(keptInAttr, packaged);
      // The notification logo is referenced only by name from
      // Dart, so it must be kept explicitly or release
      // notifications lose their icon.
      expect(keepAttr, contains('@drawable/notification_logo'));
      expect(kept, packaged);
      // Sunrise is call-only by design and reuses fajr_call,
      // which is why sunrise_call/sunrise_azan were deleted.
      final sunrise = kPrayerConfigs['Sunrise']!;
      expect(sunrise.alwaysCallOnly, isTrue);
      expect(sunrise.sound(azanEnabled: true), 'fajr_call');
      expect(sunrise.sound(azanEnabled: false), 'fajr_call');
    });
  });

  group('Android build-config decisions (isolated tree)', () {
    test('compileSdk 36 pinned in app + forced on subprojects; '
        'work-runtime matches workmanager_android', () {
      final appGradle = File('android/app/build.gradle.kts').readAsStringSync();
      final rootGradle = File('android/build.gradle.kts').readAsStringSync();
      // Locked sqflite_android 2.4.2+3 needs API 36 (BAKLAVA);
      // 35 cannot build against it. Explicit pin, not the
      // Flutter default, so an SDK upgrade cannot move it
      // silently. targetSdk stays a separate decision.
      expect(appGradle, contains('compileSdk = 36'));
      expect(appGradle, isNot(contains('compileSdk = 35')));
      expect(rootGradle, contains('compileSdkVersion(36)'));
      expect(
        File('pubspec.lock').readAsStringSync(),
        contains('sqflite_android'),
      );
      // TimeChangeReceiver compile classpath, matching
      // workmanager_android 0.9.2's androidx.work version.
      expect(
        appGradle,
        contains('implementation("androidx.work:work-runtime:2.11.2")'),
      );
    });

    test('workmanager pins + AppDelegate frequency (NSNumber seconds) '
        'match the CI-verified set', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('workmanager: 0.9.0+3'));
      expect(pubspec, contains('workmanager_apple: 0.9.1+2'));
      expect(pubspec, contains('workmanager_platform_interface: 0.9.3'));
      expect(pubspec, contains('workmanager_android: 0.9.2'));
      final lock = File('pubspec.lock').readAsStringSync();
      for (final v in ['0.9.0+3', '0.9.1+2', '0.9.3', '0.9.2']) {
        expect(lock, contains('version: "$v"'), reason: v);
      }
      final appDelegate = File(
        'ios/Runner/AppDelegate.swift',
      ).readAsStringSync();
      expect(appDelegate, contains('frequency: NSNumber(value: 6 * 60 * 60)'));
      expect(appDelegate, contains('"prayerNotificationDailySync"'));
      expect(appDelegate, contains('"prayerNotificationReschedule"'));
    });
  });
}
