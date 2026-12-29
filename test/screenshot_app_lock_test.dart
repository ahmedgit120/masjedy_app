import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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

  Widget screen({AppLockStatus status = androidReady}) => AppLockScreen(
    initialSettings: settings(),
    initialStatus: status,
    service: AppLockService(channel: channel),
    onSave: (_) async {},
  );

  testWidgets('app lock main, picker, ios, english', (tester) async {
    await shot(tester, screen(), 'masjedy-app-lock-01-main.png');
    expect(find.text('قفل التطبيقات وقت الصلاة'), findsOneWidget);
    expect(find.text('15 دقيقة'), findsOneWidget);

    await shot(
      tester,
      screen(),
      'masjedy-app-lock-02-picker.png',
      interact: (tester) async {
        await tester.scrollUntilVisible(
          find.text('اختيار التطبيقات'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('اختيار التطبيقات'));
      },
    );
    expect(find.text('Instagram'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('com.instagram.android'), findsNothing);
    expect(find.text('com.whatsapp'), findsNothing);

    await shot(
      tester,
      screen(),
      'masjedy-app-lock-05-bottom.png',
      interact: (tester) async {
        await tester.scrollUntilVisible(
          find.textContaining('القفل احتكاك قوي'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
      },
    );
    expect(find.textContaining('القفل احتكاك قوي'), findsOneWidget);

    await shot(
      tester,
      screen(
        status: const AppLockStatus(
          platform: 'ios',
          screenTimeAuthorized: true,
          selectedCount: 3,
        ),
      ),
      'masjedy-app-lock-03-ios.png',
    );
    expect(find.textContaining('Screen Time'), findsWidgets);

    await shot(
      tester,
      screen(),
      'masjedy-app-lock-08-theme-picker.png',
      interact: (tester) async {
        await tester.scrollUntilVisible(
          find.text('شكل شاشة القفل'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
      },
    );
    expect(find.text('شكل شاشة القفل'), findsOneWidget);
    // Ahmed 2026-12-26: the red-box hint text is gone.
    expect(find.textContaining('اختار الشكل اللي يعجبك'), findsNothing);
    expect(
      find.byKey(const ValueKey('app-lock-theme-classic')),
      findsOneWidget,
    );

    var index = 9;
    for (final theme in kAppLockThemes) {
      await shot(
        tester,
        AppLockThemePreview(theme: theme),
        'masjedy-app-lock-${index.toString().padLeft(2, '0')}-theme-$theme.png',
      );
      index++;
    }
    expect(find.textContaining('العصر'), findsWidgets);

    await shot(
      tester,
      screen(),
      'masjedy-app-lock-04-english.png',
      locale: const Locale('en'),
    );
    expect(find.text('Lock apps at prayer time'), findsOneWidget);
    expect(find.text('15 min'), findsOneWidget);
  });
}
