import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Slice B (2027-01-02): honest native results, honest
/// coverage, interval_too_short internal, plus source guards
/// for the native fixes that cannot compile here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/app_lock_slice_b');
  Object? reply;
  var throwPlatform = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    reply = true;
    throwPlatform = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (throwPlatform) {
            throw PlatformException(code: 'native_failed');
          }
          return reply;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  AppLockService service() => AppLockService(channel: channel);

  test('B2/B3 _invoke results reach callers', () async {
    reply = false;
    expect(await service().startTestLock(1), isFalse);
    expect(await service().prayed(), isFalse);
    expect(await service().remindLater(), isFalse);
    expect(
      await service().syncSchedule(
        settings: const AppLockSettings(enabled: true),
        windows: const [],
      ),
      isFalse,
    );
    reply = true;
    expect(await service().startTestLock(1), isTrue);
    throwPlatform = true;
    expect(await service().startTestLock(1), isFalse);
    expect(await service().emergencyOpen(), isFalse);
  });

  test('B2/B3 coverage honest: stored needs an armed chain', () {
    final storedOnly = AppLockStatus.fromChannel({
      'platform': 'ios',
      'armedUntilEpoch': 0,
      'storedUntilEpoch': 1803000000.0,
    });
    expect(storedOnly.coverageUntil, isNull);
    final failed = AppLockStatus.fromChannel({
      'platform': 'ios',
      'armedUntilEpoch': 1798765432.0,
      'storedUntilEpoch': 1803000000.0,
      'lastError': 'device_activity_failed',
    });
    expect(failed.coverageUntil, failed.armedUntil);
    final chained = AppLockStatus.fromChannel({
      'platform': 'ios',
      'armedUntilEpoch': 1798765432.0,
      'storedUntilEpoch': 1803000000.0,
    });
    expect(chained.coverageUntil, chained.storedUntil);
  });

  test('B8 interval_too_short is not a user error', () {
    final status = AppLockStatus.fromChannel({
      'platform': 'ios',
      'lastError': 'interval_too_short',
    });
    expect(status.lastError, isNull);
    for (final path in [
      'ios/Runner/AppLockManager.swift',
      'ios/AppLockMonitor/DeviceActivityMonitorExtension.swift',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src, isNot(contains('recordError("interval_too_short")')));
      expect(src, isNot(contains('"interval_too_short", forKey')));
    }
  });

  test('B1/B4/B5/B6/B9 native and flow source guards', () {
    final monitor = File(
      'ios/AppLockMonitor/DeviceActivityMonitorExtension.swift',
    ).readAsStringSync();
    expect(monitor, contains('Now-in-window guard (B1)'));
    expect(monitor, contains('Midnight-wrap guard (B1)'));
    final manager = File('ios/Runner/AppLockManager.swift').readAsStringSync();
    expect(manager, contains('Midnight-wrap guard (B1'));
    expect(manager, contains('testRollback'));
    final kotlin = File(
      'android/app/src/main/kotlin/com/masjedy/app/applock/AppLock.kt',
    ).readAsStringSync();
    expect(kotlin, contains('usage access revoked mid-window'));
    expect(kotlin, contains('defaultDialerPackage'));
    expect(kotlin, contains('fun selectedCount'));
    expect(kotlin, contains('filteredPackages'));
    final screen = File(
      'lib/features/app_lock/app_lock_screen.dart',
    ).readAsStringSync();
    expect(screen, contains('clearStaleSelection'));
    expect(screen, contains('app_lock_test_failed'));
    final serviceSrc = File(
      'lib/features/app_lock/app_lock_service.dart',
    ).readAsStringSync();
    expect(serviceSrc, contains('nativeOk && effectiveWindows'));
    final flow = File(
      'lib/features/app_lock/app_lock_flow_screen.dart',
    ).readAsStringSync();
    expect(flow, contains('if (_acted) return;'));
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains('_checking'));
  });
}
