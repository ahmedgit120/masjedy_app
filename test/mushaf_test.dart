import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/core/services/delete_my_data_service.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Mushaf asset integrity (Tanzil Uthmani v1.1 verbatim)', () {
    test('bundled asset parses to 114 surahs / 6236 verses in order', () async {
      final surahs = await MushafRepository().load();
      expect(surahs.length, 114);
      var total = 0;
      for (var i = 0; i < 114; i++) {
        expect(
          surahs[i].length,
          kSurahs[i].verseCount,
          reason: 'surah ${i + 1}',
        );
        for (var v = 0; v < surahs[i].length; v++) {
          expect(surahs[i][v].surah, i + 1);
          expect(surahs[i][v].number, v + 1);
          expect(surahs[i][v].text.trim(), isNotEmpty);
        }
        total += surahs[i].length;
      }
      expect(total, 6236);
      // Spot checks against the published Tanzil text.
      expect(surahs[0][0].text, startsWith('بِسْمِ'));
      expect(surahs[17].length, 110); // Al-Kahf
      expect(surahs[113].length, 6); // An-Nas
    });

    test('asset bytes are pinned (any text edit breaks this)', () async {
      final data = await rootBundle.load(kMushafAssetPath);
      expect(data.lengthInBytes, 1396087);
      // SHA-256 6933e133...ec5f recorded in docs/content-licenses.md;
      // length + full parse + copyright block pin the content here
      // (no crypto dependency is bundled for a hash in tests).
      final raw = String.fromCharCodes(data.buffer.asUint8List());
      expect(raw, contains('#  Tanzil Quran Text (Uthmani, Version 1.1)'));
      expect(raw, contains('Creative Commons Attribution 3.0'));
      expect(raw, contains('CHANGING IT IS NOT ALLOWED'));
    });

    test('parser rejects truncated / edited / copyright-less assets', () {
      expect(() => MushafRepository.parse('1|1|بسم\n'), throwsFormatException);
      expect(
        () => MushafRepository.parse(
          '1|2|نص\n# Tanzil Quran Text (Uthmani, Version 1.1)\n',
        ),
        throwsFormatException,
      );
    });

    test('metadata sums to 6236 and global index is correct', () {
      expect(kSurahs.length, 114);
      expect(kSurahs.fold<int>(0, (a, s) => a + s.verseCount), 6236);
      expect(globalVerseIndex(1, 1), 1);
      expect(globalVerseIndex(2, 1), 8);
      expect(globalVerseIndex(114, 6), 6236);
    });
  });

  group('surah search', () {
    test('Arabic, transliteration, and number queries', () {
      expect(searchSurahs('').length, 114);
      expect(searchSurahs('الكهف').single.number, 18);
      expect(searchSurahs('كهف').single.number, 18);
      expect(searchSurahs('kahf').single.number, 18);
      expect(searchSurahs('Al-Kahf').single.number, 18);
      expect(searchSurahs('18').single.number, 18);
      expect(searchSurahs('يس').single.number, 36);
      expect(searchSurahs('baqarah').single.number, 2);
      expect(searchSurahs('zzzz'), isEmpty);
    });
  });

  group('MushafStore persistence', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('last-read, bookmarks, khatmah round-trip', () async {
      expect(await MushafStore.loadLastRead(), isNull);
      await MushafStore.markRead(const MushafPosition(18, 10));
      expect(await MushafStore.loadLastRead(), const MushafPosition(18, 10));
      expect(await MushafStore.loadKhatmahFurthest(), globalVerseIndex(18, 10));

      // Going backwards does not rewind khatmah progress.
      await MushafStore.markRead(const MushafPosition(2, 5));
      expect(await MushafStore.loadKhatmahFurthest(), globalVerseIndex(18, 10));

      var bookmarks = await MushafStore.toggleBookmark(
        const MushafPosition(36, 1),
      );
      bookmarks = await MushafStore.toggleBookmark(const MushafPosition(18, 1));
      expect(bookmarks, [
        const MushafPosition(18, 1),
        const MushafPosition(36, 1),
      ]);
      bookmarks = await MushafStore.toggleBookmark(const MushafPosition(18, 1));
      expect(bookmarks, [const MushafPosition(36, 1)]);
    });

    test('new khatmah counts completion only at the last verse', () async {
      await MushafStore.markRead(const MushafPosition(114, 6));
      await MushafStore.startNewKhatmah();
      expect(await MushafStore.loadKhatmahCompleted(), 1);
      expect(await MushafStore.loadKhatmahFurthest(), 0);
      await MushafStore.markRead(const MushafPosition(1, 1));
      await MushafStore.startNewKhatmah();
      expect(await MushafStore.loadKhatmahCompleted(), 1);
    });

    test('invalid stored positions are ignored, never crash', () async {
      SharedPreferences.setMockInitialValues({
        MushafStore.kLastReadKey: '999:1',
        MushafStore.kBookmarksKey: ['x', '2:9999', '18:1'],
      });
      expect(await MushafStore.loadLastRead(), isNull);
      expect(await MushafStore.loadBookmarks(), [const MushafPosition(18, 1)]);
    });

    test('delete-my-data clears all Mushaf state', () async {
      final hiveDir = await Directory.systemTemp.createTemp('mushaf_hive');
      Hive.init(hiveDir.path);
      await MushafStore.markRead(const MushafPosition(18, 10));
      await MushafStore.toggleBookmark(const MushafPosition(18, 1));
      await MushafStore.saveFontScale(1.3);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isNotEmpty);

      await DeleteMyDataService.deleteAll(
        cancelNotifications: () async => true,
        cancelBackgroundTasks: () async => true,
        clearImageCache: () async {},
      );

      expect(prefs.getKeys(), {'delete_my_data_tombstone_v1'});
      expect(await MushafStore.loadLastRead(), isNull);
      expect(await MushafStore.loadBookmarks(), isEmpty);
      expect(await MushafStore.loadKhatmahFurthest(), 0);
    });
  });

  group('Mushaf widgets', () {
    late List<MushafVerse> ikhlasVerses;
    setUpAll(() async {
      await setUpScreenshotHarness();
      ikhlasVerses = await MushafRepository().loadSurah(112);
    });
    setUp(() => SharedPreferences.setMockInitialValues({}));

    // One testWidgets with sequential pumps, like seasonal_test:
    // EasyLocalization does not reliably re-init across separate
    // testWidgets in one file.
    testWidgets('list/search/reader/bookmark/responsive/semantics', (
      tester,
    ) async {
      Future<void> pumpAt(
        Widget child, {
        Size size = const Size(780, 1688),
        Locale locale = const Locale('ar'),
      }) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 2;
        await tester.pumpWidget(wrapScreenshot(child, locale: locale));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 400)),
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }

      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();

      // Reader: tap marks last-read; bookmark toggles.
      final verses = ikhlasVerses;
      await pumpAt(
        MushafReaderScreen(
          surah: 112,
          verses: verses,
          initialBookmarks: const [],
        ),
      );
      // Default is 604-page mode; switch to verse cards.
      expect(find.byType(PageView), findsOneWidget);
      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pumpAndSettle();
      expect(find.text(verses[0].text), findsOneWidget);
      await tester.tap(find.text(verses[0].text));
      await tester.pumpAndSettle();
      expect(await MushafStore.loadLastRead(), const MushafPosition(112, 1));
      await tester.tap(find.byIcon(Icons.bookmark_border).first);
      await tester.pumpAndSettle();
      expect(await MushafStore.loadBookmarks(), [const MushafPosition(112, 1)]);

      // List with continue/khatmah/bookmarks + semantics labels.
      await pumpAt(
        const MushafScreen(
          initialLastRead: MushafPosition(18, 10),
          initialBookmarks: [MushafPosition(36, 1)],
          initialKhatmahFurthest: 3118,
          initialKhatmahCompleted: 1,
        ),
      );
      expect(find.text('المصحف'), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(r'الفاتحة')), findsWidgets);
      expect(
        find.bySemanticsLabel(RegExp(r'تقدم الختمة 50 بالمئة')),
        findsWidgets,
      );

      // Search filters, then a row opens the reader.
      await tester.enterText(find.byType(TextField), 'يس');
      await tester.pumpAndSettle();
      expect(find.text('البقرة'), findsNothing);
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('الفاتحة').first);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(MushafReaderScreen), findsOneWidget);
      expect(find.textContaining('بِسْمِ'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Responsive: small phone AR, tablet EN (overflow check).
      await pumpAt(
        const MushafScreen(
          initialLastRead: MushafPosition(2, 255),
          initialBookmarks: [MushafPosition(2, 255)],
          initialKhatmahFurthest: 262,
          initialKhatmahCompleted: 0,
        ),
        size: const Size(640, 1136),
      );
      await pumpAt(
        const MushafScreen(
          initialLastRead: MushafPosition(2, 255),
          initialBookmarks: [MushafPosition(2, 255)],
          initialKhatmahFurthest: 262,
          initialKhatmahCompleted: 0,
        ),
        size: const Size(1536, 2048),
        locale: const Locale('en'),
      );
      semantics.dispose();
    });
  });
}
