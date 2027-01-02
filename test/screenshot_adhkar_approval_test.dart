import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: adhkar next in approval sequence, dark +
// light, morning/evening wording follows the clock.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> shot(
    WidgetTester tester, {
    required bool dark,
    required DateTime now,
    required String phrase,
    required String file,
  }) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final dataset = AdhkarRepository.parse(
      File(kAdhkarAssetPath).readAsStringSync(),
    );
    await tester.pumpWidget(
      wrapScreenshot(
        AdhkarScreen(dataset: dataset, now: now),
        locale: const Locale('ar'),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(phrase), findsOneWidget);
    expect(find.byType(BabyAdhkarIcon), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-adhkar-approval-2027-01-02/$file',
      ),
    );
  }

  testWidgets('adhkar dark evening screenshot', (tester) async {
    await shot(
      tester,
      dark: true,
      now: DateTime(2027, 1, 2, 20),
      phrase: 'أمسينا وأمسى الملك لله',
      file: 'adhkar-ar-390.png',
    );
  });

  testWidgets('adhkar light morning screenshot', (tester) async {
    await shot(
      tester,
      dark: false,
      now: DateTime(2027, 1, 2, 7),
      phrase: 'أصبحنا وأصبح الملك لله',
      file: 'adhkar-light-ar-390.png',
    );
  });
}
