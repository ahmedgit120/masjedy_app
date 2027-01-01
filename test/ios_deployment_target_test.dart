import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the iOS 15.0 deployment-target floor (2027-01-01):
/// Xcode 26 only supports deployment targets 15.0–27.0, so the
/// old Runner/PrayerWidget 14.0 failed the Codemagic build.
/// Screen Time extensions stay 16.0 (Family Controls needs
/// iOS 16+); nothing may drop below 15.0 again.
void main() {
  test('no iOS target below 15.0; Podfile pins the floor', () {
    final pbxproj = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    final targets = RegExp(
      r'IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);',
    ).allMatches(pbxproj).map((m) => m.group(1)!).toList();
    expect(targets, isNotEmpty);
    for (final target in targets) {
      expect(
        double.parse(target),
        greaterThanOrEqualTo(15.0),
        reason: 'deployment target $target below Xcode 26 floor',
      );
    }
    // Runner + PrayerWidget (+ project configs) at exactly 15.0,
    // the three Screen Time extensions at 16.0.
    expect(targets.where((t) => t == '15.0').length, 6);
    expect(targets.where((t) => t == '16.0').length, 9);

    // PrayerWidget deploys to iOS 15: the iOS 16+ timer-interval
    // Text must stay behind an availability guard with the
    // iOS 14+ timer date style as the live fallback.
    final widget = File(
      'ios/PrayerWidget/MasjedyWidget.swift',
    ).readAsStringSync();
    expect(widget, contains('if #available(iOS 16.0, *)'));
    expect(widget, contains('Text(timerInterval: start...end'));
    expect(widget, contains('Text(end, style: .timer)'));
    expect(
      widget.indexOf('if #available(iOS 16.0, *)'),
      lessThan(widget.indexOf('Text(timerInterval: start...end')),
    );

    // Runner deploys to iOS 15: ManagedSettingsStore.Name and
    // armFromStored are iOS 16+, so storeName must carry
    // @available and resyncStored must guard before calling
    // armFromStored (Codemagic build #4 errors, 2027-01-01).
    final manager = File(
      'ios/Runner/AppLockManager.swift',
    ).readAsStringSync();
    expect(
      manager,
      contains(
        '@available(iOS 16.0, *)\n'
        '  static let storeName = ManagedSettingsStore.Name(',
      ),
    );
    final resync = manager.substring(
      manager.indexOf('static func resyncStored()'),
      manager.indexOf('private static func currentIncludedPrayers()'),
    );
    expect(
      resync.indexOf('guard #available(iOS 16.0, *)'),
      lessThan(resync.indexOf('armFromStored(')),
    );

    final podfile = File('ios/Podfile').readAsStringSync();
    expect(podfile, contains("platform :ios, '15.0'"));
    expect(podfile, contains('post_install'));
    expect(
      podfile,
      contains("config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'"),
    );
  });
}
