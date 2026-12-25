import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_style.dart';
import '../seasonal/views/seasonal_widgets.dart';
import 'recitations.dart';

/// PoC screen: 2 reciters x Al-Fatihah/Al-Baqarah. Streaming,
/// per-surah download to private storage, offline playback,
/// background/notification controls, delete. Attribution shown.
class RecitationsScreen extends StatefulWidget {
  const RecitationsScreen({super.key, this.initialTracks});
  final List<RecitationTrack>? initialTracks; // test seam
  @override
  State<RecitationsScreen> createState() => _RecitationsScreenState();
}

class _RecitationsScreenState extends State<RecitationsScreen> {
  final _repo = RecitationsRepository();
  final _downloads = DownloadManager();
  List<RecitationTrack> _tracks = [];
  PocReciter _reciter = pocReciters.first;
  RecitationAudioHandler? _handler;
  String? _error;
  bool _repeat = false;

  bool get _ar => context.locale.languageCode == 'ar';
  List<RecitationTrack> get _mine =>
      _tracks.where((t) => t.reciter == _reciter).toList();

  @override
  void initState() {
    super.initState();
    _downloads.addListener(_onDownloads);
    if (widget.initialTracks != null) {
      _tracks = widget.initialTracks!;
    } else {
      _load();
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
    try {
      _tracks = await _repo.fetch();
      await _downloads.refresh(_tracks);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        setState(() => _error = _ar
            ? 'تعذر الاتصال بـMP3Quran. السور المنزلة تعمل دون إنترنت بعد أول تحميل.'
            : 'Could not reach MP3Quran.');
      }
    }
  }

  Future<void> _play(RecitationTrack t) async {
    _handler ??= await recitationHandler(_downloads);
    await _handler!.loadQueue(_mine, _mine.indexOf(t));
    await _handler!.play();
    if (mounted) setState(() {});
  }

  String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}'
        : '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return SeasonalScaffold(
      title: _ar ? 'التلاوات' : 'Recitations',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final r in pocReciters)
                ChoiceChip(
                  label: Text(_ar ? r.nameAr : r.nameEn),
                  selected: r == _reciter,
                  onSelected: (_) => setState(() => _reciter = r),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _ar
                ? 'حفص عن عاصم · مرتل · المصدر: MP3Quran (mp3quran.net)'
                : 'Hafs an Asim · Murattal · Source: MP3Quran (mp3quran.net)',
            style: AppStyle.regular14,
          ),
          const SizedBox(height: 12),
          if (_error != null) Text(_error!, style: AppStyle.regular14),
          for (final t in _mine) _trackCard(t),
          if (_handler != null) _playerCard(),
          const SizedBox(height: 16),
          Text(
            _ar
                ? 'التلاوات من MP3Quran وفق تصريح الحقوق المنشور على موقعهم. التنزيل بطلبك فقط ويُحفظ داخل التطبيق للاستماع دون إنترنت، ويمكن حذفه في أي وقت.'
                : 'Recitations by MP3Quran under their published rights statement. Downloads are on request only, stored inside the app for offline listening, and can be deleted anytime.',
            style: AppStyle.regular14,
          ),
        ],
      ),
    );
  }

  Widget _trackCard(RecitationTrack t) {
    final state = _downloads.states[t.id] ?? DownloadState.notDownloaded;
    final p = _downloads.progress[t.id];
    return SeasonalCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${t.surah}. ${_ar ? pocSurahNamesAr[t.surah] : pocSurahNamesEn[t.surah]}',
                  style: AppStyle.semiBold16,
                ),
              ),
              Text(_fmt(Duration(milliseconds: t.durationMs)),
                  style: AppStyle.regular14),
            ],
          ),
          Text(
            switch (state) {
              DownloadState.downloaded =>
                _ar ? 'منزلة · تعمل دون إنترنت' : 'Downloaded · offline',
              DownloadState.downloading =>
                '${_ar ? 'جارٍ التنزيل' : 'Downloading'} ${p == null ? '' : '${(p * 100).round()}%'}',
              DownloadState.paused => _ar ? 'موقوف مؤقتًا' : 'Paused',
              DownloadState.failed => _ar ? 'فشل التنزيل' : 'Download failed',
              DownloadState.notDownloaded =>
                _ar ? 'بث مباشر أو تنزيل' : 'Stream or download',
            },
            style: AppStyle.regular14,
          ),
          if (state == DownloadState.downloading)
            LinearProgressIndicator(value: p),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.play_arrow),
                color: AppColor.primaryColor1,
                tooltip: _ar ? 'تشغيل' : 'Play',
                onPressed: () => _play(t),
              ),
              if (state == DownloadState.downloading)
                IconButton(
                  icon: const Icon(Icons.pause),
                  tooltip: _ar ? 'إيقاف التنزيل' : 'Pause download',
                  onPressed: () => _downloads.pause(t),
                )
              else if (state != DownloadState.downloaded)
                IconButton(
                  icon: const Icon(Icons.download_outlined),
                  tooltip: _ar ? 'تنزيل' : 'Download',
                  onPressed: () => _downloads.download(t),
                ),
              if (state == DownloadState.downloaded ||
                  state == DownloadState.paused)
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: _ar ? 'حذف' : 'Delete',
                  onPressed: () => _downloads.delete(t),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _playerCard() {
    final h = _handler!;
    return SeasonalCard(
      highlighted: true,
      child: StreamBuilder<Duration>(
        stream: h.positionStream,
        builder: (context, snap) {
          final pos = snap.data ?? Duration.zero;
          return StreamBuilder<Duration?>(
            stream: h.durationStream,
            builder: (context, dsnap) {
              final dur = dsnap.data ?? Duration.zero;
              return Column(
                children: [
                  Slider(
                    value: dur.inMilliseconds == 0
                        ? 0
                        : (pos.inMilliseconds / dur.inMilliseconds)
                            .clamp(0.0, 1.0),
                    onChanged: dur.inMilliseconds == 0
                        ? null
                        : (v) => h.seek(Duration(
                            milliseconds: (v * dur.inMilliseconds).round())),
                  ),
                  Text('${_fmt(pos)} / ${_fmt(dur)}',
                      style: AppStyle.regular14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                          icon: const Icon(Icons.skip_previous),
                          onPressed: h.skipToPrevious),
                      IconButton(
                        icon: Icon(h.playing ? Icons.pause : Icons.play_arrow),
                        iconSize: 36,
                        color: AppColor.primaryColor1,
                        onPressed: () async {
                          h.playing ? await h.pause() : await h.play();
                          if (mounted) setState(() {});
                        },
                      ),
                      IconButton(
                          icon: const Icon(Icons.skip_next),
                          onPressed: h.skipToNext),
                      IconButton(
                        icon: Icon(Icons.repeat,
                            color: _repeat ? AppColor.primaryColor1 : null),
                        onPressed: () {
                          _repeat = !_repeat;
                          h.setRepeat(_repeat);
                          setState(() {});
                        },
                      ),
                      PopupMenuButton<double>(
                        icon: const Icon(Icons.speed),
                        onSelected: h.setSpeed,
                        itemBuilder: (_) => [
                          for (final s in [0.75, 1.0, 1.25, 1.5, 2.0])
                            PopupMenuItem(value: s, child: Text('${s}x')),
                        ],
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
