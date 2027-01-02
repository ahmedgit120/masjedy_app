import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_shield_screen.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> pumpShield(
    WidgetTester tester, {
    required Locale locale,
    VoidCallback? onEnter,
    VoidCallback? onClose,
  }) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        Scaffold(
          body: AppLockShieldScreen(onEnter: onEnter, onClose: onClose),
        ),
        locale: locale,
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 800)),
    );
    await tester.pump();
  }

  testWidgets('Midnight shield Arabic: logo text, دخول/إغلاق, no prayer', (
    tester,
  ) async {
    var entered = 0;
    var closed = 0;
    await pumpShield(
      tester,
      locale: const Locale('ar'),
      onEnter: () => entered++,
      onClose: () => closed++,
    );
    expect(find.text('التطبيق مقفول من قبل تطبيق مسجدي'), findsOneWidget);
    expect(find.text('روح صلي وتعال'), findsOneWidget);
    expect(find.text('دخول'), findsOneWidget);
    expect(find.text('إغلاق'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    for (final prayer in ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء']) {
      expect(find.textContaining(prayer), findsNothing);
    }
    expect(find.textContaining('يُفتح'), findsNothing);
    await tester.tap(find.text('دخول'));
    await tester.tap(find.text('إغلاق'));
    expect(entered, 1);
    expect(closed, 1);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-shield-midnight-ar.png'),
    );
  });

  testWidgets('Midnight shield English: Locked by Masjedy, Enter/Close', (
    tester,
  ) async {
    await pumpShield(
      tester,
      locale: const Locale('en'),
      onEnter: () {},
      onClose: () {},
    );
    expect(find.text('Locked by Masjedy'), findsOneWidget);
    expect(find.text('Go pray, then come back'), findsOneWidget);
    expect(find.text('Enter'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    expect(find.textContaining('Unlocks'), findsNothing);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/masjedy-shield-midnight-en.png'),
    );
  });

  test('Android shield first, Enter opens rich, Close goes home', () {
    final kt = File(
      'android/app/src/main/kotlin/com/masjedy/app/'
      'applock/AppLock.kt',
    ).readAsStringSync();
    expect(kt, contains('التطبيق مقفول من قبل تطبيق مسجدي'));
    expect(kt, contains('روح صلي وتعال'));
    expect(kt, contains('Locked by Masjedy'));
    expect(kt, contains('Go pray, then come back'));
    // Exact Flutter shield logo asset, launcher icon only as
    // fallback (parity 2026-12-29).
    expect(kt, contains('flutter_assets/assets/images/slogo.png'));
    // Simple Apple-template shield (Ahmed 2027-01-02): no artwork.
    expect(kt, isNot(contains('ShieldMosqueLineView')));
    expect(kt, contains('CATEGORY_HOME'));
    // No auto-open of Masjedy from the polling tick any more:
    // the rich screen opens only from the shield's Enter tap.
    final tick = kt.substring(
      kt.indexOf('private fun tickOnce()'),
      kt.indexOf('override fun onBind'),
    );
    expect(tick, isNot(contains('startActivity')));
    expect(tick, contains('showOverlay(end)'));
  });

  test('iOS shield Midnight logo, Enter/Close, no prayer/unlocks', () {
    final shield = File(
      'ios/AppLockShield/ShieldConfigurationExtension.swift',
    ).readAsStringSync();
    expect(shield, contains('UIImage(named: "MasjedyLogo")'));
    expect(shield, contains('التطبيق مقفول من قبل تطبيق مسجدي'));
    expect(shield, contains('روح صلي وتعال'));
    expect(shield, contains('Locked by Masjedy'));
    expect(shield, contains('"دخول"'));
    expect(shield, contains('"Enter"'));
    expect(shield, contains('"إغلاق"'));
    expect(shield, contains('"Close"'));
    expect(shield, isNot(contains('moon.stars')));
    expect(shield, isNot(contains('Unlocks in')));
    expect(shield, isNot(contains('يُفتح')));
    expect(
      File(
        'ios/AppLockShield/Assets.xcassets/MasjedyLogo.imageset/'
        'masjedy-logo@3x.png',
      ).existsSync(),
      isTrue,
    );
    final action = File(
      'ios/AppLockShieldAction/ShieldActionExtension.swift',
    ).readAsStringSync();
    final secondary = action.substring(
      action.indexOf('case .secondaryButtonPressed:'),
      action.indexOf('case .primaryButtonPressed:'),
    );
    // Close must not lift the shield or record a bypass.
    expect(secondary, isNot(contains('clearAllSettings')));
    expect(secondary, isNot(contains('app_lock_bypass')));
    expect(action, contains('openParentalControlsApp'));
  });
}
