import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_screen.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MushafVerse> verses;
  setUpAll(() async {
    await setUpScreenshotHarness();
    verses = await MushafRepository().loadSurah(2);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String name, {
    Locale locale = const Locale('ar'),
    Size size = const Size(780, 1688),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrapScreenshot(child, locale: locale));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1200)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        '../../your_files/masjedy-phase1-2027-01-01/$name.png',
      ),
    );
  }

  testWidgets('phase1 screenshots', (tester) async {
    await shot(
      tester,
      MushafReaderScreen(
        surah: 2,
        verses: verses,
        initialBookmarks: const [],
      ),
      'mushaf-pages-ar-390',
    );
    await shot(
      tester,
      MushafReaderScreen(
        surah: 2,
        verses: verses,
        initialBookmarks: const [],
      ),
      'mushaf-pages-ar-320',
      size: const Size(640, 1422),
    );
    await shot(
      tester,
      MushafReaderScreen(
        surah: 2,
        verses: verses,
        initialBookmarks: const [],
      ),
      'mushaf-pages-en-390',
      locale: const Locale('en'),
    );
    await shot(tester, const MushafScreen(), 'mushaf-list-ar-390');
    await shot(
      tester,
      RecitationsScreen(
        previewPlayer: true,
        initialTracks: RecitationsRepository().tracksFor(
          defaultReciters.first,
        ),
      ),
      'recitations-player-ar-390',
    );
    await shot(
      tester,
      RecitationsScreen(
        previewPlayer: true,
        initialTracks: RecitationsRepository().tracksFor(
          defaultReciters.first,
        ),
      ),
      'recitations-player-en-320',
      locale: const Locale('en'),
      size: const Size(640, 1422),
    );
  });
}
