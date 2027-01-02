import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/tasbih/tasbih_screen.dart';
import 'package:mosques_app/features/tasbih/tasbih_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: tasbih next in approval sequence, dark + light.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> shot(
    WidgetTester tester, {
    required bool dark,
    required String file,
    int count = 13,
    int target = 33,
  }) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        TasbihScreen(
          initialState: TasbihState(
            count: count,
            target: target,
            roundsToday: 1,
            totalToday: 46,
            dateKey: tasbihDateKey(DateTime.now()),
          ),
          onSave: (_) async {},
        ),
        locale: const Locale('ar'),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('السبحة'), findsOneWidget);
    expect(find.text('$count'), findsOneWidget);
    expect(find.text('المتبقي ${target - count}'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-tasbih-approval-2027-01-02/$file',
      ),
    );
  }

  testWidgets('tasbih dark screenshot', (tester) async {
    await shot(tester, dark: true, file: 'tasbih-ar-390.png');
  });

  testWidgets('tasbih light screenshot', (tester) async {
    await shot(tester, dark: false, file: 'tasbih-light-ar-390.png');
  });

  // Ahmed 2027-01-02: bead ring must adapt to 100/500/1000 too.
  testWidgets('tasbih target 100 screenshot', (tester) async {
    await shot(
      tester,
      dark: true,
      file: 'tasbih-100-ar-390.png',
      count: 47,
      target: 100,
    );
  });
}
