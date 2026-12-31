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

import '../mushaf/mushaf_repository.dart';

/// Full MP3Quran recitations (Ahmed-approved): every reciter/
/// recitation in the MP3Quran API v4 catalogue, all 114 surahs,
/// streaming + per-surah download to app-private storage +
/// offline playback. Rights basis: MP3Quran's published statement
/// that rights are available to everyone and any visitor/developer
/// may copy material or use any link
/// (https://www.mp3quran.net/eng/privacy). No written per-recording
/// confirmation; attribution is shown in-app and any recording can
/// be removed on a rights-holder request. No backend, no API
/// key/secret, no MP3 bundled in the app, no re-hosting: streams
/// and downloads come straight from MP3Quran's servers.
class Reciter {
  const Reciter({
    required this.code,
    required this.nameAr,
    required this.nameEn,
    this.riwayahAr = 'حَفْص عَن عَاصِم',
    this.riwayahEn = 'Hafs an Asim',
    this.style = 'murattal',
    this.surahs = const [],
    this.audioBase = '',
    this.filePattern = '{surah:03d}.mp3',
  });

  /// MP3Quran v4 recitation code, e.g. `mishary-alafasy/r1`.
  final String code;
  final String nameAr;
  final String nameEn;
  final String riwayahAr;
  final String riwayahEn;

  /// murattal / mujawwad / ...
  final String style;

  /// Surahs this recitation actually covers (may be < 114).
  final List<int> surahs;
  final String audioBase;
  final String filePattern;

  bool get isComplete => surahs.length >= 114;
  String name(bool ar) => ar ? nameAr : nameEn;
  String riwayah(bool ar) => ar ? riwayahAr : riwayahEn;
  String styleLabel(bool ar) => switch (style) {
    'mujawwad' => ar ? 'مجود' : 'Mujawwad',
    'murattal' => ar ? 'مرتل' : 'Murattal',
    _ => style,
  };

  /// Direct MP3Quran URL from the API-provided base + template.
  String urlFor(int surah) =>
      '$audioBase${filePattern.replaceAll('{surah:03d}', surah.toString().padLeft(3, '0')).replaceAll('{surah}', '$surah')}';

  Map<String, dynamic> toJson() => {
    'code': code,
    'nameAr': nameAr,
    'nameEn': nameEn,
    'riwayahAr': riwayahAr,
    'riwayahEn': riwayahEn,
    'style': style,
    'surahs': surahs,
    'audioBase': audioBase,
    'filePattern': filePattern,
  };

  static Reciter fromJson(Map<String, dynamic> j) => Reciter(
    code: j['code'] as String,
    nameAr: j['nameAr'] as String? ?? '',
    nameEn: j['nameEn'] as String? ?? '',
    riwayahAr: j['riwayahAr'] as String? ?? '',
    riwayahEn: j['riwayahEn'] as String? ?? '',
    style: j['style'] as String? ?? 'murattal',
    surahs: [for (final s in (j['surahs'] as List? ?? [])) s as int],
    audioBase: j['audioBase'] as String? ?? '',
    filePattern: j['filePattern'] as String? ?? '{surah:03d}.mp3',
  );

  /// One catalogue entry from `GET /v4/recitations` (locale-specific
  /// names; merged across locales by [RecitationsRepository]).
  static Reciter fromApi(Map<String, dynamic> j, {required bool ar}) {
    final reciter = (j['reciter'] as Map?)?.cast<String, dynamic>() ?? {};
    final riwayahs = (j['riwayahs'] as List?) ?? const [];
    final riwayah = riwayahs.isEmpty
        ? ''
        : ((riwayahs.first as Map)['name'] as String? ?? '');
    final coverage = (j['coverage'] as Map?)?.cast<String, dynamic>() ?? {};
    final audio = (j['audio'] as Map?)?.cast<String, dynamic>() ?? {};
    final files = (audio['files'] as Map?)?.cast<String, dynamic>() ?? {};
    final name = reciter['name'] as String? ?? '';
    return Reciter(
      code: j['code'] as String,
      nameAr: ar ? name : '',
      nameEn: ar ? '' : name,
      riwayahAr: ar ? riwayah : '',
      riwayahEn: ar ? '' : riwayah,
      style: j['style'] as String? ?? 'murattal',
      surahs: [for (final s in (coverage['surahs'] as List? ?? [])) s as int],
      audioBase: audio['base'] as String? ?? '',
      filePattern: files['original'] as String? ?? '{surah:03d}.mp3',
    );
  }

  Reciter mergedWith(Reciter other) => Reciter(
    code: code,
    nameAr: nameAr.isNotEmpty ? nameAr : other.nameAr,
    nameEn: nameEn.isNotEmpty ? nameEn : other.nameEn,
    riwayahAr: riwayahAr.isNotEmpty ? riwayahAr : other.riwayahAr,
    riwayahEn: riwayahEn.isNotEmpty ? riwayahEn : other.riwayahEn,
    style: style,
    surahs: surahs.isNotEmpty ? surahs : other.surahs,
    audioBase: audioBase.isNotEmpty ? audioBase : other.audioBase,
    filePattern: filePattern,
  );

  @override
  bool operator ==(Object other) => other is Reciter && other.code == code;
  @override
  int get hashCode => code.hashCode;
}

/// Backwards-compatible alias from the PoC.
typedef PocReciter = Reciter;

/// Shown instantly / offline before the catalogue loads.
const defaultReciters = [
  Reciter(
    code: 'mishary-alafasy/r1',
    nameAr: 'مشاري العفاسي',
    nameEn: 'Mishary Alafasi',
    surahs: _allSurahs,
    audioBase: 'https://server8.mp3quran.net/afs/',
  ),
  Reciter(
    code: 'mahmoud-husary/r1',
    nameAr: 'محمود خليل الحصري',
    nameEn: 'Mahmoud Khalil Al-Husary',
    surahs: _allSurahs,
    audioBase: 'https://server13.mp3quran.net/husr/',
  ),
];
const _allSurahs = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, //
  21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38,
  39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56,
  57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74,
  75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92,
  93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108,
  109, 110, 111, 112, 113, 114,
];
const pocReciters = defaultReciters;

class RecitationTrack {
  RecitationTrack({
    required this.reciter,
    required this.surah,
    required this.url,
    this.durationMs = 0,
    this.bytes,
    this.sha256,
  });
  final Reciter reciter;
  final int surah;
  final String url;
  final int durationMs;
  final int? bytes;
  final String? sha256;
  String get id => '${reciter.code.replaceAll('/', '_')}_$surah';
  String get surahNameAr => kSurahs[surah - 1].nameAr;
  String get surahNameEn => kSurahs[surah - 1].nameEn;
  String title(bool ar) =>
      '${ar ? surahNameAr : surahNameEn} — ${reciter.name(ar)}';
  Map<String, dynamic> toJson() => {
    'reciter': reciter.toJson(),
    'surah': surah,
    'url': url,
    'durationMs': durationMs,
    'bytes': bytes,
    'sha256': sha256,
  };
  static RecitationTrack? fromJson(Map<String, dynamic> j) {
    // PoC cache shape had only the reciter code.
    final reciter = j['reciter'] is Map
        ? Reciter.fromJson((j['reciter'] as Map).cast<String, dynamic>())
        : defaultReciters.where((e) => e.code == j['code']).firstOrNull;
    if (reciter == null) return null;
    return RecitationTrack(
      reciter: reciter,
      surah: j['surah'] as int,
      url: j['url'] as String,
      durationMs: j['durationMs'] as int? ?? 0,
      bytes: j['bytes'] as int?,
      sha256: j['sha256'] as String?,
    );
  }
}

/// MP3Quran API v4 (no key, no backend). The full catalogue is
/// fetched with cursor pagination in Arabic + English and cached,
/// so the reciter list and downloaded surahs keep working offline
/// after the first load. The list refreshes from the API on every
/// open — new reciters appear without an app update.
class RecitationsRepository {
  RecitationsRepository([Dio? dio]) : _dio = dio ?? Dio();
  final Dio _dio;
  static const _base = 'https://api.mp3quran.net';
  static const _catalogueKey = 'recitations_catalogue_v2';
  static const _selectedKey = 'recitations_selected_reciter';

  Future<List<Reciter>> fetchReciters() async {
    try {
      final byCode = <String, Reciter>{};
      for (final ar in [true, false]) {
        String? next = '/v4/recitations';
        var guard = 0;
        while (next != null && guard++ < 30) {
          final resp = await _dio.get<dynamic>(
            '$_base$next',
            options: Options(headers: {'Accept-Language': ar ? 'ar' : 'en'}),
          );
          final body = (resp.data as Map).cast<String, dynamic>();
          for (final e in (body['data'] as List? ?? [])) {
            final r = Reciter.fromApi(
              (e as Map).cast<String, dynamic>(),
              ar: ar,
            );
            byCode[r.code] = byCode[r.code]?.mergedWith(r) ?? r;
          }
          next = ((body['links'] as Map?)?['next']) as String?;
        }
      }
      final reciters =
          byCode.values
              .where((r) => r.surahs.isNotEmpty && r.audioBase.isNotEmpty)
              .toList()
            ..sort((a, b) {
              // Complete recitations first, then Arabic name.
              if (a.isComplete != b.isComplete) return a.isComplete ? -1 : 1;
              return a.nameAr.compareTo(b.nameAr);
            });
      if (reciters.isEmpty) throw StateError('empty catalogue');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _catalogueKey,
        jsonEncode(reciters.map((r) => r.toJson()).toList()),
      );
      return reciters;
    } catch (_) {
      final cached = await cachedReciters();
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<List<Reciter>> cachedReciters() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_catalogueKey);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => Reciter.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String?> selectedCode() async =>
      (await SharedPreferences.getInstance()).getString(_selectedKey);
  Future<void> saveSelectedCode(String code) async =>
      (await SharedPreferences.getInstance()).setString(_selectedKey, code);

  /// All tracks of a recitation, from the API-provided base +
  /// template — no per-surah request needed to list 114 surahs.
  List<RecitationTrack> tracksFor(Reciter reciter) => [
    for (final s in reciter.surahs)
      RecitationTrack(reciter: reciter, surah: s, url: reciter.urlFor(s)),
  ];

  /// Resolves duration/size/hash for one surah from the API;
  /// falls back to the template track offline.
  Future<RecitationTrack> resolveTrack(RecitationTrack t) async {
    try {
      final resp = await _dio.get<dynamic>(
        '$_base/v4/recitations/${t.reciter.code}/surahs/${t.surah}',
      );
      final data = ((resp.data as Map)['data'] as Map).cast<String, dynamic>();
      final file = ((data['files'] as Map)['original'] as Map)
          .cast<String, dynamic>();
      return RecitationTrack(
        reciter: t.reciter,
        surah: t.surah,
        url: file['url'] as String? ?? t.url,
        durationMs: data['duration_ms'] as int? ?? 0,
        bytes: file['bytes'] as int?,
        sha256: file['sha256'] as String?,
      );
    } catch (_) {
      return t;
    }
  }

  /// File size via HEAD (API bytes are usually null), for the
  /// large-download warning. Null when unknown.
  Future<int?> headBytes(String url) async {
    try {
      final resp = await _dio.head<dynamic>(url);
      final len = resp.headers.value('content-length');
      return len == null ? null : int.tryParse(len);
    } catch (_) {
      return null;
    }
  }
}

enum DownloadState { notDownloaded, downloading, paused, downloaded, failed }

/// Per-surah downloads into app-private storage. `.part` file +
/// HTTP Range resume, size/SHA-256 verification when the API
/// provides them, rename only after verification. Duplicate
/// downloads of the same track are refused. A partial file is
/// never playable.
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

  /// Total bytes of every downloaded recitation on the device.
  Future<int> totalDownloadedBytes() async {
    var sum = 0;
    await for (final e in (await _dir()).list()) {
      if (e is File && e.path.endsWith('.mp3')) sum += await e.length();
    }
    return sum;
  }

  Future<int> downloadedCount() async {
    var n = 0;
    await for (final e in (await _dir()).list()) {
      if (e is File && e.path.endsWith('.mp3')) n++;
    }
    return n;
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
        options: Options(
          headers: {if (existing > 0) 'Range': 'bytes=$existing-'},
        ),
        onReceiveProgress: (received, total) {
          final denom = total > 0 ? existing + total : (t.bytes ?? 0);
          if (denom > 0) {
            progress[t.id] = ((existing + received) / denom).clamp(0.0, 1.0);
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
      // Pause/cancel and network failure keep the .part for resume.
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

  Future<void> deleteAll() async {
    for (final token in _tokens.values) {
      token.cancel('delete-all');
    }
    _tokens.clear();
    await for (final e in (await _dir()).list()) {
      if (e is File) await e.delete();
    }
    states.updateAll((_, v) => DownloadState.notDownloaded);
    progress.clear();
    notifyListeners();
  }
}

/// Background playback + notification controls via audio_service.
/// Queue = the selected recitation's surahs; a downloaded file is
/// played from private storage, otherwise streamed from MP3Quran.
/// Sources are not preloaded, so a 114-surah queue stays cheap.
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
      sources.add(
        downloaded
            ? AudioSource.file(local.path)
            : AudioSource.uri(Uri.parse(t.url)),
      );
      items.add(
        MediaItem(
          id: t.id,
          title: t.title(true),
          artist: t.reciter.nameAr,
          album: 'MP3Quran',
          duration: t.durationMs > 0
              ? Duration(milliseconds: t.durationMs)
              : null,
        ),
      );
    }
    queue.add(items);
    await _player.setAudioSources(sources, initialIndex: start, preload: false);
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
    playbackState.add(
      playbackState.value.copyWith(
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
      ),
    );
  }
}

RecitationAudioHandler? _handler;
Future<RecitationAudioHandler> recitationHandler(
  DownloadManager downloads,
) async {
  return _handler ??= await AudioService.init(
    builder: () => RecitationAudioHandler(downloads),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.masjedy.app.recitations',
      androidNotificationChannelName: 'التلاوات',
      androidNotificationOngoing: true,
    ),
  );
}
