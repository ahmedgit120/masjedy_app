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

    final podfile = File('ios/Podfile').readAsStringSync();
    expect(podfile, contains("platform :ios, '15.0'"));
    expect(podfile, contains('post_install'));
    expect(
      podfile,
      contains("config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'"),
    );
  });
}
