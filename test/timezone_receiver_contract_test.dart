import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/background_reschedule_service.dart';

/// Contract between the native Android TimeChangeReceiver and the
/// Dart reschedule path.
///
/// The receiver enqueues WorkManager work by hardcoded strings; if
/// either side renames the unique/task name, the receiver's run
/// silently stops coalescing with registerTasks()'s one-off and
/// cancelTasks() (delete-my-data) stops cancelling
/// receiver-enqueued work. These tests pin the Dart constants, the
/// Java source and the manifest declaration to each other.
///
/// What this does NOT prove: that Android delivers the broadcasts,
/// that WorkManager runs the worker, or that alarms move on a real
/// device. That needs docs/timezone-receiver-device-test-plan.md
/// executed on hardware; no device is available in this
/// environment.
void main() {
  const receiverFqcn = 'com.masjedy.app.timechange.TimeChangeReceiver';
  const receiverPath =
      'android/app/src/main/java/com/masjedy/app/timechange/'
      'TimeChangeReceiver.java';
  const manifestPath = 'android/app/src/main/AndroidManifest.xml';

  late String manifest;
  late String receiverSource;

  setUpAll(() {
    manifest = File(manifestPath).readAsStringSync();
    receiverSource = File(receiverPath).readAsStringSync();
  });

  /// The `<receiver ...>...</receiver>` block declaring [fqcn], or
  /// null. Comments are stripped first so prose mentioning an
  /// action cannot satisfy (or break) an assertion.
  String? receiverBlock(String fqcn) {
    final stripped = manifest.replaceAll(
      RegExp(r'<!--.*?-->', dotAll: true),
      '',
    );
    for (final match in RegExp(
      r'<receiver\b[^>]*(?:/>|>.*?</receiver>)',
      dotAll: true,
    ).allMatches(stripped)) {
      final block = match.group(0)!;
      if (block.contains('android:name="$fqcn"')) return block;
    }
    return null;
  }

  test('Dart WorkManager names are pinned to their shipped values', () {
    // Already-registered work on user devices carries these names;
    // changing them orphans the periodic task and splits the
    // one-off. A deliberate rename must update this test, the
    // receiver, and the migration story together.
    expect(
      BackgroundRescheduleService.oneOffUniqueName,
      'prayerNotificationReschedule',
    );
    expect(
      BackgroundRescheduleService.oneOffTaskName,
      'prayerNotificationReschedule',
    );
    expect(
      BackgroundRescheduleService.periodicUniqueName,
      'prayerNotificationDailySync',
    );
    expect(
      BackgroundRescheduleService.periodicTaskName,
      'prayerNotificationDailySync',
    );
  });

  test('receiver hardcodes the same unique/task names as Dart', () {
    expect(
      receiverSource,
      contains(
        'UNIQUE_NAME = "${BackgroundRescheduleService.oneOffUniqueName}"',
      ),
    );
    expect(
      receiverSource,
      contains('TASK_NAME = "${BackgroundRescheduleService.oneOffTaskName}"'),
    );
  });

  test('receiver enqueues the plugin worker, not its own logic', () {
    // Same worker class + input-data key the workmanager plugin
    // builds for registerOneOffTask, REPLACE policy (coalesces a
    // TIME_SET + TIMEZONE_CHANGED pair, supersedes a stale run),
    // no network constraint beyond NOT_REQUIRED (matches Dart).
    expect(receiverSource, contains('BackgroundWorker.class'));
    expect(receiverSource, contains('BackgroundWorker.DART_TASK_KEY'));
    expect(receiverSource, contains('enqueueUniqueWork'));
    expect(receiverSource, contains('ExistingWorkPolicy.REPLACE'));
    expect(receiverSource, contains('NetworkType.NOT_REQUIRED'));
    // No duplicated scheduling logic in native code (comments
    // stripped: the class doc legitimately mentions AlarmManager
    // when explaining why the receiver exists).
    final code = receiverSource
        .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
        .replaceAll(RegExp(r'//.*'), '');
    expect(code, isNot(contains('AlarmManager')));
    expect(code, isNot(contains('NotificationManager')));
  });

  test('receiver handles exactly TIME_SET and TIMEZONE_CHANGED', () {
    // ACTION_TIME_CHANGED's value is "...TIME_SET" (no
    // ACTION_TIME_SET constant exists).
    expect(receiverSource, contains('Intent.ACTION_TIME_CHANGED'));
    expect(receiverSource, contains('Intent.ACTION_TIMEZONE_CHANGED'));
  });

  test('manifest declares the receiver exported=false with both '
      'actions', () {
    final block = receiverBlock(receiverFqcn);
    expect(block, isNotNull, reason: '$receiverFqcn not in manifest');
    expect(block, contains('android:exported="false"'));
    expect(block, contains('android.intent.action.TIME_SET'));
    expect(block, contains('android.intent.action.TIMEZONE_CHANGED'));
  });

  test('FLN boot receiver no longer declares the time actions it '
      'ignores', () {
    final block = receiverBlock(
      'com.dexterous.flutterlocalnotifications.'
      'ScheduledNotificationBootReceiver',
    );
    expect(block, isNotNull);
    expect(block, contains('android.intent.action.BOOT_COMPLETED'));
    expect(block, isNot(contains('TIME_SET')));
    expect(block, isNot(contains('TIMEZONE_CHANGED')));
  });
}
