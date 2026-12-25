import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// MP3Quran PoC (Ahmed-approved, local only): 2 reciters x
/// Al-Fatihah/Al-Baqarah, streaming + per-surah download to app
/// private storage + offline playback. Rights basis: MP3Quran's
/// published statement that rights are available to everyone and
/// any visitor/developer may copy material or use any link
/// (https://www.mp3quran.net/eng/privacy). No written per-recording
/// confirmation yet; attribution is shown in-app and any recording
/// can be removed on a rights-holder request. No backend, no API
/// key/secret, no MP3 bundled in the app.
class PocReciter {
  const PocReciter(this.code, this.nameAr, this.nameEn);
  final String code; // MP3Quran v4 recitation code, hafs murattal
  final String nameAr;
  final String nameEn;
}

const pocReciters = [
  PocReciter('mishary-alafasy/r1', 'مشاري العفاسي', 'Mishary Alafasy'),
  PocReciter('mahmoud-husary/r1', 'محمود خليل الحصري', 'Mahmoud Khalil Al-Husary'),
];
const pocSurahs = [1, 2];
const pocSurahNamesAr = {1: 'الفاتحة', 2: 'البقرة'};
const pocSurahNamesEn = {1: 'Al-Fatihah', 2: 'Al-Baqarah'};

class RecitationTrack {
  RecitationTrack({
    required this.reciter,
    required this.surah,
    required this.url,
    required this.durationMs,
    this.bytes,
    this.sha256,
  });
  final PocReciter reciter;
  final int surah;
  final String url;
  final int durationMs;
  final int? bytes;
  final String? sha256;
  String get id => '${reciter.code.replaceAll('/', '_')}_$surah';
  String title(bool ar) =>
      '${ar ? pocSurahNamesAr[surah] : pocSurahNamesEn[surah]} — ${ar ? reciter.nameAr : reciter.nameEn}';
  Map<String, dynamic> toJson() => {
        'code': reciter.code,
        'surah': surah,
        'url': url,
        'durationMs': durationMs,
        'bytes': bytes,
        'sha256': sha256,
      };
  static RecitationTrack? fromJson(Map<String, dynamic> j) {
    final r = pocReciters.where((e) => e.code == j['code']).firstOrNull;
    if (r == null) return null;
    return RecitationTrack(
      reciter: r,
      surah: j['surah'] as int,
      url: j['url'] as String,
      durationMs: j['durationMs'] as int? ?? 0,
      bytes: j['bytes'] as int?,
      sha256: j['sha256'] as String?,
    );
  }
}

/// Fetches the 4 PoC tracks from MP3Quran API v4 (no key). Falls
/// back to the last cached catalogue so downloaded tracks stay
/// playable offline after restart.
class RecitationsRepository {
  RecitationsRepository([Dio? dio]) : _dio = dio ?? Dio();
  final Dio _dio;
  static const _cacheKey = 'recitations_poc_catalogue_v1';

  Future<List<RecitationTrack>> fetch() async {
    try {
      final tracks = <RecitationTrack>[];
      for (final r in pocReciters) {
        for (final s in pocSurahs) {
          final resp = await _dio.get<dynamic>(
            'https://api.mp3quran.net/v4/recitations/${r.code}/surahs/$s',
          );
          final data = (resp.data as Map)['data'] as Map;
          final file = (data['files'] as Map)['original'] as Map;
          tracks.add(RecitationTrack(
            reciter: r,
            surah: s,
            url: file['url'] as String,
            durationMs: data['duration_ms'] as int? ?? 0,
            bytes: file['bytes'] as int?,
            sha256: file['sha256'] as String?,
          ));
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _cacheKey, jsonEncode(tracks.map((t) => t.toJson()).toList()));
      return tracks;
    } catch (_) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null) rethrow;
      return (jsonDecode(raw) as List)
          .map((e) => RecitationTrack.fromJson(e as Map<String, dynamic>))
          .whereType<RecitationTrack>()
          .toList();
    }
  }
}

enum DownloadState { notDownloaded, downloading, paused, downloaded, failed }

/// Per-surah downloads into app-private storage. `.part` file +
/// HTTP Range resume, size/SHA-256 verification when the API
/// provides them, rename only after verification. Duplicate
/// downloads of the same track are refused.
class DownloadManager extends ChangeNotifier {
  DownloadManager([Dio? dio]) : _dio = dio ?? Dio();
  final Dio _dio;
  final states = <String, DownloadState>{};
  final progress = <String, double>{};
  final _tokens = <String, CancelToken>{};

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/recitations');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> fileFor(RecitationTrack t) async =>
      File('${(await _dir()).path}/${t.id}.mp3');
  Future<File> _partFor(RecitationTrack t) async =>
      File('${(await _dir()).path}/${t.id}.mp3.part');

  Future<void> refresh(List<RecitationTrack> tracks) async {
    for (final t in tracks) {
      if (states[t.id] == DownloadState.downloading) continue;
      final f = await fileFor(t);
      states[t.id] = await f.exists() && await f.length() > 0
          ? DownloadState.downloaded
          : DownloadState.notDownloaded;
    }
    notifyListeners();
  }

  Future<int> totalBytes(List<RecitationTrack> tracks) async {
    var sum = 0;
    for (final t in tracks) {
      final f = await fileFor(t);
      if (await f.exists()) sum += await f.length();
    }
    return sum;
  }

  Future<void> download(RecitationTrack t) async {
    if (states[t.id] == DownloadState.downloading ||
        states[t.id] == DownloadState.downloaded) {
      return; // no duplicates
    }
    states[t.id] = DownloadState.downloading;
    notifyListeners();
    final part = await _partFor(t);
    final existing = await part.exists() ? await part.length() : 0;
    final token = CancelToken();
    _tokens[t.id] = token;
    try {
      await _dio.download(
        t.url,
        part.path,
        cancelToken: token,
        deleteOnError: false,
        options: Options(headers: {
          if (existing > 0) 'Range': 'bytes=$existing-',
        }),
        onReceiveProgress: (received, total) {
          final denom = total > 0 ? existing + total : (t.bytes ?? 0);
          if (denom > 0) {
            progress[t.id] = (existing + received) / denom;
            notifyListeners();
          }
        },
      );
      // Verify before it counts as downloaded.
      final len = await part.length();
      if (len == 0 || (t.bytes != null && len != t.bytes)) {
        throw StateError('size mismatch');
      }
      if (t.sha256 != null) {
        final digest = await sha256.bind(part.openRead()).first;
        if (digest.toString() != t.sha256!.toLowerCase()) {
          throw StateError('sha256 mismatch');
        }
      }
      await part.rename((await fileFor(t)).path);
      states[t.id] = DownloadState.downloaded;
      progress[t.id] = 1;
    } on DioException catch (e) {
      // Pause/cancel and network failure keep the .part for resume;
      // a partial file is never playable.
      states[t.id] = CancelToken.isCancel(e)
          ? DownloadState.paused
          : DownloadState.failed;
    } catch (_) {
      states[t.id] = DownloadState.failed;
    } finally {
      _tokens.remove(t.id);
      notifyListeners();
    }
  }

  void pause(RecitationTrack t) => _tokens[t.id]?.cancel('paused');

  Future<void> delete(RecitationTrack t) async {
    pause(t);
    for (final f in [await fileFor(t), await _partFor(t)]) {
      if (await f.exists()) await f.delete();
    }
    states[t.id] = DownloadState.notDownloaded;
    progress.remove(t.id);
    notifyListeners();
  }
}

/// Background playback + notification controls via audio_service.
/// Queue = the selected reciter's PoC surahs; a downloaded file is
/// played from private storage, otherwise streamed from MP3Quran.
class RecitationAudioHandler extends BaseAudioHandler with SeekHandler {
  RecitationAudioHandler(this._downloads) {
    _player.playbackEventStream.listen(_broadcast);
    _player.currentIndexStream.listen((i) {
      if (i != null && i < queue.value.length) {
        mediaItem.add(queue.value[i]);
      }
    });
  }
  final DownloadManager _downloads;
  final _player = AudioPlayer();
  List<RecitationTrack> _tracks = [];

  Future<void> loadQueue(List<RecitationTrack> tracks, int start) async {
    _tracks = tracks;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    final sources = <AudioSource>[];
    final items = <MediaItem>[];
    for (final t in tracks) {
      final local = await _downloads.fileFor(t);
      final downloaded = await local.exists() && await local.length() > 0;
      sources.add(downloaded
          ? AudioSource.file(local.path)
          : AudioSource.uri(Uri.parse(t.url)));
      items.add(MediaItem(
        id: t.id,
        title: t.title(true),
        artist: t.reciter.nameAr,
        album: 'MP3Quran',
        duration: Duration(milliseconds: t.durationMs),
      ));
    }
    queue.add(items);
    await _player.setAudioSources(sources, initialIndex: start);
    mediaItem.add(items[start]);
  }

  String? get currentTrackId =>
      _tracks.isEmpty ? null : _tracks[_player.currentIndex ?? 0].id;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  bool get playing => _player.playing;

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> skipToNext() => _player.seekToNext();
  @override
  Future<void> skipToPrevious() => _player.seekToPrevious();
  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);
  Future<void> setRepeat(bool on) =>
      _player.setLoopMode(on ? LoopMode.one : LoopMode.off);
  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  void _broadcast(PlaybackEvent event) {
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (_player.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {MediaAction.seek},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: _player.playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: event.currentIndex,
    ));
  }
}

RecitationAudioHandler? _handler;
Future<RecitationAudioHandler> recitationHandler(
    DownloadManager downloads) async {
  return _handler ??= await AudioService.init(
    builder: () => RecitationAudioHandler(downloads),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'app.masjidy.recitations',
      androidNotificationChannelName: 'التلاوات',
      androidNotificationOngoing: true,
    ),
  );
}
