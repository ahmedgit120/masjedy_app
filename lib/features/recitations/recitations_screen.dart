import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_style.dart';
import '../seasonal/views/seasonal_widgets.dart';
import 'recitations.dart';

/// Full recitations: every MP3Quran reciter (bottom sheet with
/// search), all 114 surahs, streaming, per-surah download to
/// private storage, offline playback, background/notification
/// controls, delete one/all. Attribution shown; no footer text
/// (Ahmed's call).
class RecitationsScreen extends StatefulWidget {
  const RecitationsScreen({
    super.key,
    this.initialReciters,
    this.initialTracks,
    this.initialStates,
    this.initialProgress,
    this.initialError,
    this.initialReciter,
    this.previewPlayer = false,
    this.openReciterSheetOnStart = false,
  });
  final List<Reciter>? initialReciters; // test seam
  final List<RecitationTrack>? initialTracks; // test seam
  final Map<String, DownloadState>? initialStates; // test seam
  final Map<String, double>? initialProgress; // test seam
  final String? initialError; // test seam
  final Reciter? initialReciter; // test seam
  final bool previewPlayer; // test seam: static player card
  final bool openReciterSheetOnStart; // test seam
  @override
  State<RecitationsScreen> createState() => _RecitationsScreenState();
}

class _RecitationsScreenState extends State<RecitationsScreen> {
  final _repo = RecitationsRepository();
  final _downloads = DownloadManager();
  List<Reciter> _reciters = defaultReciters;
  Reciter _reciter = defaultReciters.first;
  List<RecitationTrack> _tracks = [];
  RecitationAudioHandler? _handler;
  String? _error;
  bool _loadingCatalogue = false;
  bool _repeat = false;
  String _surahQuery = '';
  int _downloadedBytes = 0;
  int _downloadedCount = 0;

  bool get _ar => context.locale.languageCode == 'ar';
  List<RecitationTrack> get _visible => _surahQuery.isEmpty
      ? _tracks
      : _tracks
            .where(
              (t) =>
                  t.surahNameAr.contains(_surahQuery) ||
                  t.surahNameEn.toLowerCase().contains(
                    _surahQuery.toLowerCase(),
                  ) ||
                  '${t.surah}' == _surahQuery,
            )
            .toList();

  @override
  void initState() {
    super.initState();
    _downloads.addListener(_onDownloads);
    if (widget.initialStates != null) {
      _downloads.states.addAll(widget.initialStates!);
    }
    if (widget.initialProgress != null) {
      _downloads.progress.addAll(widget.initialProgress!);
    }
    _error = widget.initialError;
    if (widget.initialReciters != null) _reciters = widget.initialReciters!;
    if (widget.initialReciter != null) _reciter = widget.initialReciter!;
    if (widget.initialTracks != null) {
      // Test seam: keep the given tracks (with durations) for the
      // selected reciter, full list for any other.
      _tracks = widget.initialTracks!
          .where((t) => t.reciter == _reciter)
          .toList();
      if (_tracks.isEmpty) _tracks = _repo.tracksFor(_reciter);
    } else {
      _tracks = _repo.tracksFor(_reciter);
      _load();
    }
    if (widget.openReciterSheetOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _pickReciter());
    }
  }

  void _onDownloads() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _downloads.removeListener(_onDownloads);
    super.dispose(); // audio keeps playing in background
  }

  Future<void> _load() async {
    setState(() => _loadingCatalogue = true);
    try {
      final reciters = await _repo.fetchReciters();
      final saved = await _repo.selectedCode();
      if (!mounted) return;
      setState(() {
        _reciters = reciters;
        _reciter =
            reciters.where((r) => r.code == saved).firstOrNull ??
            reciters.where((r) => r.code == _reciter.code).firstOrNull ??
            reciters.first;
        _tracks = _repo.tracksFor(_reciter);
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _ar
              ? 'تعذر الاتصال بـMP3Quran. السور المنزلة تعمل دون إنترنت.'
              : 'Could not reach MP3Quran. Downloaded surahs work offline.',
        );
      }
    } finally {
      if (mounted) setState(() => _loadingCatalogue = false);
      await _refreshDownloads();
    }
  }

  Future<void> _refreshDownloads() async {
    await _downloads.refresh(_tracks);
    _downloadedBytes = await _downloads.totalDownloadedBytes();
    _downloadedCount = await _downloads.downloadedCount();
    if (mounted) setState(() {});
  }

  Future<void> _selectReciter(Reciter r) async {
    setState(() {
      _reciter = r;
      _tracks = _repo.tracksFor(r);
    });
    await _repo.saveSelectedCode(r.code);
    await _refreshDownloads();
  }

  Future<void> _pickReciter() async {
    final picked = await showModalBottomSheet<Reciter>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColor.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) =>
          _ReciterSheet(reciters: _reciters, selected: _reciter, ar: _ar),
    );
    if (picked != null && picked != _reciter) await _selectReciter(picked);
  }

  Future<void> _play(RecitationTrack t) async {
    try {
      final resolved = await _repo.resolveTrack(t);
      final queue = [
        for (final e in _tracks) e.surah == t.surah ? resolved : e,
      ];
      _handler ??= await recitationHandler(_downloads);
      await _handler!.loadQueue(
        queue,
        queue.indexWhere((e) => e.surah == t.surah),
      );
      await _handler!.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _ar
                  ? 'تعذر التشغيل. تأكد من الإنترنت أو نزّل السورة أولًا.'
                  : 'Could not play. Check your connection or download first.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _download(RecitationTrack t) async {
    final resolved = await _repo.resolveTrack(t);
    final bytes = resolved.bytes ?? await _repo.headBytes(resolved.url);
    if (bytes != null && bytes > 30 * 1024 * 1024 && mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(_ar ? 'تنزيل سورة كبيرة' : 'Large download'),
          content: Text(
            _ar
                ? 'حجم ${resolved.surahNameAr} بصوت ${_reciter.nameAr} حوالي ${_fmtBytes(bytes)}. هيستهلك من باقتك ومساحة جهازك. تكمل؟'
                : '${resolved.surahNameEn} by ${_reciter.nameEn} is about ${_fmtBytes(bytes)}. Continue?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(_ar ? 'إلغاء' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(_ar ? 'تنزيل' : 'Download'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _downloads.download(resolved);
    await _refreshDownloads();
  }

  Future<void> _deleteAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(_ar ? 'حذف كل التلاوات المنزلة؟' : 'Delete all downloads?'),
        content: Text(
          _ar
              ? 'هيتحذف $_downloadedCount ملف (${_fmtBytes(_downloadedBytes)}) من جهازك.'
              : '$_downloadedCount files (${_fmtBytes(_downloadedBytes)}) will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_ar ? 'حذف الكل' : 'Delete all'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _downloads.deleteAll();
      await _refreshDownloads();
    }
  }

  String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '$m:${s.toString().padLeft(2, '0')}';
  }

  String _fmtBytes(int b) => b >= 1024 * 1024
      ? '${(b / (1024 * 1024)).toStringAsFixed(b >= 100 * 1024 * 1024 ? 0 : 1)} MB'
      : '${(b / 1024).round()} KB';

  @override
  Widget build(BuildContext context) {
    return SeasonalScaffold(
      title: _ar ? 'التلاوات' : 'Recitations',
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SeasonalCard(
                  highlighted: true,
                  child: InkWell(
                    onTap: _pickReciter,
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: AppColor.primaryColor1.withValues(
                              alpha: 0.14,
                            ),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColor.primaryColor1.withValues(
                                alpha: 0.45,
                              ),
                            ),
                          ),
                          child: Icon(
                            Icons.record_voice_over,
                            color: AppColor.primaryColor1,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _reciter.name(_ar),
                                style: AppStyle.semiBold16,
                              ),
                              Text(
                                '${_reciter.riwayah(_ar)} · ${_reciter.styleLabel(_ar)} · '
                                '${_ar ? '${_reciter.surahs.length} سورة' : '${_reciter.surahs.length} surahs'}'
                                '${_reciter.isComplete ? (_ar ? ' · كامل' : ' · complete') : ''}',
                                style: AppStyle.regular14,
                              ),
                            ],
                          ),
                        ),
                        if (_loadingCatalogue)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: AppColor.surfaceContainerHigh,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColor.outlineVariant.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                            ),
                            child: Icon(
                              Icons.expand_more,
                              color: AppColor.primaryColor1,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _ar
                      ? 'المصدر: MP3Quran (mp3quran.net) · ${_reciters.length} تلاوة'
                      : 'Source: MP3Quran (mp3quran.net) · ${_reciters.length} recitations',
                  style: AppStyle.regular14,
                ),
                if (_downloadedCount > 0)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _ar
                              ? 'منزل على الجهاز: $_downloadedCount سورة · ${_fmtBytes(_downloadedBytes)}'
                              : 'Downloaded: $_downloadedCount surahs · ${_fmtBytes(_downloadedBytes)}',
                          style: AppStyle.regular14,
                        ),
                      ),
                      TextButton(
                        onPressed: _deleteAll,
                        child: Text(_ar ? 'حذف الكل' : 'Delete all'),
                      ),
                    ],
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 4),
                  Text(_error!, style: AppStyle.regular14),
                ],
                const SizedBox(height: 8),
                TextField(
                  onChanged: (v) => setState(() => _surahQuery = v.trim()),
                  decoration: InputDecoration(
                    hintText: _ar ? 'ابحث عن سورة…' : 'Search surah…',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                scrollBottomPadding(context),
              ),
              itemCount: _visible.length,
              itemBuilder: (_, i) => _trackCard(_visible[i]),
            ),
          ),
          if (_handler != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                scrollBottomPadding(context, extra: 16),
              ),
              child: _playerCard(),
            )
          else if (widget.previewPlayer)
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                scrollBottomPadding(context, extra: 16),
              ),
              child: _playerBody(
                pos: const Duration(seconds: 18),
                dur: const Duration(seconds: 52),
                playing: true,
                onSeek: (_) {},
                onPrevious: () {},
                onPlayPause: () {},
                onNext: () {},
                onRepeat: () => setState(() => _repeat = !_repeat),
                onSpeed: (_) {},
              ),
            ),
        ],
      ),
    );
  }

  Widget _trackCard(RecitationTrack t) {
    final state = _downloads.states[t.id] ?? DownloadState.notDownloaded;
    final p = _downloads.progress[t.id];
    final downloaded = state == DownloadState.downloaded;
    final status = switch (state) {
      DownloadState.downloaded => _ar ? 'دون إنترنت' : 'Offline',
      DownloadState.downloading =>
        '${_ar ? 'جارٍ التنزيل' : 'Downloading'} ${p == null ? '' : '${(p * 100).round()}%'}',
      DownloadState.paused => _ar ? 'موقوف مؤقتًا' : 'Paused',
      DownloadState.failed => _ar ? 'فشل التنزيل' : 'Download failed',
      DownloadState.notDownloaded => _ar ? 'بث أو تنزيل' : 'Stream / download',
    };
    final statusIcon = switch (state) {
      DownloadState.downloaded => Icons.offline_pin_outlined,
      DownloadState.downloading => Icons.downloading_outlined,
      DownloadState.paused => Icons.pause_circle_outline,
      DownloadState.failed => Icons.error_outline,
      DownloadState.notDownloaded => Icons.podcasts_outlined,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [
              AppColor.surfaceContainerHigh,
              AppColor.surfaceContainerLow,
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: downloaded
                ? AppColor.primaryColor1.withValues(alpha: 0.55)
                : AppColor.outlineVariant.withValues(alpha: 0.35),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                // Surah number medallion.
                Container(
                  width: 46,
                  height: 46,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColor.primaryColor1.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColor.primaryColor1.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    '${t.surah}',
                    style: AppStyle.semiBold16.copyWith(
                      color: AppColor.primaryColor1,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _ar ? t.surahNameAr : t.surahNameEn,
                        style: AppStyle.semiBold16,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 3),
                      // Wrap: on narrow screens the duration drops
                      // whole to the next line instead of squeezing
                      // the status into word-by-word wrapping.
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        children: [
                          Icon(
                            statusIcon,
                            size: 15,
                            color: state == DownloadState.failed
                                ? AppColor.errorColor
                                : AppColor.primaryColor1,
                          ),
                          Text(
                            status,
                            softWrap: false,
                            style: AppStyle.regular14.copyWith(
                              color: state == DownloadState.failed
                                  ? AppColor.errorColor
                                  : AppColor.onSurfaceVariant,
                            ),
                          ),
                          if (t.durationMs > 0)
                            Text(
                              '· ${_fmt(Duration(milliseconds: t.durationMs))}',
                              softWrap: false,
                              style: AppStyle.regular14.copyWith(
                                color: AppColor.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (state == DownloadState.downloading)
                  _circleAction(
                    icon: Icons.pause,
                    tooltip: _ar ? 'إيقاف التنزيل' : 'Pause download',
                    onPressed: () => _downloads.pause(t),
                  )
                else if (!downloaded)
                  _circleAction(
                    icon: Icons.download_outlined,
                    tooltip: _ar ? 'تنزيل' : 'Download',
                    onPressed: () => _download(t),
                  ),
                if (downloaded || state == DownloadState.paused)
                  _circleAction(
                    icon: Icons.delete_outline,
                    tooltip: _ar ? 'حذف' : 'Delete',
                    onPressed: () async {
                      await _downloads.delete(t);
                      await _refreshDownloads();
                    },
                  ),
                const SizedBox(width: 8),
                // Primary play button: filled gold disc.
                Tooltip(
                  message: _ar ? 'تشغيل' : 'Play',
                  child: Material(
                    color: AppColor.primaryColor1,
                    shape: const CircleBorder(),
                    elevation: 3,
                    shadowColor: AppColor.primaryColor1.withValues(alpha: 0.5),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _play(t),
                      child: SizedBox(
                        width: 46,
                        height: 46,
                        child: Icon(
                          Icons.play_arrow,
                          color: AppColor.onPrimary,
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (state == DownloadState.downloading)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(
                  value: p?.clamp(0.0, 1.0),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(3),
                  color: AppColor.primaryColor1,
                  // Explicit track colour: the theme default rendered
                  // indistinguishable from the gold value bar, so a
                  // 45% download looked complete.
                  backgroundColor: AppColor.surfaceContainerHighest,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _circleAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColor.surfaceContainerHighest.withValues(alpha: 0.55),
        shape: CircleBorder(
          side: BorderSide(
            color: AppColor.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: 20, color: AppColor.onSurfaceVariant),
          ),
        ),
      ),
    );
  }

  Widget _playerCard() {
    final h = _handler!;
    return StreamBuilder<Duration>(
      stream: h.positionStream,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        return StreamBuilder<Duration?>(
          stream: h.durationStream,
          builder: (context, dsnap) => _playerBody(
            pos: pos,
            dur: dsnap.data ?? Duration.zero,
            playing: h.playing,
            onSeek: (v) => h.seek(v),
            onPrevious: h.skipToPrevious,
            onPlayPause: () async {
              h.playing ? await h.pause() : await h.play();
              if (mounted) setState(() {});
            },
            onNext: h.skipToNext,
            onRepeat: () {
              _repeat = !_repeat;
              h.setRepeat(_repeat);
              setState(() {});
            },
            onSpeed: h.setSpeed,
          ),
        );
      },
    );
  }

  Widget _playerBody({
    required Duration pos,
    required Duration dur,
    required bool playing,
    required ValueChanged<Duration> onSeek,
    required VoidCallback onPrevious,
    required VoidCallback onPlayPause,
    required VoidCallback onNext,
    required VoidCallback onRepeat,
    required ValueChanged<double> onSpeed,
  }) {
    return SeasonalCard(
      highlighted: true,
      child: Column(
        children: [
          Slider(
            value: dur.inMilliseconds == 0
                ? 0
                : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0),
            onChanged: dur.inMilliseconds == 0
                ? null
                : (v) => onSeek(
                    Duration(milliseconds: (v * dur.inMilliseconds).round()),
                  ),
          ),
          Text('${_fmt(pos)} / ${_fmt(dur)}', style: AppStyle.regular14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.skip_previous),
                onPressed: onPrevious,
              ),
              IconButton(
                icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                iconSize: 36,
                color: AppColor.primaryColor1,
                onPressed: onPlayPause,
              ),
              IconButton(icon: const Icon(Icons.skip_next), onPressed: onNext),
              IconButton(
                icon: Icon(
                  Icons.repeat,
                  color: _repeat ? AppColor.primaryColor1 : null,
                ),
                onPressed: onRepeat,
              ),
              PopupMenuButton<double>(
                icon: const Icon(Icons.speed),
                onSelected: onSpeed,
                itemBuilder: (_) => [
                  for (final s in [0.75, 1.0, 1.25, 1.5, 2.0])
                    PopupMenuItem(value: s, child: Text('${s}x')),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Reciter picker: searchable bottom sheet over the whole
/// MP3Quran catalogue, complete recitations first.
class _ReciterSheet extends StatefulWidget {
  const _ReciterSheet({
    required this.reciters,
    required this.selected,
    required this.ar,
  });
  final List<Reciter> reciters;
  final Reciter selected;
  final bool ar;
  @override
  State<_ReciterSheet> createState() => _ReciterSheetState();
}

class _ReciterSheetState extends State<_ReciterSheet> {
  String _query = '';

  List<Reciter> get _visible {
    if (_query.isEmpty) return widget.reciters;
    final q = _query.toLowerCase();
    return widget.reciters
        .where(
          (r) =>
              r.nameAr.contains(_query) ||
              r.nameEn.toLowerCase().contains(q) ||
              r.riwayahAr.contains(_query) ||
              r.riwayahEn.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final ar = widget.ar;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: AppColor.outlineVariant,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ar ? 'اختر القارئ' : 'Choose reciter',
                  style: AppStyle.semiBold18,
                ),
                const SizedBox(height: 4),
                Text(
                  ar
                      ? '${widget.reciters.length} تلاوة من MP3Quran · المصحف الكامل أولًا'
                      : '${widget.reciters.length} recitations from MP3Quran · complete first',
                  style: AppStyle.regular14,
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: ar
                        ? 'ابحث عن قارئ أو رواية…'
                        : 'Search reciter or riwayah…',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              itemCount: _visible.length,
              itemBuilder: (_, i) {
                final r = _visible[i];
                final selected = r == widget.selected;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    decoration: BoxDecoration(
                      color: selected
                          ? AppColor.primaryColor1.withValues(alpha: 0.12)
                          : AppColor.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected
                            ? AppColor.primaryColor1.withValues(alpha: 0.6)
                            : AppColor.outlineVariant.withValues(alpha: 0.3),
                      ),
                    ),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      leading: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColor.primaryColor1.withValues(
                            alpha: selected ? 0.2 : 0.1,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.record_voice_over,
                          size: 20,
                          color: selected
                              ? AppColor.primaryColor1
                              : AppColor.onSurfaceVariant,
                        ),
                      ),
                      title: Text(r.name(ar), style: AppStyle.semiBold16),
                      subtitle: Text(
                        '${r.riwayah(ar)} · ${r.styleLabel(ar)} · '
                        '${ar ? '${r.surahs.length} سورة' : '${r.surahs.length} surahs'}'
                        '${r.isComplete ? (ar ? ' · كامل' : ' · complete') : ''}',
                        style: AppStyle.regular14,
                      ),
                      trailing: selected
                          ? Icon(
                              Icons.check_circle,
                              color: AppColor.primaryColor1,
                            )
                          : null,
                      onTap: () => Navigator.pop(context, r),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
