import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// QA-C17: enabling/testing the lock with nothing configured
/// must warn explicitly instead of silently doing nothing.
/// Separate file: a second EasyLocalization tree in
/// app_lock_test.dart does not finish loading translations.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QA-C17 settings feedback', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await EasyLocalization.ensureInitialized();
    });

    testWidgets('enable/test with nothing configured warns, no silent '
        'no-op', (tester) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      const channel = MethodChannel('test/app_lock_settings');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('en'), Locale('ar')],
          path: 'assets/translations',
          fallbackLocale: const Locale('en'),
          startLocale: const Locale('en'),
          child: Builder(
            builder: (context) => ScreenUtilInit(
              designSize: const Size(390, 911),
              builder: (context, _) => MaterialApp(
                locale: context.locale,
                supportedLocales: context.supportedLocales,
                localizationsDelegates: context.localizationDelegates,
                home: AppLockScreen(
                  initialSettings: const AppLockSettings(),
                  initialStatus: const AppLockStatus(
                    platform: 'android',
                    usageAccess: false,
                    overlay: false,
                  ),
                  service: AppLockService(channel: channel),
                  onSave: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 25 && find.byType(Switch).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.byType(Switch), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Enable with no apps selected: explicit warning.
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Choose at least one app'), findsOneWidget);
      // Dismiss snackbar, then test-lock: warns and does NOT
      // call native startTestLock.
      ScaffoldMessenger.of(
        tester.element(find.byType(AppLockScreen)),
      ).hideCurrentSnackBar();
      await tester.pump(const Duration(milliseconds: 300));
      final testButton = find.text('Test the lock for one minute');
      await tester.scrollUntilVisible(
        testButton,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(testButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls.where((c) => c.method == 'startTestLock'), isEmpty);
      expect(find.textContaining('Choose at least one app'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
