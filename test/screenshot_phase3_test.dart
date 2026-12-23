import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/seasonal/kahf_repository.dart';
import 'package:mosques_app/features/seasonal/views/friday_screen.dart';
import 'package:mosques_app/features/seasonal/views/kahf_screen.dart';
import 'package:mosques_app/features/seasonal/views/ramadan_screen.dart';
import 'package:mosques_app/features/seasonal/views/seasonal_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Screenshot evidence for Ahmed (Phase 3, Arabic): hub, Ramadan
/// (Friday 3 Ramadan 1447, sample Cairo-like times), Friday
/// checklist, Al-Kahf reader, tablet hub. Rendering from code,
/// not a real device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  testWidgets('phase3 Arabic screenshots', (tester) async {
    final dataset = AdhkarRepository.parse(
      File(kAdhkarAssetPath).readAsStringSync(),
    );
    final verses = KahfRepository.parse(
      File(kKahfAssetPath).readAsStringSync(),
    );
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();

    Future<void> show(Widget child, String fileName) async {
      await tester.pumpWidget(
        RepaintBoundary(key: boundaryKey, child: wrapScreenshot(child)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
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

    final inSeason = DateTime(2026, 2, 20); // Friday, 3 Ramadan 1447
    await show(
      SeasonalScreen(now: inSeason, hijriOffset: 0),
      'masjedy-phase3-hub-ar.png',
    );

    final times = RamadanTimes(
      fajrHhMm: '05:12',
      maghribHhMm: '18:02',
      fajrInstant: DateTime.utc(2026, 2, 20, 3, 12),
      maghribInstant: DateTime.utc(2026, 2, 20, 16, 2),
      fajrTomorrowInstant: DateTime.utc(2026, 2, 21, 3, 11),
      timezoneIsFallback: false,
    );
    await show(
      RamadanScreen(
        now: DateTime.utc(2026, 2, 20, 10),
        hijriOffset: 0,
        timesLoader: () async => times,
        dataset: dataset,
      ),
      'masjedy-phase3-ramadan-ar.png',
    );

    await show(
      FridayScreen(
        now: inSeason,
        dataset: dataset,
        initialChecked: const {'ghusl', 'miswak', 'kahf'},
      ),
      'masjedy-phase3-friday-ar.png',
    );

    await show(KahfScreen(verses: verses), 'masjedy-phase3-kahf-ar.png');

    tester.view.physicalSize = const Size(1668, 2388);
    await show(
      SeasonalScreen(now: inSeason, hijriOffset: 0),
      'masjedy-phase3-hub-ar-tablet.png',
    );
  });
}
