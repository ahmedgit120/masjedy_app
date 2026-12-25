import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_screen.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:mosques_app/features/recitations/recitations_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

List<RecitationTrack> _tracks() => [
  for (final r in pocReciters)
    for (final s in [1, 2])
      RecitationTrack(
        reciter: r,
        surah: s,
        url: 'https://example.invalid/$s.mp3',
        durationMs: s == 1
            ? (r == pocReciters.first ? 52000 : 57000)
            : (r == pocReciters.first ? 7540000 : 11957000),
      ),
];

String _id(int reciter, int surah) => _tracks()
    .firstWhere((t) => t.reciter == pocReciters[reciter] && t.surah == surah)
    .id;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({
      'recitations_poc_catalogue_v1': jsonEncode(
        _tracks().map((t) => t.toJson()).toList(),
      ),
    });
  });

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String name, {
    Locale locale = const Locale('ar'),
  }) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: wrapScreenshot(child, locale: locale),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Settle animations (sheet/search field) so the boundary is
    // actually painted before capture; otherwise Arabic shots in
    // a full-suite run came out blank white.
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 10),
    );
    expect(tester.takeException(), isNull, reason: name);
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/home/hatch/workspace/your_files/$name',
      ).writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('1 mushaf entry', (tester) async {
    await shot(
      tester,
      const MushafScreen(initialBookmarks: [], initialKhatmahFurthest: 0),
      'masjedy-recitations-01-mushaf-entry.png',
    );
  });

  testWidgets('2 alafasy not downloaded', (tester) async {
    await shot(
      tester,
      RecitationsScreen(initialTracks: _tracks()),
      'masjedy-recitations-02-alafasy.png',
    );
  });

  testWidgets('3 husary selected', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialTracks: _tracks(),
        initialReciter: pocReciters[1],
      ),
      'masjedy-recitations-03-husary.png',
    );
  });

  testWidgets('4 downloading progress', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialTracks: _tracks(),
        initialStates: {
          _id(0, 1): DownloadState.downloading,
          _id(0, 2): DownloadState.notDownloaded,
        },
        initialProgress: {_id(0, 1): 0.45},
      ),
      'masjedy-recitations-04-downloading.png',
    );
  });

  testWidgets('5 paused', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialTracks: _tracks(),
        initialStates: {_id(0, 1): DownloadState.paused},
      ),
      'masjedy-recitations-05-paused.png',
    );
  });

  testWidgets('6 downloaded offline', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialTracks: _tracks(),
        initialStates: {
          _id(0, 1): DownloadState.downloaded,
          _id(0, 2): DownloadState.downloaded,
        },
      ),
      'masjedy-recitations-06-downloaded.png',
    );
  });

  testWidgets('7 failed', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialTracks: _tracks(),
        initialStates: {_id(0, 1): DownloadState.failed},
      ),
      'masjedy-recitations-07-failed.png',
    );
  });

  testWidgets('8 player playing', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialTracks: _tracks(),
        previewPlayer: true,
        initialStates: {_id(0, 1): DownloadState.downloaded},
      ),
      'masjedy-recitations-08-player.png',
    );
  });

  testWidgets('9 offline error', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialTracks: _tracks(),
        initialError:
            'تعذر الاتصال بـMP3Quran. السور المنزلة تعمل دون إنترنت بعد أول تحميل.',
        initialStates: {_id(0, 1): DownloadState.downloaded},
      ),
      'masjedy-recitations-09-offline-error.png',
    );
  });

  testWidgets('11 reciter bottom sheet', (tester) async {
    final reciters = [
      ...pocReciters,
      Reciter(
        code: 'ibrahim-akhdar/r1',
        nameAr: 'إبراهيم الأخضر',
        nameEn: 'إبراهيم الأخضر',
        riwayahAr: 'حَفْص عَن عَاصِم',
        surahs: [for (var s = 1; s <= 114; s++) s],
        audioBase: 'https://example.invalid/',
      ),
      Reciter(
        code: 'abubakr-shatri/r1',
        nameAr: 'شيخ أبو بكر الشاطري',
        nameEn: 'شيخ أبو بكر الشاطري',
        riwayahAr: 'حَفْص عَن عَاصِم',
        surahs: [for (var s = 1; s <= 114; s++) s],
        audioBase: 'https://example.invalid/',
      ),
      Reciter(
        code: 'ahmad-ajmi/r1',
        nameAr: 'أحمد بن علي العجمي',
        nameEn: 'أحمد بن علي العجمي',
        riwayahAr: 'حَفْص عَن عَاصِم',
        surahs: [for (var s = 1; s <= 114; s++) s],
        audioBase: 'https://example.invalid/',
      ),
      Reciter(
        code: 'ahmad-naina/r1',
        nameAr: 'أحمد نعينع',
        nameEn: 'أحمد نعينع',
        riwayahAr: 'حَفْص عَن عَاصِم',
        surahs: [for (var s = 1; s <= 114; s++) s],
        audioBase: 'https://example.invalid/',
      ),
      Reciter(
        code: 'idrees-abkar/r1',
        nameAr: 'إدريس أبكر',
        nameEn: 'إدريس أبكر',
        riwayahAr: 'حَفْص عَن عَاصِم',
        surahs: [for (var s = 1; s <= 114; s++) s],
        audioBase: 'https://example.invalid/',
      ),
      Reciter(
        code: 'yassen-jazairi/r1',
        nameAr: 'القارئ ياسين',
        nameEn: 'القارئ ياسين',
        riwayahAr: 'وَرْش عَن نَافِع',
        surahs: [for (var s = 1; s <= 114; s++) s],
        audioBase: 'https://example.invalid/',
      ),
      Reciter(
        code: 'laayoun-kouchi/r1',
        nameAr: 'العيون الكوشي',
        nameEn: 'العيون الكوشي',
        riwayahAr: 'وَرْش عَن نَافِع',
        surahs: [for (var s = 1; s <= 114; s++) s],
        audioBase: 'https://example.invalid/',
      ),
      Reciter(
        code: 'ibrahim-jibreen/r1',
        nameAr: 'إبراهيم الجبرين',
        nameEn: 'إبراهيم الجبرين',
        riwayahAr: 'حَفْص عَن عَاصِم',
        surahs: [for (var s = 1; s <= 107; s++) s],
        audioBase: 'https://example.invalid/',
      ),
    ];
    await shot(
      tester,
      RecitationsScreen(
        initialReciters: reciters,
        initialTracks: _tracks(),
        openReciterSheetOnStart: true,
      ),
      'masjedy-recitations-11-reciter-sheet.png',
    );
  });

  testWidgets('12 full surah list', (tester) async {
    await shot(
      tester,
      RecitationsScreen(
        initialReciters: pocReciters,
        initialTracks: RecitationsRepository().tracksFor(pocReciters.first),
      ),
      'masjedy-recitations-12-full-list.png',
    );
  });

  testWidgets('10 english', (tester) async {
    await shot(
      tester,
      RecitationsScreen(initialTracks: _tracks()),
      'masjedy-recitations-10-english.png',
      locale: const Locale('en'),
    );
  });
}
