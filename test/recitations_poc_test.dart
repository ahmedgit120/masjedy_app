import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/recitations/recitations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('recitations_poc');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
  });
  tearDown(() async => tmp.delete(recursive: true));

  RecitationTrack track() => RecitationTrack(
        reciter: pocReciters.first,
        surah: 1,
        url: 'https://example.invalid/001.mp3',
        durationMs: 52000,
      );

  test('PoC scope is exactly 2 reciters x Fatihah/Baqarah, hafs codes', () {
    expect(pocReciters.map((r) => r.code),
        ['mishary-alafasy/r1', 'mahmoud-husary/r1']);
    expect(pocSurahs, [1, 2]);
  });

  test('track json round-trips for offline catalogue cache', () {
    final t = RecitationTrack.fromJson(track().toJson())!;
    expect(t.id, track().id);
    expect(t.url, track().url);
  });

  test('downloaded file is detected, delete removes it (offline state)',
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
    expect(await dm.totalBytes([t]), 3);
    // Duplicate download refused while downloaded.
    await dm.download(t);
    expect(dm.states[t.id], DownloadState.downloaded);
    await dm.delete(t);
    expect(await f.exists(), isFalse);
    expect(dm.states[t.id], DownloadState.notDownloaded);
  });
}
