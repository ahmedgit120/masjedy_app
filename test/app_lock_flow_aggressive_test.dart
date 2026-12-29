import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_flow_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:mosques_app/features/app_lock/app_lock_theme_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/app_lock_shots');

  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'listApps') {
            return [
              {
                'packageName': 'com.instagram.android',
                'label': 'Instagram',
                'isSystem': false,
              },
              {
                'packageName': 'com.google.android.youtube',
                'label': 'YouTube',
                'isSystem': false,
              },
              {
                'packageName': 'com.zhiliaoapp.musically',
                'label': 'TikTok',
                'isSystem': false,
              },
              {
                'packageName': 'com.whatsapp',
                'label': 'WhatsApp',
                'isSystem': false,
              },
              {
                'packageName': 'com.twitter.android',
                'label': 'X',
                'isSystem': false,
              },
            ];
          }
          return null;
        });
  });

  AppLockSettings settings() => const AppLockSettings(
    enabled: true,
    durationMinutes: 15,
    selectedPackages: {
      'com.instagram.android',
      'com.google.android.youtube',
      'com.zhiliaoapp.musically',
    },
  );

  const androidReady = AppLockStatus(
    platform: 'android',
    usageAccess: true,
    overlay: true,
    selectedCount: 3,
  );

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String name, {
    Locale locale = const Locale('ar'),
    Future<void> Function(WidgetTester tester)? interact,
  }) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: wrapScreenshot(
          KeyedSubtree(key: UniqueKey(), child: child),
          locale: locale,
        ),
      ),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 10),
    );
    if (interact != null) {
      await interact(tester);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 10),
      );
    }
    expect(tester.takeException(), isNull, reason: name);
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/home/hatch/workspace/your_files/$name',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  // One testWidgets on purpose: EasyLocalization state leaks
  // between tests in a file and later tests render blank.
  testWidgets('app lock flow: theme tap, emergency, simplified', (
    tester,
  ) async {
    AppLockSettings? saved;
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        AppLockScreen(
          initialSettings: settings(),
          initialStatus: androidReady,
          service: AppLockService(channel: channel),
          onSave: (value) async => saved = value,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('app-lock-theme-andalus')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('app-lock-theme-andalus')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
    expect(saved?.theme, 'andalus');

    // --- emergency is pressable text, not a button ---
    {
      var emergency = 0;
      var prayed = 0;
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrapScreenshot(
          AppLockThemePreview(
            theme: 'classic',
            onEmergency: () => emergency++,
            onPrayed: () => prayed++,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      // Plain text with on-press: keyed GestureDetector, red text,
      // and no filled/bordered button container around it.
      final emergencyFinder = find.byKey(
        const ValueKey('app-lock-emergency-text'),
      );
      expect(emergencyFinder, findsOneWidget);
      // No button widget wraps it and it contains no decorated
      // container of its own (the only Container ancestor is the
      // screen background).
      expect(
        find.ancestor(
          of: emergencyFinder,
          matching: find.byWidgetPredicate(
            (w) => w is ElevatedButton || w is FilledButton || w is TextButton,
          ),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: emergencyFinder, matching: find.byType(Container)),
        findsNothing,
      );
      await tester.tap(emergencyFinder);
      await tester.pump(const Duration(milliseconds: 100));
      expect(emergency, 1);
      await tester.tap(find.text('صليت الحمد لله'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(prayed, 1);
      expect(tester.takeException(), isNull);
    }
    // --- simplified flow: prayed/remind/emergency ---
    {
      final actions = <String>[];
      const flowChannel = MethodChannel('test/app_lock_flow');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(flowChannel, (call) async {
            actions.add(call.method);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(flowChannel, null),
      );
      var done = 0;
      Widget flow() => AppLockFlowScreen(
        theme: 'dua',
        prayer: 'asr',
        remaining: '12:34',
        service: AppLockService(channel: flowChannel),
        onDone: () => done++,
      );
      await shot(tester, flow(), 'masjedy-app-lock-flow-01-screen-ar.png');
      // One screen, three choices, no extra steps.
      expect(find.text('صليت الحمد لله'), findsOneWidget);
      expect(find.text('ذكّرني بعد 5 دقائق'), findsOneWidget);
      expect(find.text('فتح للطوارئ'), findsOneWidget);
      await tester.tap(find.text('صليت الحمد لله'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(actions, ['prayed']);
      expect(done, 1);
      await tester.pumpWidget(wrapScreenshot(flow()));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('ذكّرني بعد 5 دقائق'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(actions, ['prayed', 'remindLater']);
      expect(done, 2);
      await shot(
        tester,
        flow(),
        'masjedy-app-lock-flow-02-screen-en.png',
        locale: const Locale('en'),
      );
      expect(find.text('Remind me in 5 minutes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
