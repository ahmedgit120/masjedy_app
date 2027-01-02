import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/recitations/recitations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _apiEntry(String code, String name, {bool ar = true}) => {
  'code': code,
  'reciter': {'name': name, 'code': code.split('/').first},
  'riwayahs': [
    {'code': 'hafs_an_asim', 'name': ar ? 'حَفْص عَن عَاصِم' : 'Hafs an Asim'},
  ],
  'style': 'murattal',
  'coverage': {
    'complete': true,
    'surahs': [for (var i = 1; i <= 114; i++) i],
  },
  'audio': {
    'base': 'https://server8.mp3quran.net/afs/',
    'files': {'original': '{surah:03d}.mp3'},
  },
};

class _FakeAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final ar = options.headers['Accept-Language'] == 'ar';
    final cursor = options.uri.queryParameters['cursor'];
    final body = cursor == null
        ? {
            'data': [
              _apiEntry(
                'mishary-alafasy/r1',
                ar ? 'مشاري العفاسي' : 'Mishary Alafasi',
                ar: ar,
              ),
            ],
            'links': {'next': '/v4/recitations?cursor=abc'},
          }
        : {
            'data': [
              _apiEntry(
                'mahmoud-husary/r1',
                ar ? 'محمود خليل الحصري' : 'Mahmoud Khalil Al-Husary',
                ar: ar,
              ),
            ],
            'links': <String, dynamic>{},
          };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('recitations_full');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tmp.path,
        );
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() async => tmp.delete(recursive: true));

  RecitationTrack track() => RecitationTrack(
    reciter: defaultReciters.first,
    surah: 1,
    url: 'https://server8.mp3quran.net/afs/001.mp3',
    durationMs: 52000,
  );

  test('default reciters are complete 114-surah hafs recitations', () {
    expect(defaultReciters.map((r) => r.code), [
      'mishary-alafasy/r1',
      'mahmoud-husary/r1',
    ]);
    for (final r in defaultReciters) {
      expect(r.isComplete, isTrue);
      expect(r.surahs.length, 114);
    }
    expect(
      defaultReciters.first.urlFor(2),
      'https://server8.mp3quran.net/afs/002.mp3',
    );
    expect(
      defaultReciters.first.urlFor(114),
      'https://server8.mp3quran.net/afs/114.mp3',
    );
  });

  test('catalogue paginates, merges ar/en names, caches for offline', () async {
    final dio = Dio()..httpClientAdapter = _FakeAdapter();
    final repo = RecitationsRepository(dio);
    final reciters = await repo.fetchReciters();
    expect(reciters.length, 2);
    final afasy = reciters.firstWhere((r) => r.code == 'mishary-alafasy/r1');
    expect(afasy.nameAr, 'مشاري العفاسي');
    expect(afasy.nameEn, 'Mishary Alafasi');
    expect(afasy.riwayahEn, 'Hafs an Asim');
    expect(afasy.isComplete, isTrue);
    final cached = await repo.cachedReciters();
    expect(cached.length, 2);
    expect(cached.first.nameAr, isNotEmpty);
  });

  test('tracksFor builds all 114 surahs with names and urls', () {
    final tracks = RecitationsRepository().tracksFor(defaultReciters.first);
    expect(tracks.length, 114);
    expect(tracks.first.surahNameAr, 'الفاتحة');
    expect(tracks.last.surah, 114);
    expect(tracks.last.surahNameAr, 'الناس');
    expect(tracks.last.url, endsWith('/114.mp3'));
  });

  test('track json round-trips for offline catalogue cache', () {
    final t = RecitationTrack.fromJson(track().toJson())!;
    expect(t.id, track().id);
    expect(t.url, track().url);
    expect(t.reciter.nameAr, 'مشاري العفاسي');
  });

  test(
    'downloaded file is detected, delete removes it (offline state)',
    () async {
      final dm = DownloadManager();
      final t = track();
      await dm.refresh([t]);
      expect(dm.states[t.id], DownloadState.notDownloaded);
      final f = await dm.fileFor(t);
      await f.parent.create(recursive: true);
      await f.writeAsBytes([1, 2, 3]);
      await dm.refresh([t]);
      expect(dm.states[t.id], DownloadState.downloaded);
      expect(await dm.totalDownloadedBytes(), 3);
      expect(await dm.downloadedCount(), 1);
      // Duplicate download refused while downloaded.
      await dm.download(t);
      expect(dm.states[t.id], DownloadState.downloaded);
      await dm.delete(t);
      expect(await f.exists(), isFalse);
      expect(dm.states[t.id], DownloadState.notDownloaded);
    },
  );

  test('deleteAll clears every downloaded recitation', () async {
    final dm = DownloadManager();
    final t = track();
    final f = await dm.fileFor(t);
    await f.parent.create(recursive: true);
    await f.writeAsBytes([1, 2, 3, 4]);
    await dm.refresh([t]);
    await dm.deleteAll();
    expect(await f.exists(), isFalse);
    expect(await dm.totalDownloadedBytes(), 0);
    expect(dm.states[t.id], DownloadState.notDownloaded);
  });
}
