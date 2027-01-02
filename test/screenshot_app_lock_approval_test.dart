import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/app_lock/app_lock_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_shield_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02 approval sequence: App Lock settings dark +
// light, plus the simple shield (Android now matches the iOS
// Apple-template shield: logo, title, subtitle, Enter, Close).
// Each capture must run in its own invocation (second capture in
// one run renders transparent in this harness).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/app_lock_approval_shots');

  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);
  });

  Future<void> shotSettings(WidgetTester tester,
      {required bool dark, bool scrollToBottom = false}) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        AppLockScreen(
          initialSettings: const AppLockSettings(
            enabled: true,
            durationMinutes: 15,
            selectedPackages: {
              'com.instagram.android',
              'com.google.android.youtube',
              'com.zhiliaoapp.musically',
            },
          ),
          initialStatus: const AppLockStatus(
            platform: 'android',
            usageAccess: true,
            overlay: true,
            selectedCount: 3,
          ),
          service: AppLockService(channel: channel),
          onSave: (_) async {},
        ),
        locale: const Locale('ar'),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (scrollToBottom) {
      // Jump the page scrollable to its true bottom (rest of
      // the page: themes, permissions, test lock).
      final state = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.textContaining('تجربة'), findsWidgets);
    } else {
      expect(find.text('قفل التطبيقات وقت الصلاة'), findsOneWidget);
    }
    expect(find.text('مفعّل'), findsOneWidget);
    expect(find.text('3 تطبيق مختار'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-app-lock-approval-2027-01-02/'
        'app-lock-${dark ? 'dark' : 'light'}${scrollToBottom ? '-bottom' : ''}.png',
      ),
    );
  }

  testWidgets('app lock dark approval', (tester) async {
    await shotSettings(tester, dark: true);
  });

  testWidgets('app lock light approval', (tester) async {
    await shotSettings(tester, dark: false);
  });

  testWidgets('app lock dark bottom approval', (tester) async {
    await shotSettings(tester, dark: true, scrollToBottom: true);
  });

  testWidgets('app lock light bottom approval', (tester) async {
    await shotSettings(tester, dark: false, scrollToBottom: true);
  });

  testWidgets('simple shield approval', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        const Scaffold(body: AppLockShieldScreen()),
        locale: const Locale('ar'),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('التطبيق مقفول من قبل تطبيق مسجدي'), findsOneWidget);
    expect(find.text('روح صلي وتعال'), findsOneWidget);
    expect(find.text('دخول'), findsOneWidget);
    expect(find.text('إغلاق'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-app-lock-approval-2027-01-02/'
        'shield-simple-ar.png',
      ),
    );
  });
}
