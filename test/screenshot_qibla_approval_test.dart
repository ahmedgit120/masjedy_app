import 'package:flutter/material.dart';
import 'package:flutter_compass_plus/flutter_compass_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/qibla/qibla_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: Qibla next in approval sequence, dark + light.
// Kuwait City bearing 224.62; heading 200 = turn right ~25 degrees,
// showing dial, Kaaba marker and guidance together.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> shot(
    WidgetTester tester, {
    required bool dark,
    required String file,
  }) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        QiblaScreen(
          locationLoader: () async => const QiblaLocation(
            latitude: 29.3759,
            longitude: 47.9774,
            source: QiblaLocationSource.gps,
          ),
          compassStream: Stream.value(
            CompassEvent(heading: 200, accuracy: 5),
          ),
          declinationLoader: (_, _) async => 0,
          isAndroid: false,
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
    expect(find.text('القبلة'), findsOneWidget);
    expect(find.textContaining('لف يمين'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-qibla-approval-2027-01-02/$file',
      ),
    );
  }

  testWidgets('qibla dark screenshot', (tester) async {
    await shot(tester, dark: true, file: 'qibla-ar-390.png');
  });

  testWidgets('qibla light screenshot', (tester) async {
    await shot(tester, dark: false, file: 'qibla-light-ar-390.png');
  });
}
