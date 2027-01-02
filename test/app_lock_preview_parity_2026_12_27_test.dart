import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:mosques_app/features/app_lock/app_lock_theme_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('native overlay: shield only, rich screen is the preview widget', () {
    final kt = File(
      'android/app/src/main/kotlin/com/masjedy/app/'
      'applock/AppLock.kt',
    ).readAsStringSync();
    expect(
      kt.contains('label("☾"'),
      isFalse,
      reason: '☾ text renders as purple emoji on Samsung',
    );
    expect(kt, contains('markPendingFlow'));
    expect(kt, contains('IBMPlexSansArabic'));
    // Shield parity with the Flutter reference (2026-12-29):
    // exact logo asset (not the adaptive launcher icon), exact
    // skyline painter, Enter 19sp / Close 17sp semibold.
    expect(kt, contains('flutter_assets/assets/images/slogo.png'));
    // Simple Apple-template shield (Ahmed 2027-01-02): no artwork.
    expect(kt, isNot(contains('ShieldMosqueLineView')));
    expect(kt, isNot(contains('#35506E')));
    expect(kt, contains('textSizeSp = 18f'));
    expect(kt, contains('semibold = true'));
    // No second native copy of the rich design: the old native
    // rich sections diverged from the preview and were removed.
    for (final dead in [
      'duaSection',
      'tasbihSection',
      'todaySection',
      'mihrabSection',
      'midnightSection',
      'andalusSection',
      'MosqueIconView',
      'RingView',
    ]) {
      expect(kt, isNot(contains(dead)), reason: dead);
    }
    // Shield language = Masjedy's language, not the system's.
    expect(kt, contains('fun isArabic'));
    expect(kt, contains('flutter.locale'));
    final main = File(
      'android/app/src/main/kotlin/com/masjedy/'
      'app/MainActivity.kt',
    ).readAsStringSync();
    expect(main, contains('consumePendingFlow'));
    expect(main, contains('returnToPreviousApp'));
    expect(main, contains('call.argument<String>("language")'));
  });

  test('iOS shield: exact Midnight hex, no blur, app language', () {
    final shield = File(
      'ios/AppLockShield/ShieldConfigurationExtension.swift',
    ).readAsStringSync();
    expect(shield, contains('backgroundBlurStyle: nil'));
    expect(shield, contains('CGFloat(0x07) / 255'));
    expect(shield, contains('CGFloat(0xA9) / 255'));
    expect(shield, contains('CGFloat(0x0E) / 255'));
    expect(shield, contains('app_lock_language_v1'));
    final manager = File('ios/Runner/AppLockManager.swift').readAsStringSync();
    expect(manager, contains('languageKey'));
    expect(manager, contains('static var isArabic'));
  });

  test('syncSchedule sends the app language to native', () async {
    SharedPreferences.setMockInitialValues({'locale': 'ar'});
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.masjedy.app/app_lock'),
          (call) async {
            calls.add(call);
            return null;
          },
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.masjedy.app/app_lock'),
            null,
          ),
    );
    await AppLockService().syncSchedule(
      settings: const AppLockSettings(enabled: true),
      windows: const [],
    );
    final sync = calls.singleWhere((c) => c.method == 'syncSchedule');
    expect((sync.arguments as Map)['language'], 'ar');
  });

  testWidgets('tasbih actual screen counts x3 then next dhikr', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppLockThemePreview(theme: 'tasbih')),
      ),
    );
    expect(find.text('0'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byKey(const ValueKey('app-lock-tasbih-circle')));
      await t.pump();
    }
    expect(find.text('سُبْحَانَ الله'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('tasbih picker thumbnail does not count taps', (t) async {
    var cardTaps = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InkWell(
            onTap: () => cardTaps++,
            child: const AppLockThemePreview(theme: 'tasbih', compact: true),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('app-lock-tasbih-circle')));
    await t.pump();
    // Tap reaches the theme card (selects the theme); the
    // thumbnail counter stays at 0.
    expect(cardTaps, 1);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('full rich body is centred like the compact preview', (t) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    Future<double> bodyCentreY(bool compact) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppLockThemePreview(
              theme: 'classic',
              compact: compact,
              onPrayed: () {},
              onRemindLater: () {},
              onEmergency: () {},
            ),
          ),
        ),
      );
      await t.pump();
      // Classic body mosque icon (76dp, gold) — the header icon
      // is 30dp, so pick the largest mosque icon.
      final icons = find.byIcon(Icons.mosque_rounded);
      var centre = 0.0;
      var best = -1.0;
      for (final e in icons.evaluate()) {
        final box = e.renderObject! as RenderBox;
        if (box.size.height > best) {
          best = box.size.height;
          centre = box.localToGlobal(Offset.zero).dy + box.size.height / 2;
        }
      }
      return centre;
    }

    final previewY = await bodyCentreY(true);
    final fullY = await bodyCentreY(false);
    // Same design at the same size: centres within a few px
    // (compact design is 840 tall in an 844 viewport).
    expect((fullY - previewY).abs(), lessThan(12));
  });
}
