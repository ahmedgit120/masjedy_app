import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AppColor.isDark = true);

  test('light palette is light surfaces with dark text', () {
    AppColor.isDark = false;
    expect(AppColor.surfaceDim.computeLuminance(), greaterThan(0.7));
    expect(AppColor.surfaceContainer.computeLuminance(), greaterThan(0.9));
    expect(AppColor.onSurface.computeLuminance(), lessThan(0.05));
    expect(AppColor.primaryColor1.computeLuminance(), lessThan(0.15));
  });

  test('dark palette is the navy/gold design', () {
    // Updated 2027-01-02: the dark palette moved to the navy/gold
    // reference design; the old hexes were stale expectations.
    AppColor.isDark = true;
    expect(AppColor.surfaceDim, const Color(0xFF050D1D));
    expect(AppColor.primaryColor1, const Color(0xFFD9B36A));
    expect(AppColor.onSurface, const Color(0xFFEDE6D4));
  });

  test('cubit switches, persists and restores light', () async {
    SharedPreferences.setMockInitialValues({});
    final cubit = ThemeCubit();
    await Future<void>.delayed(Duration.zero);
    await cubit.setDark(false);
    expect(cubit.state.isDark, isFalse);
    expect(cubit.state.themeMode, ThemeMode.light);
    expect(AppColor.isDark, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('theme_mode'), isFalse);
    await cubit.close();

    final restored = ThemeCubit();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(restored.state.isDark, isFalse);
    restored.resetForDelete();
    expect(restored.state.isDark, isTrue);
    await restored.close();
  });
}
