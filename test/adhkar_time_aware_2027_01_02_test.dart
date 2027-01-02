import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/adhkar/data/adhkar_repository.dart';
import 'package:mosques_app/features/adhkar/models/adhkar_models.dart';
import 'package:mosques_app/features/adhkar/views/adhkar_chapter_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// Time-aware morning/evening adhkar (Ahmed 2027-01-02):
// أصبحنا in the morning, أمسينا at night, automatically.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AdhkarDataset dataset;
  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
    dataset = AdhkarRepository.parse(
      File(kAdhkarAssetPath).readAsStringSync(),
    );
  });

  test('clock boundary: morning 04:00-16:59, evening otherwise', () {
    expect(adhkarTimeVariationId(DateTime(2027, 1, 2, 3, 59)), 'evening');
    expect(adhkarTimeVariationId(DateTime(2027, 1, 2, 4)), 'morning');
    expect(adhkarTimeVariationId(DateTime(2027, 1, 2, 9)), 'morning');
    expect(adhkarTimeVariationId(DateTime(2027, 1, 2, 16, 59)), 'morning');
    expect(adhkarTimeVariationId(DateTime(2027, 1, 2, 17)), 'evening');
    expect(adhkarTimeVariationId(DateTime(2027, 1, 2, 23)), 'evening');
    expect(adhkarTimeVariationId(DateTime(2027, 1, 2, 0, 30)), 'evening');
  });

  test('all 6 morning/evening entries switch wording by time', () {
    final entries = dataset
        .entriesOfChapter(kMorningEveningChapterId)
        .where((e) => e.hasMorningEvening)
        .toList();
    expect(entries.length, 6);
    for (final e in entries) {
      final morning = e.defaultVariation(null, DateTime(2027, 1, 2, 8));
      final evening = e.defaultVariation(null, DateTime(2027, 1, 2, 20));
      expect(morning.id, 'morning', reason: '${e.number}');
      expect(evening.id, 'evening', reason: '${e.number}');
      expect(
        morning.blocks.first.arabic,
        isNot(evening.blocks.first.arabic),
        reason: '${e.number}',
      );
      // Explicit choice always wins over the clock.
      expect(
        e.defaultVariation('evening', DateTime(2027, 1, 2, 8)).id,
        'evening',
      );
    }
    final first = entries.first;
    expect(
      first.defaultVariation(null, DateTime(2027, 1, 2, 8)).blocks.first.arabic,
      contains('أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ'),
    );
    expect(
      first
          .defaultVariation(null, DateTime(2027, 1, 2, 20))
          .blocks
          .first
          .arabic,
      contains('أَمْسَيْنَا وَأَمْسَى الْمُلْكُ لِلَّهِ'),
    );
  });

  testWidgets('chapter screenshots: morning wording / evening wording',
      (tester) async {
    final boundaryKey = GlobalKey();
    final chapter = dataset.chapterById(kMorningEveningChapterId);
    Future<void> shot(DateTime now, String name, String needle) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: KeyedSubtree(
            key: UniqueKey(),
            child: wrapScreenshot(
              AdhkarChapterScreen(
                dataset: dataset,
                title: chapter.title(true),
                entries: dataset
                    .entriesOfChapter(chapter.id)
                    .where((e) => e.hasMorningEvening)
                    .toList(),
                initialFavorites: const {},
                nowOverride: now,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 200));
        if (i >= 4 && find.byType(Text).evaluate().isNotEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(
        find.textContaining(needle),
        findsWidgets,
        reason: name,
      );
      await tester.runAsync(() async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final out = File(
          '/home/hatch/workspace/your_files/masjedy-ui-reorg-2027-01-02/$name.png',
        );
        await out.parent.create(recursive: true);
        await out.writeAsBytes(bytes!.buffer.asUint8List());
      });
    }

    await shot(
      DateTime(2027, 1, 2, 8),
      'adhkar-morning-390',
      'أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ',
    );
    await shot(
      DateTime(2027, 1, 2, 20),
      'adhkar-evening-390',
      'أَمْسَيْنَا وَأَمْسَى الْمُلْكُ',
    );
  });
}
