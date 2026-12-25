import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Screenshot evidence for Ahmed (Phase 2 adhkar, Arabic):
/// categories home, morning chapter, and a tablet-width home.
/// Rendering from code, not a real device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  Future<void> capture(
    WidgetTester tester,
    GlobalKey boundaryKey,
    String fileName,
  ) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('/home/hatch/workspace/your_files/$fileName');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('adhkar Arabic screenshots', (tester) async {
    final dataset = AdhkarRepository.parse(
      File(kAdhkarAssetPath).readAsStringSync(),
    );
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(AdhkarScreen(dataset: dataset)),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await capture(tester, boundaryKey, 'masjedy-adhkar-home-ar.png');

    await tester.tap(find.text('أذكار الصباح').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await capture(tester, boundaryKey, 'masjedy-adhkar-morning-ar.png');

    // Transliteration on: bundled Noto Sans must render ṭ ḥ ḍ
    // without tofu boxes (Ahmed circled them 2026-12-23).
    await tester.tap(find.text('النطق بالحروف اللاتينية'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await capture(tester, boundaryKey, 'masjedy-adhkar-toggles-on.png');
    await tester.tap(find.text('النطق بالحروف اللاتينية'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    // Count the first entry once for the completed state.
    await tester.tap(find.byKey(const ValueKey('adhkar-counter-button')).first);
    await tester.pump(const Duration(milliseconds: 300));
    await capture(tester, boundaryKey, 'masjedy-adhkar-counter-ar.png');

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    // Open a category card: chapter screen design evidence.
    await tester.tap(find.text('الصلاة والمسجد').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await capture(tester, boundaryKey, 'masjedy-adhkar-category-open-ar.png');
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    tester.view.physicalSize = const Size(1668, 2388);
    await tester.pump(const Duration(milliseconds: 500));
    await capture(tester, boundaryKey, 'masjedy-adhkar-home-ar-tablet.png');

    // Search by category name: the category card itself appears.
    tester.view.physicalSize = const Size(780, 1688);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), 'السفر');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('السفر'), findsWidgets);
    await capture(tester, boundaryKey, 'masjedy-adhkar-search-category-ar.png');
  });
}
