import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: theme options light / dark / system, persisted.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  tearDown(() => AppColor.isDark = true);

  test('system persists, restores, follows OS brightness flips', () async {
    SharedPreferences.setMockInitialValues({});
    final binding = TestWidgetsFlutterBinding.instance;
    binding.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(binding.platformDispatcher.clearPlatformBrightnessTestValue);

    final cubit = ThemeCubit();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cubit.state.themeMode, ThemeMode.dark, reason: 'first run dark');

    await cubit.setThemeMode(ThemeMode.system);
    expect(cubit.state.themeMode, ThemeMode.system);
    expect(cubit.state.isDark, isFalse, reason: 'OS is light');
    expect(AppColor.isDark, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_mode_v2'), 'system');
    await cubit.close();

    // Restore after restart, then OS flips to dark while running.
    final restored = ThemeCubit();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(restored.state.themeMode, ThemeMode.system);
    expect(restored.state.isDark, isFalse);
    binding.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    restored.didChangePlatformBrightness();
    expect(restored.state.isDark, isTrue);
    expect(AppColor.isDark, isTrue);
    await restored.close();
  });

  test('legacy bool choice migrates; light/dark persist', () async {
    SharedPreferences.setMockInitialValues({'theme_mode': false});
    final cubit = ThemeCubit();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cubit.state.themeMode, ThemeMode.light);
    await cubit.setThemeMode(ThemeMode.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_mode_v2'), 'dark');
    expect(prefs.getBool('theme_mode'), isTrue);
    cubit.resetForDelete();
    expect(cubit.state.themeMode, ThemeMode.dark);
    await cubit.close();
  });

  testWidgets('selector + more light screenshots', (tester) async {
    (await SharedPreferences.getInstance()).setString(
      'theme_mode_v2',
      'system',
    );
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    AppColor.isDark = false;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: wrapScreenshot(
          BlocProvider(
            create: (_) => ThemeCubit(),
            child: Scaffold(
              extendBody: true,
              body: MoreScreen(seasonalNow: DateTime(2027, 1, 2)),
              bottomNavigationBar: GlassNavBar(currentIndex: 4, onTap: (_) {}),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (i >= 5 && find.text('حسب النظام').evaluate().isNotEmpty) break;
    }
    await tester.tap(find.text('حسب النظام').first);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('الوضع الفاتح'), findsOneWidget);
    expect(find.text('الوضع الداكن'), findsOneWidget);
    expect(find.text('حسب النظام'), findsWidgets);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'theme-selector-bottom-sheet-ar-390');

    // More page, light selected (same test: localization harness
    // does not reload reliably across widget tests).
    (await SharedPreferences.getInstance()).setString('theme_mode_v2', 'light');
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: wrapScreenshot(
          BlocProvider(
            key: const ValueKey('more-light'),
            create: (_) => ThemeCubit(),
            child: Scaffold(
              extendBody: true,
              body: MoreScreen(seasonalNow: DateTime(2027, 1, 2)),
              bottomNavigationBar: GlassNavBar(currentIndex: 4, onTap: (_) {}),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      if (i >= 6 && find.text('فاتح').evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('فاتح'), findsOneWidget);
    expect(AppColor.isDark, isFalse);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'more-light-ar-390');
  });
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File(
      '/home/hatch/workspace/your_files/'
      'masjedy-more-approval-2027-01-02/$name.png',
    );
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes!.buffer.asUint8List());
  });
}
