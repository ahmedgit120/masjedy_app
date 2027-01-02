import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mosques_app/features/mushaf/views/mushaf_reader_screen.dart';

import 'screenshot_mosque_harness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mushaf/mushaf_pages.dart';
import 'package:mosques_app/features/mushaf/mushaf_repository.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Aggressive Phase-1 regression tests (2027-01-01): pagination
/// coverage, host allowlist, catalogue fallback, download resume,
/// ayah-timing parsing. Network is faked at the Dio adapter.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions) handler;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

Map<String, dynamic> _entry(String code, String name) => {
  'code': code,
  'reciter': {'name': name},
  'riwayahs': [
    {'name': 'حفص'},
  ],
  'style': 'murattal',
  'coverage': {
    'surahs': [1, 2, 2, 0, 115, -3],
  },
  'audio': {
    'base': 'https://server8.mp3quran.net/afs/',
    'files': {'original': '{surah:03d}.mp3'},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('aggressive_phase1');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tmp.path,
        );
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('604 pages cover 6236 verses exactly once, juz ordered', () {
    final counts = [for (final s in kSurahs) s.verseCount];
    var covered = 0;
    for (var page = 1; page <= kMushafPageCount; page++) {
      final start = kMushafPageStarts[page - 1];
      expect(start.page, page);
      expect(start.verse, inInclusiveRange(1, counts[start.surah - 1]));
      expect(mushafPageFor(start.surah, start.verse, counts), page);
      final endGlobal = page < kMushafPageCount
          ? globalVerseIndex(
              kMushafPageStarts[page].surah,
              kMushafPageStarts[page].verse,
            )
          : kMushafVerseCount + 1;
      final size = endGlobal - globalVerseIndex(start.surah, start.verse);
      expect(size, greaterThan(0), reason: 'page $page empty');
      covered += size;
    }
    expect(covered, kMushafVerseCount);
    expect(mushafPageFor(114, 6, counts), 604);
    expect(mushafJuzFor(114, 6, counts), 30);
    expect(mushafJuzFor(1, 1, counts), 1);
    for (var i = 0; i < 30; i++) {
      final j = kMushafJuzStarts[i];
      expect(mushafJuzFor(j.$1, j.$2, counts), i + 1);
    }
  });

  test('host allowlist rejects lookalikes, userinfo, ports, http', () {
    expect(
      isAllowedRecitationUrl('https://server8.mp3quran.net/afs/001.mp3'),
      isTrue,
    );
    expect(isAllowedRecitationUrl('https://mp3quran.net/x.mp3'), isTrue);
    expect(
      isAllowedRecitationUrl('https://api.mp3quran.net/v4/recitations'),
      isTrue,
    );
    for (final bad in [
      'http://server8.mp3quran.net/001.mp3',
      'https://mp3quran.net.evil.com/001.mp3',
      'https://evilmp3quran.net/001.mp3',
      'https://mp3quran.net@evil.com/001.mp3',
      'https://user:pass@server8.mp3quran.net/001.mp3',
      'https://server8.mp3quran.net:8443/001.mp3',
      'https://server8.mp3quran.net./001.mp3',
      'https://127.0.0.1/001.mp3',
      'file:///etc/passwd',
      'not a url',
      '',
    ]) {
      expect(isAllowedRecitationUrl(bad), isFalse, reason: bad);
    }
  });

  test('catalogue sanitizes surah coverage; tracks stay in range', () {
    final r = Reciter.fromApi(_entry('x/r1', 'X'), ar: true);
    expect(r.surahs, [1, 2]);
    final tracks = RecitationsRepository().tracksFor(r);
    expect(tracks.map((t) => t.surah), [1, 2]);
    expect(tracks.first.surahNameAr, 'الفاتحة');
  });

  test('partial catalogue fetch does not shrink a larger cache', () async {
    final cached = [
      for (var i = 0; i < 5; i++)
        Reciter(
          code: 'cached$i/r1',
          nameAr: 'قارئ $i',
          nameEn: 'C$i',
          surahs: const [1],
          audioBase: 'https://server8.mp3quran.net/afs/',
        ).toJson(),
    ];
    SharedPreferences.setMockInitialValues({
      'recitations_catalogue_v2': jsonEncode(cached),
    });
    var calls = 0;
    final dio = Dio()
      ..httpClientAdapter = _Adapter((options) async {
        calls++;
        if (calls == 1) {
          return _json({
            'data': [
              _entry('only/r1', 'واحد'),
              _entry('two/r1', 'اتنين'),
              _entry('three/r1', 'تلاتة'),
            ],
            'links': {'next': '/v4/recitations?cursor=next'},
          });
        }
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      });
    final reciters = await RecitationsRepository(dio).fetchReciters();
    expect(reciters.length, 5, reason: 'partial 3 must not replace cached 5');
  });

  test('malformed cache entries are skipped, good ones kept', () async {
    SharedPreferences.setMockInitialValues({
      'recitations_catalogue_v2': jsonEncode([
        {'code': 42},
        Reciter(
          code: 'ok/r1',
          nameAr: 'تمام',
          nameEn: 'Ok',
          surahs: const [1, 999],
          audioBase: 'https://server8.mp3quran.net/afs/',
        ).toJson(),
        'garbage',
      ]),
    });
    final cached = await RecitationsRepository().cachedReciters();
    expect(cached.map((r) => r.code), ['ok/r1']);
    expect(cached.single.surahs, [1]);
  });

  test('ayah timings parse skips malformed/invalid rows', () {
    final t = AyahTiming.parse({
      'data': [
        [1, 0, 1000],
        ['x', 0, 1],
        [2, 5000, 4000],
        [3, -5, 10],
        [2, 1000, 2000],
        [2, 1000, 2000],
        'junk',
        [4],
      ],
    });
    expect(t.map((e) => e.ayah), [1, 2]);
    expect(AyahTiming.parse('junk'), isEmpty);
    expect(AyahTiming.parse(null), isEmpty);
  });

  RecitationTrack track({int? bytes}) => RecitationTrack(
    reciter: defaultReciters.first,
    surah: 1,
    url: 'https://server8.mp3quran.net/afs/001.mp3',
    bytes: bytes,
  );
  // Minimal MP3: ID3 header + payload.
  final mp3 = <int>[...utf8.encode('ID3'), ...List.filled(97, 7)];

  test('resume with 206 appends tail, not truncates to tail', () async {
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter((options) async {
          expect(options.headers['Range'], 'bytes=40-');
          return ResponseBody.fromBytes(
            mp3.sublist(40),
            206,
            headers: {
              Headers.contentLengthHeader: ['${mp3.length - 40}'],
              'content-range': ['bytes 40-${mp3.length - 1}/${mp3.length}'],
            },
          );
        }),
    );
    final t = track(bytes: mp3.length);
    final part = File('${tmp.path}/recitations/${t.id}.mp3.part');
    await part.parent.create(recursive: true);
    await part.writeAsBytes(mp3.sublist(0, 40));
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.downloaded);
    expect(await (await dm.fileFor(t)).readAsBytes(), mp3);
  });

  test('resume when server ignores Range (200) rewrites whole file', () async {
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter(
          (options) async => ResponseBody.fromBytes(
            mp3,
            200,
            headers: {
              Headers.contentLengthHeader: ['${mp3.length}'],
            },
          ),
        ),
    );
    final t = track(bytes: mp3.length);
    final part = File('${tmp.path}/recitations/${t.id}.mp3.part');
    await part.parent.create(recursive: true);
    await part.writeAsBytes(mp3.sublist(0, 40));
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.downloaded);
    expect(await (await dm.fileFor(t)).readAsBytes(), mp3);
  });

  test('HTML error page is never marked downloaded', () async {
    final html = utf8.encode('<html>not audio</html>');
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter(
          (options) async => ResponseBody.fromBytes(
            html,
            200,
            headers: {
              Headers.contentLengthHeader: ['${html.length}'],
            },
          ),
        ),
    );
    final t = track();
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.failed);
    expect(await (await dm.fileFor(t)).exists(), isFalse);
  });

  test('redirect to a non-MP3Quran host is refused', () async {
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter((options) async {
          if (options.uri.host == 'evil.example') {
            return ResponseBody.fromBytes(mp3, 200);
          }
          return ResponseBody.fromBytes(
            const [],
            302,
            headers: {
              'location': ['https://evil.example/001.mp3'],
            },
          );
        }),
    );
    final t = track();
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.failed);
    expect(await (await dm.fileFor(t)).exists(), isFalse);
  });

  test('downloadAll skips downloaded, counts failures, can cancel', () async {
    var requests = 0;
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter((options) async {
          requests++;
          if (options.uri.path.endsWith('002.mp3')) {
            return ResponseBody.fromString('no', 404);
          }
          return ResponseBody.fromBytes(
            mp3,
            200,
            headers: {
              Headers.contentLengthHeader: ['${mp3.length}'],
            },
          );
        }),
    );
    final tracks = [
      for (final s in [1, 2, 3])
        RecitationTrack(
          reciter: defaultReciters.first,
          surah: s,
          url: defaultReciters.first.urlFor(s),
        ),
    ];
    final done = File('${tmp.path}/recitations/${tracks[0].id}.mp3');
    await done.parent.create(recursive: true);
    await done.writeAsBytes(mp3);
    await dm.downloadAll(tracks);
    expect(requests, 2, reason: 'already-downloaded surah not refetched');
    expect(dm.states[tracks[0].id], DownloadState.downloaded);
    expect(dm.states[tracks[1].id], DownloadState.failed);
    expect(dm.states[tracks[2].id], DownloadState.downloaded);
    expect(dm.downloadAllRunning, isFalse);
    expect(dm.downloadAllProgress, (2, 3));
  });

  test('verse repeat gate: exact counts, no double-count on repeat events', () {
    final gate = VerseRepeatGate(repeat: 3);
    // Verse is 1000..5000ms. Events before end: keep playing.
    expect(gate.onPosition(4999, 5000), VerseRepeatAction.keepPlaying);
    // First event at/past end: seek back (plays 2 and 3), and the
    // burst of further events past end before the seek lands must
    // not burn the remaining repeats.
    expect(gate.onPosition(5000, 5000), VerseRepeatAction.seekToStart);
    expect(gate.onPosition(5100, 5000), VerseRepeatAction.keepPlaying);
    expect(gate.onPosition(5200, 5000), VerseRepeatAction.keepPlaying);
    // Back inside the verse, then end again.
    expect(gate.onPosition(2000, 5000), VerseRepeatAction.keepPlaying);
    expect(gate.onPosition(5000, 5000), VerseRepeatAction.seekToStart);
    expect(gate.onPosition(2000, 5000), VerseRepeatAction.keepPlaying);
    expect(gate.onPosition(5000, 5000), VerseRepeatAction.stop);
    // Infinite repeat never stops.
    final inf = VerseRepeatGate(repeat: 0);
    for (var i = 0; i < 5; i++) {
      expect(inf.onPosition(5000, 5000), VerseRepeatAction.seekToStart);
      expect(inf.onPosition(100, 5000), VerseRepeatAction.keepPlaying);
    }
    // Repeat x1 stops at first end.
    expect(
      VerseRepeatGate(repeat: 1).onPosition(5000, 5000),
      VerseRepeatAction.stop,
    );
  });

  test('complete catalogue may shrink cache (takedowns)', () async {
    SharedPreferences.setMockInitialValues({
      'recitations_catalogue_v2': jsonEncode([
        for (var i = 0; i < 5; i++)
          Reciter(
            code: 'cached$i/r1',
            nameAr: 'قارئ $i',
            nameEn: 'C$i',
            surahs: const [1],
            audioBase: 'https://server8.mp3quran.net/afs/',
          ).toJson(),
      ]),
    });
    final dio = Dio()
      ..httpClientAdapter = _Adapter(
        (options) async => _json({
          'data': [
            _entry('a/r1', 'أ'),
            _entry('b/r1', 'ب'),
            _entry('c/r1', 'ج'),
          ],
          'links': <String, dynamic>{},
        }),
      );
    final repo = RecitationsRepository(dio);
    expect((await repo.fetchReciters()).length, 3);
    expect((await repo.cachedReciters()).length, 3);
  });

  test(
    'resolveTrack refuses evil file url; headBytes never calls it',
    () async {
      var evilHits = 0;
      final dio = Dio()
        ..httpClientAdapter = _Adapter((options) async {
          if (options.uri.host == 'evil.example') evilHits++;
          return _json({
            'data': {
              'duration_ms': 1000,
              'files': {
                'original': {
                  'url': 'https://evil.example/001.mp3',
                  'bytes': -5,
                  'sha256': 'not-a-hash',
                },
              },
            },
          });
        });
      final repo = RecitationsRepository(dio);
      final resolved = await repo.resolveTrack(track());
      expect(resolved.url, track().url);
      expect(resolved.bytes, isNull);
      expect(resolved.sha256, isNull);
      expect(await repo.headBytes('https://evil.example/001.mp3'), isNull);
      expect(evilHits, 0);
    },
  );

  test('allowed-host redirect is followed for downloads', () async {
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter((options) async {
          if (options.uri.host == 'server8.mp3quran.net') {
            return ResponseBody.fromBytes(
              const [],
              302,
              headers: {
                'location': ['https://cdn.mp3quran.net/afs/001.mp3'],
              },
            );
          }
          return ResponseBody.fromBytes(
            mp3,
            200,
            headers: {
              Headers.contentLengthHeader: ['${mp3.length}'],
            },
          );
        }),
    );
    final t = track(bytes: mp3.length);
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.downloaded);
  });

  test('416 with stale part restarts from zero instead of looping', () async {
    var calls = 0;
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter((options) async {
          calls++;
          if (options.headers.containsKey('Range')) {
            return ResponseBody.fromString('', 416);
          }
          return ResponseBody.fromBytes(
            mp3,
            200,
            headers: {
              Headers.contentLengthHeader: ['${mp3.length}'],
            },
          );
        }),
    );
    final t = track(); // bytes unknown, part claims 5000 bytes
    final part = File('${tmp.path}/recitations/${t.id}.mp3.part');
    await part.parent.create(recursive: true);
    await part.writeAsBytes(List.filled(5000, 1));
    await dm.download(t);
    expect(calls, 2);
    expect(dm.states[t.id], DownloadState.downloaded);
    expect(await (await dm.fileFor(t)).length(), mp3.length);
  });

  test('truncated body keeps .part for resume, not downloaded', () async {
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter(
          (options) async => ResponseBody.fromBytes(
            mp3.sublist(0, 40),
            200,
            headers: {
              Headers.contentLengthHeader: ['${mp3.length}'],
            },
          ),
        ),
    );
    final t = track();
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.failed);
    expect(await (await dm.fileFor(t)).exists(), isFalse);
    final part = File('${tmp.path}/recitations/${t.id}.mp3.part');
    expect(await part.length(), 40);
    await dm.refresh([t]);
    expect(dm.states[t.id], DownloadState.paused);
  });

  test(
    'delete-my-data shape: new manager deleteAll stops download-all',
    () async {
      Stream<Uint8List> slow() async* {
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          yield Uint8List.fromList(mp3.sublist(i * 5, i * 5 + 5));
        }
      }

      final dm = DownloadManager(
        Dio()
          ..httpClientAdapter = _Adapter(
            (options) async => ResponseBody(
              slow(),
              200,
              headers: {
                Headers.contentLengthHeader: ['${mp3.length}'],
              },
            ),
          ),
      );
      final tracks = [
        for (final s in [1, 2, 3])
          RecitationTrack(
            reciter: defaultReciters.first,
            surah: s,
            url: defaultReciters.first.urlFor(s),
          ),
      ];
      final all = dm.downloadAll(tracks);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(dm.downloadAllRunning, isTrue);
      // Exactly what delete-my-data does: a fresh instance.
      await DownloadManager().deleteAll();
      await all;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(dm.downloadAllRunning, isFalse);
      final dir = Directory('${tmp.path}/recitations');
      final leftovers = await dir.exists()
          ? await dir.list().toList()
          : const <FileSystemEntity>[];
      expect(leftovers, isEmpty, reason: 'no resurrection after wipe');
      for (final t in tracks) {
        expect(dm.states[t.id], DownloadState.notDownloaded);
      }
    },
  );

  group('reader styles / pages (widget)', () {
    final versesBySurah = <int, List<MushafVerse>>{};
    setUpAll(() async {
      await setUpScreenshotHarness();
      for (final surah in [19, 95, 112]) {
        versesBySurah[surah] = await MushafRepository().loadSurah(surah);
      }
    });

    Future<void> pumpReader(
      WidgetTester tester, {
      required String style,
      required int surah,
      Locale locale = const Locale('ar'),
      Size size = const Size(780, 1688),
    }) async {
      SharedPreferences.setMockInitialValues({
        'mushaf_page_style': style,
        'mushaf_page_mode': true,
      });
      await tester.runAsync(() async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final verses = versesBySurah[surah]!;
      await tester.pumpWidget(
        wrapScreenshot(
          MushafReaderScreen(
            // Force fresh State per pump; same-type swap reuses it.
            key: UniqueKey(),
            surah: surah,
            verses: verses,
            initialBookmarks: const [],
          ),
          locale: locale,
        ),
      );
      for (var i = 0; i < 10 && find.byType(PageView).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(PageView), findsOneWidget);
    }

    // Sequential in one testWidgets: EasyLocalization's asset
    // delegate does not reload reliably across testWidgets in
    // this harness (same pattern as the mushaf_phase1 test).
    testWidgets('3 styles 320ar/390en, cream A-/A+, p604 juz, s95', (
      tester,
    ) async {
      for (final style in ['appTheme', 'blackGold', 'cream']) {
        await pumpReader(
          tester,
          style: style,
          surah: 19,
          size: const Size(640, 1422),
        );
        await pumpReader(
          tester,
          style: style,
          surah: 19,
          locale: const Locale('en'),
        );
      }
      await pumpReader(tester, style: 'cream', surah: 112);
      expect(find.byIcon(Icons.text_decrease), findsOneWidget);
      expect(find.byIcon(Icons.text_increase), findsOneWidget);
      expect(find.textContaining('٦١'), findsNothing);
      // Locale may still be en from the previous pump in-sequence.
      expect(
        find.textContaining('الجزء ٣٠').evaluate().isNotEmpty ||
            find.textContaining('Juz 30').evaluate().isNotEmpty,
        isTrue,
      );
      await pumpReader(tester, style: 'blackGold', surah: 95);
      final texts = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((w) => w.text.toPlainText())
          .join('\n');
      const bismillah = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';
      // Page 597 holds At-Tin + Al-Alaq: one header each, and
      // At-Tin's shadda form must not also appear in verse 1.
      expect(bismillah.allMatches(texts).length, 2);
      expect(texts.contains('بِّسْمِ'), isFalse);
    });
  });
}
