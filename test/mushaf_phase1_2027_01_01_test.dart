import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_pages.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/recitation/mushaf_recitation_card.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MushafVerse> verses;
  setUpAll(() async {
    await setUpScreenshotHarness();
    verses = await MushafRepository().loadSurah(1);
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('604-page pagination data is complete and ordered', () {
    expect(kMushafPageStarts.length, 604);
    expect(kMushafPageStarts.first.surah, 1);
    expect(kMushafPageStarts.last.page, 604);
    final counts = [for (final s in kSurahs) s.verseCount];
    expect(mushafPageFor(1, 1, counts), 1);
    expect(mushafPageFor(2, 1, counts), 2);
    expect(mushafPageFor(2, 5, counts), 2);
    expect(mushafPageFor(2, 6, counts), 3);
    expect(mushafPageFor(114, 6, counts), 604);
    expect(mushafJuzFor(2, 142, counts), 2);
    expect(kMushafJuzStarts.length, 30);
  });

  testWidgets('reader defaults to mushaf pages with flipping', (tester) async {
    await tester.pumpWidget(
      wrapScreenshot(
        MushafReaderScreen(
          surah: 1,
          verses: verses,
          initialLastRead: const MushafPosition(1, 1),
          initialBookmarks: const [],
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(PageView), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(MushafRecitationCard), findsOneWidget);
    expect(find.textContaining('قريبًا'), findsNothing);
    expect(tester.takeException(), isNull);

    // Player: X close + LTR times (sequential pump, harness limit).
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        RecitationsScreen(
          previewPlayer: true,
          initialTracks: RecitationsRepository().tracksFor(
            defaultReciters.first,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.text('0:18'), findsOneWidget);
    expect(find.text('0:52'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('reciter name falls back across locales', () {
    const r = Reciter(code: 'x/r1', nameAr: '', nameEn: 'X');
    expect(r.name(true), 'X');
  });
}
