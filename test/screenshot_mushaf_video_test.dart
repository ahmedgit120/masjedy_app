import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<int, List<MushafVerse>> data;
  setUpAll(() async { await setUpScreenshotHarness(); data = {19: await MushafRepository().loadSurah(19), 2: await MushafRepository().loadSurah(2)}; });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<void> shot(WidgetTester t, int surah, String name, Size size) async {
    final verses = data[surah]!;
    t.view.physicalSize = size; t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(wrapScreenshot(MushafReaderScreen(surah: surah, verses: verses, initialBookmarks: const [])));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
    await t.pump(); await t.pump(const Duration(milliseconds: 300));
    expect(t.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../../your_files/masjedy-mushaf-video-2027-01-01/$name.png'));
  }
  testWidgets('maryam 390', (t) => shot(t, 19, 'maryam-390', const Size(780, 1688)));
  testWidgets('baqara 390', (t) => shot(t, 2, 'baqara-390', const Size(780, 1688)));
  testWidgets('maryam 320', (t) => shot(t, 19, 'maryam-320', const Size(640, 1422)));
}
