import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/adhan_sound_settings.dart';
import 'package:mosques_app/core/services/data_epoch.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/features/more/views/licenses_screen.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

/// Slice A regressions (2027-01-02): visible licenses
/// attributions, delete-resurrection epoch guards, download-all
/// resolve verification, early cancel token + receive timeout,
/// iOS preview duration/name.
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

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

final _mp3 = [0x49, 0x44, 0x33, ...List.filled(200, 7)];

RecitationTrack _track(String code, int surah) => RecitationTrack(
  reciter: Reciter(
    code: code,
    nameAr: 'قارئ',
    nameEn: 'Reciter',
    surahs: const [1, 2, 3],
    audioBase: 'https://server8.mp3quran.net/afs/',
  ),
  surah: surah,
  url: 'https://server8.mp3quran.net/afs/00$surah.mp3',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(setUpScreenshotHarness);
  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('slice_a');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tmp.path,
        );
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() async => tmp.delete(recursive: true));

  test('iOS preview dismisses after 29s trim, name is human', () {
    final makkah = adhanSoundById('adhan_makkah')!;
    expect(
      NotificationService.previewDismissAfter(makkah, isIOS: true),
      const Duration(seconds: 31),
    );
    expect(
      NotificationService.previewDismissAfter(makkah, isIOS: false),
      Duration(seconds: makkah.durationSeconds + 2),
    );
    final call = adhanSoundById('fajr_call')!;
    expect(
      NotificationService.previewDismissAfter(call, isIOS: true),
      const Duration(seconds: 5),
    );
    expect(NotificationService.previewDisplayName(makkah), 'Makkah adhan');
    expect(
      NotificationService.previewDisplayName(makkah, arabic: true),
      'أذان مكة',
    );
    expect(NotificationService.previewDisplayName(call), 'Fajr call');
  });

  test('licenses attributions exist for adhan/MP3Quran/Amiri', () {
    expect(kAdhanVoices.length, 11);
    for (final v in kAdhanVoices) {
      expect(v.attribution, contains('Wikimedia Commons'), reason: v.id);
    }
    expect(kMp3QuranAttribution, contains('mp3quran.net/eng/privacy'));
    expect(kAmiriQuranAttribution, contains('SIL Open Font License'));
    expect(kAmiriQuranAttribution, contains('Amiri Quran Project'));
  });

  testWidgets('licenses screen visibly shows the three attributions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(const LicensesScreen(), locale: const Locale('en')),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    for (final title in [
      'Adhan recordings',
      'Recitations (MP3Quran)',
      'Amiri Quran font',
    ]) {
      await tester.scrollUntilVisible(find.text(title), 300);
      await tester.pump();
      expect(find.text(title), findsOneWidget, reason: title);
    }
    await tester.scrollUntilVisible(find.textContaining('Seyfula Islam'), -300);
    expect(find.textContaining('Seyfula Islam'), findsWidgets);
  });

  test('catalogue fetch landing after delete does not write cache', () async {
    final dio = Dio()
      ..httpClientAdapter = _Adapter((options) async {
        // Delete-my-data lands mid-fetch.
        DataEpoch.bump();
        return _json({
          'data': [
            {
              'code': 'x/r1',
              'reciter': {'name': 'X'},
              'riwayahs': [
                {'name': 'Hafs'},
              ],
              'style': 'murattal',
              'coverage': {
                'surahs': [1],
              },
              'audio': {
                'base': 'https://server8.mp3quran.net/afs/',
                'files': {'original': '{surah:03d}.mp3'},
              },
            },
          ],
          'links': <String, dynamic>{},
        });
      });
    final repo = RecitationsRepository(dio);
    final reciters = await repo.fetchReciters();
    expect(reciters.length, 1); // data usable, write gated
    expect(await repo.cachedReciters(), isEmpty);
  });

  test('ayah timings landing after delete do not write cache', () async {
    final dio = Dio()
      ..httpClientAdapter = _Adapter((options) async {
        DataEpoch.bump();
        return _json({
          'data': {
            'ayahs': [
              [1, 0, 1000],
              [2, 1000, 2000],
            ],
          },
        });
      });
    final repo = RecitationsRepository(dio);
    final timings = await repo.ayahTimings(defaultReciters.first, 1);
    expect(timings.length, 2);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().where((k) => k.startsWith('ayah_timings_')),
      isEmpty,
    );
  });

  test('download finalize after delete does not resurrect file', () async {
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter((options) async {
          DataEpoch.bump(); // delete lands mid-download
          return ResponseBody.fromBytes(
            _mp3,
            200,
            headers: {
              Headers.contentLengthHeader: ['${_mp3.length}'],
            },
          );
        }),
    );
    final t = _track('epoch/r1', 1);
    await dm.download(t);
    expect(dm.states[t.id], isNot(DownloadState.downloaded));
    expect(await (await dm.fileFor(t)).exists(), isFalse);
  });

  test(
    'pause immediately after download() still cancels (early token)',
    () async {
      var requests = 0;
      final dm = DownloadManager(
        Dio()
          ..httpClientAdapter = _Adapter((options) async {
            requests++;
            return ResponseBody.fromBytes(
              _mp3,
              200,
              headers: {
                Headers.contentLengthHeader: ['${_mp3.length}'],
              },
            );
          }),
      );
      final t = _track('early/r1', 2);
      final future = dm.download(t);
      dm.pause(t); // same synchronous turn: token must already exist
      await future;
      expect(dm.states[t.id], DownloadState.paused);
      expect(await (await dm.fileFor(t)).exists(), isFalse);
      expect(requests, 0);
    },
  );

  test('download request carries a receive timeout', () async {
    RequestOptions? seen;
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter((options) async {
          seen = options;
          return ResponseBody.fromBytes(
            _mp3,
            200,
            headers: {
              Headers.contentLengthHeader: ['${_mp3.length}'],
            },
          );
        }),
    );
    final t = _track('timeout/r1', 3);
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.downloaded);
    expect(seen?.receiveTimeout, const Duration(seconds: 30));
  });

  test('downloadAll resolves each track so SHA verification runs', () async {
    var resolved = 0;
    final dm = DownloadManager(
      Dio()
        ..httpClientAdapter = _Adapter(
          (options) async => ResponseBody.fromBytes(
            _mp3,
            200,
            headers: {
              Headers.contentLengthHeader: ['${_mp3.length}'],
            },
          ),
        ),
    );
    final t = _track('resolve/r1', 1);
    await dm.downloadAll(
      [t],
      resolve: (track) async {
        resolved++;
        return RecitationTrack(
          reciter: track.reciter,
          surah: track.surah,
          url: track.url,
          bytes: _mp3.length,
          // Wrong hash: verification must reject the file.
          sha256: '0' * 64,
        );
      },
    );
    expect(resolved, 1);
    expect(dm.states[t.id], DownloadState.failed);
    expect(dm.downloadAllFailed, 1);
    expect(await (await dm.fileFor(t)).exists(), isFalse);
  });
}
