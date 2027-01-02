import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/more/views/adhan_sound_settings_screen.dart';
import 'package:mosques_app/features/more/views/change_location_screen.dart';
import 'package:mosques_app/features/more/views/localization_screen.dart';
import 'package:mosques_app/features/more/views/prayer_settings_screen.dart';
import 'package:mosques_app/features/more/views/theme_screen.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02 approval sequence: sub-settings (location,
// prayer calculation, adhan, language, theme), dark. Each capture
// must run in its own invocation (second capture in one run renders
// transparent in this harness).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String golden,
    String expectText, {
    bool dark = true,
    bool scrollToBottom = false,
  }) async {
    AppColor.isDark = dark;
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        child,
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (scrollToBottom) {
      final state = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      state.position.jumpTo(state.position.maxScrollExtent);
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    expect(find.text(expectText), findsWidgets);
    expect(find.textContaining('بياناتك محفوظة على جهازك'), findsNothing);
    expect(find.textContaining('حدود حقيقية'), findsNothing);
    expect(find.textContaining('قناة المنبه'), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
  }

  testWidgets('subsettings location dark', (tester) async {
    await shot(
      tester,
      const ChangeLocationScreen(),
      'goldens/masjedy-subsettings-location-dark.png',
      'تغيير الموقع',
    );
  });
  testWidgets('subsettings prayer dark', (tester) async {
    await shot(
      tester,
      const PrayerSettingsScreen(),
      'goldens/masjedy-subsettings-prayer-dark.png',
      'إعدادات حساب الصلاة',
    );
  });
  testWidgets('subsettings adhan dark', (tester) async {
    await shot(
      tester,
      const AdhanSoundSettingsScreen(),
      'goldens/masjedy-subsettings-adhan-dark.png',
      'التنبيه وصوت الأذان',
    );
  });
  // Ahmed 2027-01-02: show the adhan screen in the other (light)
  // theme, with the selected-chip contrast fix.
  testWidgets('subsettings adhan light', (tester) async {
    await shot(
      tester,
      const AdhanSoundSettingsScreen(),
      'goldens/masjedy-subsettings-adhan-light.png',
      'التنبيه وصوت الأذان',
      dark: false,
    );
  });
  // Ahmed 2027-01-02: show the rest/bottom of the adhan page.
  testWidgets('subsettings adhan dark bottom', (tester) async {
    await shot(
      tester,
      const AdhanSoundSettingsScreen(),
      '../../your_files/masjedy-adhan-picker-2027-01-02/'
      'adhan-picker-dark-bottom.png',
      'منبه الفجر',
      scrollToBottom: true,
    );
  });
  testWidgets('subsettings adhan light bottom', (tester) async {
    await shot(
      tester,
      const AdhanSoundSettingsScreen(),
      '../../your_files/masjedy-adhan-picker-2027-01-02/'
      'adhan-picker-light-bottom.png',
      'منبه الفجر',
      dark: false,
      scrollToBottom: true,
    );
  });
  testWidgets('subsettings language dark', (tester) async {
    await shot(
      tester,
      const LocalizationScreen(),
      'goldens/masjedy-subsettings-language-dark.png',
      'اللغة',
    );
  });
  testWidgets('subsettings theme dark', (tester) async {
    await shot(
      tester,
      BlocProvider(create: (_) => ThemeCubit(), child: const ThemeScreen()),
      'goldens/masjedy-subsettings-theme-dark.png',
      'وضع السمة',
    );
  });
}
