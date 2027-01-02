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

import '../../core/services/data_epoch.dart';
import '../../core/services/home_widget_service.dart';
import '../mushaf/mushaf_repository.dart';

/// True while a pre-delete operation may still write: the data
/// epoch is unchanged AND no delete tombstone is present. The
/// tombstone half covers work that STARTED after the epoch bump
/// (mid-wipe) — its epoch is current, but writing catalogue /
/// timings / downloaded files then would resurrect data the wipe
/// is removing. Prefs failure falls back to the epoch alone.
Future<bool> _mayWriteAfterDelete(int epoch) async {
  if (!DataEpoch.isCurrent(epoch)) return false;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return !DeleteTombstone.isDeletedValue(
      prefs.getString(DeleteTombstone.prefsKey),
    );
  } catch (_) {
    return DataEpoch.isCurrent(epoch);
  }
}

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
  String name(bool ar) => ar
      ? (nameAr.isNotEmpty ? nameAr : nameEn)
      : (nameEn.isNotEmpty ? nameEn : nameAr);
  String riwayah(bool ar) => ar
      ? (riwayahAr.isNotEmpty ? riwayahAr : riwayahEn)
      : (riwayahEn.isNotEmpty ? riwayahEn : riwayahAr);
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
    surahs: sanitizeSurahs(j['surahs']),
    audioBase: j['audioBase'] as String? ?? '',
    filePattern: j['filePattern'] as String? ?? '{surah:03d}.mp3',
  );

  /// API/cache coverage is untrusted: keep only unique 1..114,
  /// sorted. Out-of-range values used to crash surah-name lookup.
  static List<int> sanitizeSurahs(Object? raw) {
    if (raw is! List) return const [];
    final out = <int>{
      for (final e in raw)
        if (e is num && e.toInt() >= 1 && e.toInt() <= 114) e.toInt(),
    }.toList()..sort();
    return out;
  }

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
      surahs: sanitizeSurahs(coverage['surahs']),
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
    final epoch = DataEpoch.current;
    // Root cause of "only 2 reciters with internet" (Poco,
    // 2027-01-01): both locales (~12 cursor pages) were fetched
    // sequentially with no timeout and any single page failure
    // discarded everything, falling back to the 2 defaults.
    // Now: timeouts, one retry per page, partial pages kept,
    // Arabic is authoritative and English is best-effort merge.
    final byCode = <String, Reciter>{};
    Object? firstError;
    var complete = false;
    for (final ar in [true, false]) {
      try {
        final localeComplete = await _fetchLocale(ar, byCode);
        // Arabic is authoritative for completeness; an English-only
        // complete fetch also counts when Arabic failed entirely.
        if (ar || !complete) complete = localeComplete;
      } catch (e) {
        firstError ??= e;
        if (ar && byCode.isEmpty) {
          // Arabic failed entirely; still try English below.
          continue;
        }
        break; // English merge is optional once Arabic landed.
      }
    }
    final reciters =
        byCode.values
            .where(
              (r) => r.surahs.isNotEmpty && isAllowedRecitationUrl(r.audioBase),
            )
            .toList()
          ..sort((a, b) {
            if (a.isComplete != b.isComplete) return a.isComplete ? -1 : 1;
            return a.nameAr.compareTo(b.nameAr);
          });
    // A fresh COMPLETE catalogue replaces cache (takedowns
    // shrink); a partial fetch (a page failed / pagination cut)
    // smaller than the cache must never shrink it.
    final cachedBefore = await cachedReciters();
    if (!complete && cachedBefore.length > reciters.length) {
      return cachedBefore;
    }
    if (reciters.isNotEmpty && await _mayWriteAfterDelete(epoch)) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _catalogueKey,
        jsonEncode(reciters.map((r) => r.toJson()).toList()),
      );
      return reciters;
    }
    if (reciters.isNotEmpty) return reciters; // write gated, data usable
    final cached = await cachedReciters();
    if (cached.length > defaultReciters.length) return cached;
    if (reciters.isNotEmpty) return reciters;
    throw firstError ?? StateError('empty catalogue');
  }

  /// Returns true only when pagination ran to the last page.
  Future<bool> _fetchLocale(bool ar, Map<String, Reciter> byCode) async {
    String? next = '/v4/recitations';
    final seen = <String>{};
    var guard = 0;
    while (next != null && guard++ < 30) {
      if (!seen.add(next)) return false; // cursor loop: partial
      final url = _catalogueUrl(next);
      if (url == null) return false; // unsafe next link: partial
      Map<String, dynamic>? body;
      Object? lastError;
      for (var attempt = 0; attempt < 2 && body == null; attempt++) {
        try {
          final resp = await _dio.get<dynamic>(
            url,
            options: Options(
              headers: {'Accept-Language': ar ? 'ar' : 'en'},
              connectTimeout: const Duration(seconds: 10),
              sendTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
              followRedirects: false,
            ),
          );
          body = (resp.data as Map).cast<String, dynamic>();
        } catch (e) {
          lastError = e;
        }
      }
      if (body == null) {
        // Keep pages already fetched; only a first-page failure
        // with nothing collected is fatal for this locale.
        if (byCode.isEmpty) throw lastError ?? StateError('fetch failed');
        return false;
      }
      for (final e in (body['data'] as List? ?? [])) {
        try {
          final r = Reciter.fromApi((e as Map).cast<String, dynamic>(), ar: ar);
          byCode[r.code] = byCode[r.code]?.mergedWith(r) ?? r;
        } catch (_) {
          // One malformed entry must not kill the catalogue.
        }
      }
      next = ((body['links'] as Map?)?['next']) as String?;
    }
    return next == null;
  }

  /// Pagination links: same-host relative paths or allowlisted
  /// absolute URLs only. Anything else stops pagination instead
  /// of being concatenated onto the API base.
  static String? _catalogueUrl(String next) {
    if (next.startsWith('/')) return '$_base$next';
    if (isAllowedRecitationUrl(next)) return next;
    return null;
  }

  Future<List<Reciter>> cachedReciters() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_catalogueKey);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = <Reciter>[];
      for (final e in decoded) {
        try {
          if (e is! Map) continue;
          final r = Reciter.fromJson(e.cast<String, dynamic>());
          if (r.surahs.isNotEmpty && isAllowedRecitationUrl(r.audioBase)) {
            out.add(r);
          }
        } catch (_) {
          // One malformed cached entry must not kill the cache.
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<String?> selectedCode() async =>
      (await SharedPreferences.getInstance()).getString(_selectedKey);
  Future<void> saveSelectedCode(String code) async {
    final epoch = DataEpoch.current;
    final prefs = await SharedPreferences.getInstance();
    if (!await _mayWriteAfterDelete(epoch)) return;
    await prefs.setString(_selectedKey, code);
  }

  /// All tracks of a recitation, from the API-provided base +
  /// template — no per-surah request needed to list 114 surahs.
  List<RecitationTrack> tracksFor(Reciter reciter) => [
    for (final s in Reciter.sanitizeSurahs(reciter.surahs))
      RecitationTrack(reciter: reciter, surah: s, url: reciter.urlFor(s)),
  ];

  /// Resolves duration/size/hash for one surah from the API;
  /// falls back to the template track offline.
  Future<RecitationTrack> resolveTrack(RecitationTrack t) async {
    try {
      final resp = await _dio.get<dynamic>(
        '$_base/v4/recitations/${t.reciter.code}/surahs/${t.surah}',
        options: Options(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
          followRedirects: false,
        ),
      );
      final data = ((resp.data as Map)['data'] as Map).cast<String, dynamic>();
      final file = ((data['files'] as Map)['original'] as Map)
          .cast<String, dynamic>();
      final url = file['url'] as String?;
      final bytes = (file['bytes'] as num?)?.toInt();
      final duration = (data['duration_ms'] as num?)?.toInt() ?? 0;
      final sha = file['sha256'] as String?;
      return RecitationTrack(
        reciter: t.reciter,
        surah: t.surah,
        // API-provided URL is untrusted until allowlisted.
        url: (url != null && isAllowedRecitationUrl(url)) ? url : t.url,
        durationMs: duration > 0 ? duration : 0,
        bytes: (bytes != null && bytes > 0) ? bytes : null,
        sha256: (sha != null && RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(sha))
            ? sha
            : null,
      );
    } catch (_) {
      return t;
    }
  }

  Future<List<AyahTiming>> ayahTimings(Reciter reciter, int surah) async {
    final epoch = DataEpoch.current;
    final key = 'ayah_timings_${reciter.code.replaceAll('/', '_')}_$surah';
    final prefs = await SharedPreferences.getInstance();
    try {
      final resp = await _dio.get<dynamic>(
        '$_base/v4/recitations/${reciter.code}/surahs/$surah/ayah-timings',
        options: Options(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
          followRedirects: false,
        ),
      );
      final timings = AyahTiming.parse(resp.data);
      if (timings.isNotEmpty && await _mayWriteAfterDelete(epoch)) {
        await prefs.setString(
          key,
          jsonEncode([
            for (final t in timings) [t.ayah, t.startMs, t.endMs],
          ]),
        );
      }
      return timings;
    } catch (_) {
      try {
        final raw = prefs.getString(key);
        if (raw == null) return const [];
        return AyahTiming.parse(jsonDecode(raw));
      } catch (_) {
        return const [];
      }
    }
  }

  /// File size via HEAD (API bytes are usually null), for the
  /// large-download warning. Null when unknown.
  Future<int?> headBytes(String url) async {
    if (!isAllowedRecitationUrl(url)) return null;
    try {
      final resp = await _dio.head<dynamic>(
        url,
        options: Options(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
          followRedirects: false,
        ),
      );
      final len = resp.headers.value('content-length');
      final parsed = len == null ? null : int.tryParse(len);
      return (parsed != null && parsed > 0) ? parsed : null;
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

  /// The one manager UI listens to. Screens/card construct their
  /// own instances in places (and delete-my-data constructs one),
  /// so state/tokens below are shared statics: downloads are a
  /// single device-wide resource. Without sharing, delete-my-data
  /// cancelled nothing and an in-flight download could resurrect
  /// files after the wipe, and two screens could write the same
  /// `.part` file concurrently.
  static final DownloadManager shared = DownloadManager();

  static final _states = <String, DownloadState>{};
  static final _progress = <String, double>{};
  static final _tokens = <String, CancelToken>{};
  static final _inFlight = <String, Future<void>>{};
  static bool _downloadAllCancelled = false;
  static int _downloadAllGeneration = 0;
  static int _downloadAllOwner = 0;
  static bool _downloadAllRunning = false;
  static (int, int) _downloadAllProgress = (0, 0);
  static int _downloadAllFailed = 0;

  Map<String, DownloadState> get states => _states;
  Map<String, double> get progress => _progress;
  bool get downloadAllRunning => _downloadAllRunning;
  (int, int) get downloadAllProgress => _downloadAllProgress;
  int get downloadAllFailed => _downloadAllFailed;

  void _notifyAll() {
    notifyListeners();
    if (!identical(this, shared)) shared.notifyListeners();
  }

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
    final epoch = DataEpoch.current;
    for (final t in tracks) {
      // A refresh started before delete-my-data must not mark
      // wiped files downloaded again after the wipe.
      if (!DataEpoch.isCurrent(epoch)) return;
      if (_states[t.id] == DownloadState.downloading) continue;
      final f = await fileFor(t);
      if (await f.exists() && await f.length() > 0) {
        _states[t.id] = DownloadState.downloaded;
      } else {
        final part = await _partFor(t);
        // A leftover .part is resumable, not "not downloaded".
        _states[t.id] = await part.exists() && await part.length() > 0
            ? DownloadState.paused
            : DownloadState.notDownloaded;
      }
    }
    _notifyAll();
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
      if (e is File && e.path.endsWith('.mp3') && await e.length() > 0) n++;
    }
    return n;
  }

  Future<void> download(RecitationTrack t) {
    final running = _inFlight[t.id];
    if (running != null) return running; // no duplicates, ever
    // Token registered SYNCHRONOUSLY, before any await inside
    // _download: pause/delete/delete-all landing in that window
    // used to find no token and the download ran on past them.
    final token = CancelToken();
    _tokens[t.id] = token;
    final epoch = DataEpoch.current;
    late final Future<void> future;
    future = _download(t, token, epoch).whenComplete(() {
      if (identical(_inFlight[t.id], future)) _inFlight.remove(t.id);
      if (identical(_tokens[t.id], token)) _tokens.remove(t.id);
    });
    _inFlight[t.id] = future;
    return future;
  }

  Future<void> _download(
    RecitationTrack t,
    CancelToken token,
    int epoch,
  ) async {
    if (!isAllowedRecitationUrl(t.url)) {
      _states[t.id] = DownloadState.failed;
      _notifyAll();
      return;
    }
    final existingFile = await fileFor(t);
    if (_states[t.id] == DownloadState.downloaded &&
        await existingFile.exists() &&
        await existingFile.length() > 0) {
      return;
    }
    if (token.isCancelled || !await _mayWriteAfterDelete(epoch)) {
      _states[t.id] = DownloadState.paused;
      _notifyAll();
      return;
    }
    _states[t.id] = DownloadState.downloading;
    _notifyAll();
    final part = await _partFor(t);
    var offset = await part.exists() ? await part.length() : 0;
    if (t.bytes != null && offset > t.bytes!) {
      await part.delete(); // corrupt overshoot can never resume
      offset = 0;
    }
    try {
      // Manual streaming instead of Dio.download: that defaults
      // to FileMode.write, so a Range resume truncated the .part
      // to just the tail (corrupt file, or a size-mismatch loop).
      // Here 206 appends, 200 (Range ignored) rewrites, 416 with
      // a complete .part finalizes, and redirects are followed
      // only to allowlisted hosts.
      for (var attempt = 0; attempt < 2; attempt++) {
        final outcome = await _fetchToPart(t, part, offset, token);
        if (outcome == _FetchOutcome.restartFromZero) {
          if (await part.exists()) await part.delete();
          offset = 0;
          continue;
        }
        break;
      }
      await _verifyAndFinalize(t, part, epoch: epoch, token: token);
      _states[t.id] = DownloadState.downloaded;
      _progress[t.id] = 1;
    } on DioException catch (e) {
      // Pause/cancel and network failure keep the .part for resume.
      _states[t.id] = CancelToken.isCancel(e)
          ? DownloadState.paused
          : DownloadState.failed;
    } catch (_) {
      _states[t.id] = DownloadState.failed;
    } finally {
      _notifyAll();
    }
  }

  Future<_FetchOutcome> _fetchToPart(
    RecitationTrack t,
    File part,
    int offset,
    CancelToken token,
  ) async {
    var url = t.url;
    Response<ResponseBody>? resp;
    for (var hop = 0; hop <= 5; hop++) {
      resp = await _dio.get<ResponseBody>(
        url,
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && (status < 400 || status == 416),
          connectTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 15),
          // Stall guard: without a receive timeout a server that
          // stops sending mid-file hung the download (and the
          // download-all loop) forever.
          receiveTimeout: const Duration(seconds: 30),
          headers: {if (offset > 0) 'Range': 'bytes=$offset-'},
        ),
      );
      final status = resp.statusCode ?? 0;
      if (status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308) {
        final location = resp.headers.value('location');
        if (location == null) throw StateError('redirect without location');
        final target = Uri.parse(url).resolve(location).toString();
        if (!isAllowedRecitationUrl(target)) {
          throw StateError('redirect to non-MP3Quran host refused');
        }
        url = target;
        continue;
      }
      break;
    }
    final response = resp!;
    final status = response.statusCode ?? 0;
    if (status == 416) {
      // Range beyond EOF: complete .part finalizes in verify,
      // anything else restarts clean instead of looping forever.
      return (t.bytes != null && offset == t.bytes)
          ? _FetchOutcome.done
          : _FetchOutcome.restartFromZero;
    }
    if (status != 200 && status != 206) {
      throw StateError('unexpected status $status');
    }
    var append = false;
    int? expectedTotal;
    if (status == 206) {
      final range = response.headers.value('content-range') ?? '';
      final match = RegExp(r'bytes (\d+)-(\d+)/(\d+|\*)').firstMatch(range);
      if (match == null || int.parse(match.group(1)!) != offset) {
        return _FetchOutcome.restartFromZero;
      }
      append = offset > 0;
      expectedTotal = match.group(3) == '*' ? null : int.parse(match.group(3)!);
    } else {
      final len = int.tryParse(
        response.headers.value(Headers.contentLengthHeader) ?? '',
      );
      expectedTotal = (len != null && len > 0) ? len : null;
    }
    final base = append ? offset : 0;
    final denom = expectedTotal ?? t.bytes ?? 0;
    final sink = part.openWrite(
      mode: append ? FileMode.append : FileMode.write,
    );
    var received = 0;
    try {
      await for (final chunk in response.data!.stream) {
        if (token.isCancelled) throw token.cancelError!;
        sink.add(chunk);
        received += chunk.length;
        if (denom > 0) {
          _progress[t.id] = ((base + received) / denom).clamp(0.0, 1.0);
          _notifyAll();
        }
      }
    } finally {
      await sink.close();
    }
    final total = base + received;
    if (expectedTotal != null && total != expectedTotal) {
      // Truncated (keep .part for resume) or overshoot (corrupt).
      if (total > expectedTotal && await part.exists()) {
        await part.delete();
      }
      throw StateError('size mismatch');
    }
    return _FetchOutcome.done;
  }

  Future<void> _verifyAndFinalize(
    RecitationTrack t,
    File part, {
    required int epoch,
    required CancelToken token,
  }) async {
    final len = await part.exists() ? await part.length() : 0;
    if (len == 0 || (t.bytes != null && len != t.bytes)) {
      if (t.bytes != null && len > t.bytes! && await part.exists()) {
        await part.delete();
      }
      throw StateError('size mismatch');
    }
    // An HTML error page with a 200 must never count as audio.
    final head = await part.openRead(0, 3).first;
    final isMp3 =
        head.length >= 3 &&
        ((head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) || // ID3
            (head[0] == 0xFF && (head[1] & 0xE0) == 0xE0)); // frame sync
    if (!isMp3) {
      await part.delete();
      throw StateError('not an MP3');
    }
    if (t.sha256 != null) {
      final digest = await sha256.bind(part.openRead()).first;
      if (digest.toString() != t.sha256!.toLowerCase()) {
        await part.delete();
        throw StateError('sha256 mismatch');
      }
    }
    // Delete landed while fetching/verifying: never rename a
    // fresh file into place after the wipe (resurrection). The
    // .part stays for a later, post-delete resume decision.
    if (token.isCancelled || !await _mayWriteAfterDelete(epoch)) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: t.url),
        reason: 'deleted-or-cancelled-before-finalize',
      );
    }
    await part.rename((await fileFor(t)).path);
  }

  void pause(RecitationTrack t) => _tokens[t.id]?.cancel('paused');

  /// Downloads every surah of a recitation sequentially (skips
  /// already-downloaded), reporting (done, total). Cancel with
  /// [cancelDownloadAll]; partial files stay resumable. Failures
  /// are counted in [downloadAllFailed], not hidden.
  Future<void> downloadAll(
    List<RecitationTrack> tracks, {
    Future<RecitationTrack> Function(RecitationTrack)? resolve,
  }) async {
    if (_downloadAllRunning) return;
    _downloadAllRunning = true;
    _downloadAllCancelled = false;
    _downloadAllFailed = 0;
    final generation = ++_downloadAllGeneration;
    _downloadAllOwner = generation;
    final epoch = DataEpoch.current;
    bool stale() =>
        _downloadAllCancelled ||
        generation != _downloadAllGeneration ||
        !DataEpoch.isCurrent(epoch);
    try {
      await refresh(tracks);
      var done = tracks
          .where((t) => _states[t.id] == DownloadState.downloaded)
          .length;
      _downloadAllProgress = (done, tracks.length);
      _notifyAll();
      for (final t in tracks) {
        if (stale()) break;
        if (_states[t.id] == DownloadState.downloaded) continue;
        // Resolve BEFORE downloading so size/SHA-256 verification
        // actually runs: tracksFor() carries no bytes/sha, so
        // download-all previously verified nothing but the MP3
        // magic bytes. Offline resolve falls back to the template
        // track (magic + content-length checks still apply).
        var track = t;
        if (resolve != null) {
          try {
            track = await resolve(t);
          } catch (_) {
            track = t;
          }
          if (stale()) break;
          // A resolver must never swap in a different track.
          if (track.id != t.id) track = t;
        }
        await download(track);
        if (_states[t.id] == DownloadState.downloaded) {
          done++;
        } else if (!stale()) {
          _downloadAllFailed++;
        }
        _downloadAllProgress = (done, tracks.length);
        _notifyAll();
      }
    } finally {
      // Only the current generation owns the running flag: a
      // delete/cancel followed by a fresh download-all must not
      // have its flag cleared by the old loop unwinding.
      if (generation == _downloadAllOwner) {
        _downloadAllRunning = false;
      }
      _notifyAll();
    }
  }

  void cancelDownloadAll() {
    _downloadAllCancelled = true;
    _downloadAllGeneration++;
    for (final token in _tokens.values) {
      token.cancel('download-all-cancelled');
    }
    _notifyAll();
  }

  Future<void> delete(RecitationTrack t) async {
    // Deleting the playing track stops playback first: deleting
    // the file under the player left audio running from a
    // deleted file with a live player card pointing at nothing.
    if (_handler?.currentTrackId == t.id) {
      await stopRecitationPlayback();
    }
    pause(t);
    // Wait for the writer to actually stop, or it can rename a
    // fresh file into place after the delete (resurrection).
    try {
      await _inFlight[t.id];
    } catch (_) {}
    for (final f in [await fileFor(t), await _partFor(t)]) {
      if (await f.exists()) await f.delete();
    }
    _states[t.id] = DownloadState.notDownloaded;
    _progress.remove(t.id);
    _notifyAll();
  }

  Future<void> deleteAll() async {
    // Stop playback (any track) and download-all, or audio keeps
    // playing from deleted files / the loop re-downloads the
    // remaining surahs right after the wipe.
    await stopRecitationPlayback();
    _downloadAllCancelled = true;
    _downloadAllGeneration++;
    _downloadAllRunning = false;
    for (final token in _tokens.values) {
      token.cancel('delete-all');
    }
    try {
      await Future.wait(_inFlight.values.toList());
    } catch (_) {}
    await for (final e in (await _dir()).list()) {
      if (e is File) await e.delete();
    }
    _states.updateAll((_, v) => DownloadState.notDownloaded);
    _progress.clear();
    _downloadAllProgress = (0, 0);
    _downloadAllFailed = 0;
    _notifyAll();
  }
}

enum _FetchOutcome { done, restartFromZero }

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

  bool _repeat = false;
  int _loadGeneration = 0;
  bool get repeat => _repeat;
  bool get hasQueue => _tracks.isNotEmpty;
  double get speed => _player.speed;

  /// Returns false when a newer load/stop superseded this one
  /// while it awaited file checks — the caller must not play.
  Future<bool> loadQueue(List<RecitationTrack> tracks, int start) async {
    if (tracks.isEmpty || start < 0 || start >= tracks.length) {
      throw StateError('invalid queue start');
    }
    final generation = ++_loadGeneration;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    final sources = <AudioSource>[];
    final items = <MediaItem>[];
    for (final t in tracks) {
      final local = await _downloads.fileFor(t);
      final downloaded = await local.exists() && await local.length() > 0;
      if (!downloaded && !isAllowedRecitationUrl(t.url)) {
        // Streaming is allowlisted too, not just downloads: a
        // poisoned catalogue/cache URL must never be played.
        throw StateError('non-MP3Quran audio URL refused');
      }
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
          album: 'Masjedy',
          duration: t.durationMs > 0
              ? Duration(milliseconds: t.durationMs)
              : null,
        ),
      );
    }
    if (generation != _loadGeneration) return false;
    _tracks = tracks;
    queue.add(items);
    await _player.setAudioSources(sources, initialIndex: start, preload: false);
    if (generation != _loadGeneration) return false;
    mediaItem.add(items[start]);
    return true;
  }

  String? get currentTrackId {
    final i = _player.currentIndex ?? 0;
    return (i < 0 || i >= _tracks.length) ? null : _tracks[i].id;
  }

  RecitationTrack? get currentTrack {
    final i = _player.currentIndex ?? 0;
    return (i < 0 || i >= _tracks.length) ? null : _tracks[i];
  }

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<ProcessingState> get processingStateStream =>
      _player.processingStateStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  bool get playing => _player.playing;

  // After stop() the queue is cleared; just_audio would happily
  // resume the stopped source, so transport calls are no-ops
  // until a fresh loadQueue.
  @override
  Future<void> play() => _tracks.isEmpty ? Future.value() : _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) =>
      _tracks.isEmpty ? Future.value() : _player.seek(position);
  @override
  Future<void> skipToNext() =>
      _tracks.isEmpty ? Future.value() : _player.seekToNext();
  @override
  Future<void> skipToPrevious() =>
      _tracks.isEmpty ? Future.value() : _player.seekToPrevious();
  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);
  Future<void> setRepeat(bool on) {
    _repeat = on;
    return _player.setLoopMode(on ? LoopMode.one : LoopMode.off);
  }

  @override
  Future<void> stop() async {
    // Clear the player, not just pause it: queue, current track
    // and media item must go, or reopening Recitations/Mushaf
    // showed a live player card for audio that was stopped and
    // play() resumed the old source. Bumping the load generation
    // also kills any loadQueue still in flight.
    _loadGeneration++;
    _tracks = [];
    queue.add(const []);
    mediaItem.add(null);
    _repeat = false;
    playbackState.add(
      playbackState.value.copyWith(
        controls: const [],
        processingState: AudioProcessingState.idle,
        playing: false,
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
        queueIndex: null,
      ),
    );
    await _player.setLoopMode(LoopMode.off);
    await _player.setSpeed(1);
    await _player.stop();
    await super.stop();
  }

  void _broadcast(PlaybackEvent event) {
    if (_tracks.isEmpty) return; // stopped/cleared: stay idle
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

/// The already-created handler, if any, so a screen opened while
/// audio plays from elsewhere shows the player (time/X) instead
/// of pretending nothing is playing.
RecitationAudioHandler? get existingRecitationHandler => _handler;

/// Stops playback if the handler was ever created (delete-my-data).
/// Also cancels verse-follow, or its listener could seek/pause
/// and keep a stale highlight alive after the wipe.
Future<void> stopRecitationPlayback() async {
  await VersePlayer.instance.stop(pause: false);
  await _handler?.stop();
}

/// Only MP3Quran hosts over HTTPS may be streamed/downloaded.
bool isAllowedRecitationUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  // No embedded credentials, no non-standard port: both are
  // lookalike/redirect tricks, never used by MP3Quran.
  if (uri.userInfo.isNotEmpty) return false;
  if (uri.hasPort && uri.port != 443) return false;
  return uri.host == 'mp3quran.net' || uri.host.endsWith('.mp3quran.net');
}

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

/// Ayah timing from MP3Quran v4 `/ayah-timings`:
/// `[ayah, start_ms, end_ms]` (ayah 0 = basmalah, -1 = istiadhah).
class AyahTiming {
  const AyahTiming(this.ayah, this.startMs, this.endMs);
  final int ayah;
  final int startMs;
  final int endMs;
  static List<AyahTiming> parse(dynamic body) {
    final data = body is Map ? body['data'] : body;
    final list = data is Map ? data['ayahs'] : data;
    if (list is! List) return const [];
    final byAyah = <int, AyahTiming>{};
    for (final e in list) {
      if (e is! List || e.length < 3) continue;
      final ayah = e[0], start = e[1], end = e[2];
      if (ayah is! num || start is! num || end is! num) continue;
      final t = AyahTiming(ayah.toInt(), start.toInt(), end.toInt());
      // -1 istiadhah / 0 basmalah are real; anything below, a
      // negative start, or end <= start is malformed data.
      if (t.ayah < -1 || t.startMs < 0 || t.endMs <= t.startMs) continue;
      byAyah.putIfAbsent(t.ayah, () => t);
    }
    return byAyah.values.toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
  }

  static int? verseAt(List<AyahTiming> timings, int positionMs) {
    for (final t in timings) {
      if (t.ayah > 0 && positionMs >= t.startMs && positionMs < t.endMs) {
        return t.ayah;
      }
    }
    return null;
  }
}

enum VersePlayMode { verseOnly, fromVerse }

enum VerseRepeatAction { keepPlaying, seekToStart, stop }

/// Repeat counting for verse-only playback. Position events keep
/// firing past the verse end until the seek lands; without the
/// latch, one burst burned every repeat and paused instantly.
class VerseRepeatGate {
  VerseRepeatGate({required int repeat})
    : _repeatsLeft = repeat < 0 ? 1 : repeat;
  int _repeatsLeft; // 0 = infinite
  bool _latched = false;

  VerseRepeatAction onPosition(int positionMs, int endMs) {
    if (positionMs < endMs) {
      _latched = false;
      return VerseRepeatAction.keepPlaying;
    }
    if (_latched) return VerseRepeatAction.keepPlaying;
    _latched = true;
    if (_repeatsLeft == 0) return VerseRepeatAction.seekToStart;
    return --_repeatsLeft > 0
        ? VerseRepeatAction.seekToStart
        : VerseRepeatAction.stop;
  }
}

/// Verse-level playback for memorization: play one verse (with
/// repeat count, 0 = infinite), or start from a verse and follow
/// highlighting via [current]. Uses surah audio + ayah timings;
/// when timings are unavailable it honestly falls back to playing
/// the surah from the start and [hasTimings] is false.
class VersePlayer {
  VersePlayer._();
  static final instance = VersePlayer._();
  final current = ValueNotifier<(int, int)?>(null);
  bool hasTimings = false;
  StreamSubscription<Duration>? _sub;
  StreamSubscription<ProcessingState>? _stateSub;
  VerseRepeatGate? _gate;
  String? _activeTrackId;
  int _activeSurah = 0;

  /// Every start/stop bumps the generation. An in-flight start
  /// (timings fetch, queue load, seek) or a position listener
  /// from a superseded start checks it after every await and
  /// abandons ship instead of playing/highlighting/stopping the
  /// newer session. Without this, rapid verse taps interleaved
  /// and stop-during-start still started playback.
  int _generation = 0;

  Future<bool> start({
    required RecitationsRepository repo,
    required DownloadManager downloads,
    required Reciter reciter,
    required int surah,
    required int verse,
    required VersePlayMode mode,
    int repeat = 1,
  }) async {
    final queue = repo.tracksFor(reciter);
    final index = queue.indexWhere((t) => t.surah == surah);
    if (index < 0) return false; // reciter does not cover it
    final generation = ++_generation;
    final epoch = DataEpoch.current;
    bool stale() => generation != _generation || !DataEpoch.isCurrent(epoch);
    await _cancelSubs();
    if (stale()) return false;
    current.value = null;
    var timings = await repo.ayahTimings(reciter, surah);
    if (stale()) return false;
    final target = timings.where((t) => t.ayah == verse).firstOrNull;
    hasTimings = target != null;
    _gate = VerseRepeatGate(repeat: repeat);
    _activeTrackId = queue[index].id;
    _activeSurah = surah;
    final handler = await recitationHandler(downloads);
    if (stale()) return false;
    if (handler.currentTrackId != queue[index].id) {
      final loaded = await handler.loadQueue(queue, index);
      if (!loaded || stale()) return false;
    }
    // No timings: truly from the surah start, even if this track
    // was paused mid-surah (the UI message promises that).
    await handler.seek(Duration(milliseconds: target?.startMs ?? 0));
    if (stale()) return false;
    // Highlight only a verse we can actually locate: with no
    // timings the old code highlighted the tapped verse while
    // playing from the surah start.
    current.value = target == null ? null : (surah, verse);
    _sub = handler.positionStream.listen((pos) async {
      if (stale()) return;
      // The queue auto-advances at surah end. Verse-only must
      // stop there even if endMs == track duration (position may
      // never reach it); from-verse follows into the next surah
      // under ITS number, loading its timings for highlight.
      final track = handler.currentTrack;
      if (track == null) return;
      if (track.id != _activeTrackId) {
        if (mode == VersePlayMode.verseOnly) {
          await handler.pause();
          if (!stale()) await stop(pause: false);
          return;
        }
        _activeTrackId = track.id;
        _activeSurah = track.surah;
        current.value = null; // until the new surah's timings land
        final next = await repo.ayahTimings(track.reciter, track.surah);
        if (stale() || _activeTrackId != track.id) return;
        timings = next;
        // Highlight catches up on the next position event.
        return;
      }
      final ms = pos.inMilliseconds;
      if (mode == VersePlayMode.verseOnly && target != null) {
        // Never highlight the NEXT verse in verse-only mode: the
        // position crosses into it before the repeat seek/stop
        // lands, and the highlight used to jump there.
        switch (_gate?.onPosition(ms, target.endMs)) {
          case VerseRepeatAction.seekToStart:
            await handler.seek(Duration(milliseconds: target.startMs));
          case VerseRepeatAction.stop:
            await handler.pause();
            if (!stale()) await stop(pause: false);
          case VerseRepeatAction.keepPlaying || null:
            break;
        }
        return;
      }
      final now = AyahTiming.verseAt(timings, ms);
      if (now != null && current.value != (_activeSurah, now)) {
        current.value = (_activeSurah, now);
      }
    });
    // End of the whole queue: position may never reach endMs and
    // no next track arrives, so completion is what clears the
    // highlight / verse-only session instead of leaving it lit.
    _stateSub = handler.processingStateStream.listen((state) async {
      if (state == ProcessingState.completed && !stale()) {
        await stop(pause: false);
      }
    });
    await handler.play();
    return !stale() && hasTimings;
  }

  Future<void> _cancelSubs() async {
    await _sub?.cancel();
    _sub = null;
    await _stateSub?.cancel();
    _stateSub = null;
  }

  /// Cancels verse-follow. By default also pauses the audio:
  /// "Stop listening" used to cancel only the listener and the
  /// recitation kept playing. Bumping the generation also
  /// abandons any start still in flight.
  Future<void> stop({bool pause = true}) async {
    _generation++;
    await _cancelSubs();
    _gate = null;
    _activeTrackId = null;
    current.value = null;
    // Full stop (clears queue/track), not just pause: it also
    // bumps the handler load generation, so a verse start still
    // loading its queue cannot land after "Stop listening".
    if (pause) await _handler?.stop();
  }
}
