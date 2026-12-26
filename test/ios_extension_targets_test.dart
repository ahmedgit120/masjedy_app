import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// QA-C3 regression: the Screen Time + widget extensions must be
/// real Xcode targets embedded in Runner, not just Swift files on
/// disk. Static structure check only — it does not prove an Xcode
/// build or on-device behaviour (needs Mac/iPhone).
void main() {
  final pbxproj = File(
    'ios/Runner.xcodeproj/project.pbxproj',
  ).readAsStringSync();

  const extensions = [
    'AppLockMonitor',
    'AppLockShield',
    'AppLockShieldAction',
    'PrayerWidget',
  ];

  test('all four extensions are native targets embedded in Runner', () {
    for (final name in extensions) {
      expect(pbxproj, contains('productName = $name;'), reason: name);
      expect(
        pbxproj,
        contains('$name.appex in Embed App Extensions'),
        reason: name,
      );
      expect(
        pbxproj,
        contains(
          'PRODUCT_BUNDLE_IDENTIFIER = '
          'com.masjedy.app.$name;',
        ),
        reason: name,
      );
      expect(
        pbxproj,
        contains(
          'CODE_SIGN_ENTITLEMENTS = '
          '$name/$name.entitlements;',
        ),
        reason: name,
      );
      expect(File('ios/$name/Info.plist').existsSync(), isTrue, reason: name);
    }
    expect(pbxproj, contains('dstSubfolderSpec = 13;')); // PlugIns
  });

  test('Family Controls claimed by Runner + 3 Screen Time '
      'extensions, not by PrayerWidget', () {
    for (final path in [
      'ios/Runner/Runner.entitlements',
      'ios/AppLockMonitor/AppLockMonitor.entitlements',
      'ios/AppLockShield/AppLockShield.entitlements',
      'ios/AppLockShieldAction/AppLockShieldAction.entitlements',
    ]) {
      expect(
        File(path).readAsStringSync(),
        contains('com.apple.developer.family-controls'),
        reason: path,
      );
    }
    expect(
      File('ios/PrayerWidget/PrayerWidget.entitlements').readAsStringSync(),
      isNot(contains('family-controls')),
    );
  });

  test('approved identity com.masjedy.app everywhere, no placeholder', () {
    // Runner + RunnerTests + 4 extensions, 3 build configs each.
    expect(
      'PRODUCT_BUNDLE_IDENTIFIER = com.masjedy.app;'
          .allMatches(pbxproj)
          .length,
      3,
    );
    expect(pbxproj, isNot(contains('com.example.mosquesApp')));
    const group = 'group.com.masjedy.app';
    for (final path in [
      'ios/Runner/Runner.entitlements',
      'ios/AppLockMonitor/AppLockMonitor.entitlements',
      'ios/AppLockShield/AppLockShield.entitlements',
      'ios/AppLockShieldAction/AppLockShieldAction.entitlements',
      'ios/PrayerWidget/PrayerWidget.entitlements',
      'ios/Runner/AppDelegate.swift',
      'ios/Runner/AppLockManager.swift',
      'ios/AppLockMonitor/DeviceActivityMonitorExtension.swift',
      'ios/AppLockShield/ShieldConfigurationExtension.swift',
      'ios/AppLockShieldAction/ShieldActionExtension.swift',
      'ios/PrayerWidget/MasjedyWidget.swift',
      'lib/core/services/home_widget_service.dart',
    ]) {
      final content = File(path).readAsStringSync();
      expect(content, contains(group), reason: path);
      expect(content, isNot(contains('group.com.example')), reason: path);
    }
  });

  test('extension principal classes match Info.plist', () {
    expect(
      File('ios/AppLockMonitor/Info.plist').readAsStringSync(),
      contains('com.apple.deviceactivity.monitor-extension'),
    );
    expect(
      File('ios/AppLockShield/Info.plist').readAsStringSync(),
      contains('com.apple.ManagedSettingsUI.shield-configuration-service'),
    );
    expect(
      File('ios/AppLockShieldAction/Info.plist').readAsStringSync(),
      contains('com.apple.ManagedSettings.shield-action-service'),
    );
    expect(
      File('ios/PrayerWidget/Info.plist').readAsStringSync(),
      contains('com.apple.widgetkit-extension'),
    );
  });
}
