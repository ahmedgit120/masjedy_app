import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Phase 2 adhkar: bundled OpenDua v0.0.5 dataset integrity,
/// search, counter, favorites and navigation. Offline only.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);

  late AdhkarDataset dataset;
  late String rawAsset;

  setUpAll(() {
    rawAsset = File(kAdhkarAssetPath).readAsStringSync();
    dataset = AdhkarRepository.parse(rawAsset);
  });

  group('dataset integrity', () {
    test('132 chapters, 267 entries, 19 tags, version pinned', () {
      expect(dataset.version, '0.0.5');
      expect(dataset.chapters, hasLength(132));
      expect(dataset.entries, hasLength(267));
      expect(dataset.tags, hasLength(19));
      expect(
        dataset.chapters.map((c) => c.number),
        List.generate(132, (i) => i + 1),
      );
      expect(
        dataset.entries.map((e) => e.number),
        List.generate(267, (i) => i + 1),
      );
      expect(dataset.entries.map((e) => e.id).toSet(), hasLength(267));
    });

    test('chapter entry counts match actual entries', () {
      for (final chapter in dataset.chapters) {
        expect(
          dataset.entriesOfChapter(chapter.id),
          hasLength(chapter.entryCount),
          reason: chapter.id,
        );
        expect(chapter.titleAr, isNotEmpty);
        expect(chapter.titleEn, isNotEmpty);
      }
    });

    test('every entry has content; recitations are complete', () {
      var recitations = 0;
      for (final entry in dataset.entries) {
        expect(entry.variations, isNotEmpty, reason: entry.id);
        expect(entry.repeat, greaterThanOrEqualTo(1));
        for (final variation in entry.variations) {
          expect(variation.blocks, isNotEmpty, reason: entry.id);
          for (final block in variation.blocks) {
            if (block.isRecitation) {
              recitations++;
              expect(block.arabic, isNotEmpty, reason: entry.id);
              expect(block.transliteration, isNotEmpty, reason: entry.id);
              expect(block.translation, isNotEmpty, reason: entry.id);
            } else {
              expect(
                (block.arabic ?? '').isNotEmpty ||
                    (block.textEn ?? '').isNotEmpty,
                isTrue,
                reason: entry.id,
              );
            }
          }
        }
      }
      expect(recitations, greaterThan(250));
    });

    test('morning/evening chapter: 24 entries, variations present', () {
      final entries = dataset.entriesOfChapter(kMorningEveningChapterId);
      expect(entries, hasLength(24));
      final withMorning = entries.where(
        (e) => e.variations.any((v) => v.id == 'morning'),
      );
      expect(withMorning, isNotEmpty);
      for (final entry in withMorning) {
        expect(entry.variations.any((v) => v.id == 'evening'), isTrue);
      }
      // A 3x entry exists for the counter (e.g. Al-Ikhlas block).
      expect(entries.any((e) => e.repeat == 3), isTrue);
    });

    test('attribution verbatim in asset, constant and docs', () {
      expect(dataset.attribution, kOpenDuaAttribution);
      final meta =
          (jsonDecode(rawAsset) as Map<String, dynamic>)['meta']
              as Map<String, dynamic>;
      expect(meta['license'], 'CC BY 4.0');
      expect(meta['attribution'], kOpenDuaAttribution);
      final docs = File('docs/content-licenses.md').readAsStringSync();
      expect(docs, contains(kOpenDuaAttribution));
      expect(docs, contains('OpenDua'));
    });

    test('no audio URLs or runtime API endpoints in the asset', () {
      expect(rawAsset, isNot(contains('audio.opendua.org')));
      expect(rawAsset, isNot(contains('.mp3')));
      expect(rawAsset, isNot(contains('api.opendua.org')));
    });
  });

  group('search', () {
    test('Arabic search ignores vowel marks', () {
      // Without tashkeel; the stored text has full tashkeel.
      final results = searchAdhkar(dataset, 'الحمد لله الذي احيانا');
      expect(results.map((e) => e.number), contains(1));
    });

    test('English and transliteration search', () {
      expect(
        searchAdhkar(dataset, 'morning and evening'),
        hasLength(greaterThanOrEqualTo(24)),
      );
      expect(searchAdhkar(dataset, 'aḥyānā').map((e) => e.number), contains(1));
    });

    test('chapter title search AR/EN; empty query is empty', () {
      expect(searchAdhkarChapters(dataset, 'الصباح والمساء').single.number, 27);
      expect(
        searchAdhkarChapters(dataset, 'before sleeping').single.number,
        28,
      );
      expect(searchAdhkar(dataset, '   '), isEmpty);
      expect(searchAdhkar(dataset, 'zzzz-no-match'), isEmpty);
    });

    test('category search AR/EN surfaces the category itself', () {
      expect(searchAdhkarCategories(dataset, 'السفر').single.id, 'travel');
      expect(searchAdhkarCategories(dataset, 'travel').single.id, 'travel');
      expect(
        searchAdhkarCategories(dataset, 'الحفظ').single.id,
        'protection-and-refuge',
      );
      expect(searchAdhkarCategories(dataset, '   '), isEmpty);
      expect(searchAdhkarCategories(dataset, 'zzzz-no-match'), isEmpty);
    });

    test('normalization unifies alef/ya/ta-marbuta', () {
      expect(normalizeAdhkarSearch('إِلَيْهِ'), 'اليه');
      expect(normalizeAdhkarSearch('مدرسة'), 'مدرسه');
    });
  });

  group('counter', () {
    test('counts to target, completes once, reset works', () {
      final counter = AdhkarCounter(3);
      expect(counter.increment(), isFalse);
      expect(counter.remaining, 2);
      expect(counter.increment(), isFalse);
      expect(counter.increment(), isTrue);
      expect(counter.isComplete, isTrue);
      expect(counter.increment(), isFalse);
      expect(counter.count, 3);
      counter.reset();
      expect(counter.count, 0);
      expect(counter.isComplete, isFalse);
    });
  });

  testWidgets('navigation: categories -> morning chapter -> counter, '
      'favorite persists', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(wrapScreenshot(AdhkarScreen(dataset: dataset)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('أذكار الصباح'), findsWidgets);
    expect(find.text('التصنيفات'), findsOneWidget);

    await tester.tap(find.text('أذكار الصباح').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    // Chapter screen: first morning entry + counter + footer exists
    // further down; counter starts at 0/1 for entry 75.
    expect(find.textContaining('العدّاد'), findsWidgets);
    final counter = find.byKey(const ValueKey('adhkar-counter-button')).first;
    await tester.tap(counter);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('اكتمل'), findsWidgets);

    // Favorite the first entry; it must persist to prefs.
    await tester.tap(find.byIcon(Icons.favorite_border).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.favorite), findsWidgets);
    final favorites = await AdhkarPreferences.loadFavorites();
    expect(favorites, hasLength(1));

    // Back to categories, favorites filter shows the entry.
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('المفضلة').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('لا توجد أذكار مفضلة'), findsNothing);
    expect(tester.takeException(), isNull);

    // Search field filters entries (Arabic, no tashkeel in query).
    await tester.tap(find.textContaining('المفضلة').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), 'باسمك اللهم أموت');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('أذكار النوم'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('phase4 collections resolve to real entries', () async {
    final dataset = await AdhkarRepository().load();
    final loved = entriesOfChapters(dataset, kLovedOnesChapterIds);
    final kids = entriesOfChapters(dataset, kKidsChapterIds);
    expect(loved.length, greaterThan(10));
    expect(kids.length, greaterThan(10));
    expect(loved.map((e) => e.id).toSet().length, loved.length);
    expect(kids.map((e) => e.id).toSet().length, kids.length);
  });
}
