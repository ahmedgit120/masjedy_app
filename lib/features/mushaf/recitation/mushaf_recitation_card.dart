import 'package:easy_localization/easy_localization.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../recitations/recitations.dart';
import '../../recitations/recitations_screen.dart';
import '../../seasonal/views/seasonal_widgets.dart';
import '../mushaf_repository.dart';

/// Enabled recitation card inside the Mushaf reader (Phase 1 fix,
/// 2027-01-01): plays/downloads this surah with the user's
/// selected MP3Quran reciter instead of the old disabled
/// "coming soon" card. Changing reciter opens the full
/// recitations screen.
class MushafRecitationCard extends StatefulWidget {
  const MushafRecitationCard({super.key, required this.surah, this.reciter});

  final int surah;

  /// Test seam.
  final Reciter? reciter;

  @override
  State<MushafRecitationCard> createState() => _MushafRecitationCardState();
}

class _MushafRecitationCardState extends State<MushafRecitationCard> {
  final _repo = RecitationsRepository();
  final _downloads = DownloadManager.shared;
  Reciter _reciter = defaultReciters.first;
  // Pick up already-playing audio started elsewhere, so the
  // button shows pause instead of restarting the surah.
  RecitationAudioHandler? _handler = existingRecitationHandler;
  bool _busy = false;

  bool get _ar => context.locale.languageCode == 'ar';
  RecitationTrack get _track => RecitationTrack(
    reciter: _reciter,
    surah: widget.surah,
    url: _reciter.urlFor(widget.surah),
  );
  bool get _isCurrent => _handler?.currentTrackId == _track.id;
  bool get _playing => _isCurrent && (_handler?.playing ?? false);
  DownloadState get _dlState =>
      _downloads.states[_track.id] ?? DownloadState.notDownloaded;

  @override
  void initState() {
    super.initState();
    if (widget.reciter != null) {
      _reciter = widget.reciter!;
    } else {
      _loadReciter();
    }
    _downloads.addListener(_refresh);
    _downloads.refresh([_track]);
  }

  Future<void> _loadReciter() async {
    final cached = await _repo.cachedReciters();
    final saved = await _repo.selectedCode();
    final pool = cached.isNotEmpty ? cached : defaultReciters;
    if (!mounted) return;
    setState(() {
      _reciter = pool.where((r) => r.code == saved).firstOrNull ?? pool.first;
    });
    await _downloads.refresh([_track]);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _downloads.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _togglePlay() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      _handler ??= await recitationHandler(_downloads);
      if (_isCurrent) {
        _playing ? await _handler!.pause() : await _handler!.play();
      } else {
        await VersePlayer.instance.stop(pause: false);
        final resolved = await _repo.resolveTrack(_track);
        final queue = [
          for (final t in _repo.tracksFor(_reciter))
            t.surah == widget.surah ? resolved : t,
        ];
        final index = queue.indexWhere((t) => t.surah == widget.surah);
        if (index < 0) throw StateError('surah not covered');
        await _handler!.loadQueue(queue, index);
        await _handler!.play();
      }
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    try {
      final resolved = await _repo.resolveTrack(_track);
      final bytes = resolved.bytes ?? await _repo.headBytes(resolved.url);
      if (bytes != null && bytes > 30 * 1024 * 1024 && mounted) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text(_ar ? 'تنزيل سورة كبيرة' : 'Large download'),
            content: Text(
              _ar
                  ? 'حجم السورة حوالي ${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB. تكمل؟'
                  : 'About ${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB. Continue?',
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
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_ar ? 'تعذر التنزيل.' : 'Download failed.')),
        );
      }
    }
  }

  Future<void> _downloadAll() async {
    final tracks = _repo.tracksFor(_reciter);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(_ar ? 'تنزيل المصحف كاملًا' : 'Download whole Mushaf'),
        content: Text(
          _ar
              ? 'هيتنزّل ${tracks.length} سورة بصوت ${_reciter.name(true)}. الحجم الكلي ممكن يوصل لمئات الميجا أو أكتر حسب القارئ. يفضل Wi-Fi ومساحة فاضية. تقدر تلغي في أي وقت والمنزّل يفضل موجود.'
              : 'Downloads ${tracks.length} surahs by ${_reciter.name(false)}. Total size can be hundreds of MB or more. Wi-Fi recommended. You can cancel anytime; finished surahs stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_ar ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_ar ? 'تنزيل الكل' : 'Download all'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _downloads.downloadAll(tracks, resolve: _repo.resolveTrack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final meta = surahMeta(widget.surah);
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: SeasonalCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.headphones, color: AppColor.primaryColor1),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    'recitation_title'.tr(),
                    style: AppStyle.semiBold16,
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      AppPageRoute<void>(
                        builder: (_) => const RecitationsScreen(),
                      ),
                    );
                    await _loadReciter();
                  },
                  child: Text(_ar ? 'كل التلاوات' : 'All recitations'),
                ),
              ],
            ),
            Text(
              '${_reciter.name(_ar)} · ${_reciter.riwayah(_ar)} · '
              '${_reciter.styleLabel(_ar)}',
              style: AppStyle.regular14,
            ),
            SizedBox(height: 10.h),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy || !_reciter.surahs.contains(widget.surah)
                        ? null
                        : _togglePlay,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(_playing ? Icons.pause : Icons.play_arrow),
                    label: Text(
                      _playing
                          ? (_ar ? 'إيقاف مؤقت' : 'Pause')
                          : 'recitation_play_surah'.tr(
                              namedArgs: {'number': '${widget.surah}'},
                            ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _dlState == DownloadState.downloading ||
                            _dlState == DownloadState.downloaded ||
                            !_reciter.surahs.contains(widget.surah)
                        ? null
                        : _download,
                    icon: Icon(
                      _dlState == DownloadState.downloaded
                          ? Icons.offline_pin
                          : Icons.download_outlined,
                    ),
                    label: Text(
                      _dlState == DownloadState.downloaded
                          ? (_ar ? 'منزّلة' : 'Downloaded')
                          : _dlState == DownloadState.downloading
                          ? '${((_downloads.progress[_track.id] ?? 0) * 100).round()}%'
                          : 'recitation_download'.tr(),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            if (_downloads.downloadAllRunning) ...[
              LinearProgressIndicator(
                value: _downloads.downloadAllProgress.$2 == 0
                    ? null
                    : _downloads.downloadAllProgress.$1 /
                          _downloads.downloadAllProgress.$2,
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _ar
                          ? 'تنزيل المصحف: ${_downloads.downloadAllProgress.$1}/${_downloads.downloadAllProgress.$2} سورة${_downloads.downloadAllFailed > 0 ? ' · فشل ${_downloads.downloadAllFailed}' : ''}'
                          : 'Downloading: ${_downloads.downloadAllProgress.$1}/${_downloads.downloadAllProgress.$2}${_downloads.downloadAllFailed > 0 ? ' · ${_downloads.downloadAllFailed} failed' : ''}',
                      style: AppStyle.regular14,
                    ),
                  ),
                  TextButton(
                    onPressed: _downloads.cancelDownloadAll,
                    child: Text(_ar ? 'إلغاء' : 'Cancel'),
                  ),
                ],
              ),
            ] else
              OutlinedButton.icon(
                onPressed: _downloadAll,
                icon: const Icon(Icons.download_for_offline_outlined),
                label: Text(
                  _ar
                      ? 'تنزيل المصحف كاملًا بصوت القارئ'
                      : 'Download whole Mushaf (this reciter)',
                ),
              ),
            SizedBox(height: 6.h),
            Text(
              _ar
                  ? 'بصوت ${_reciter.name(true)} لسورة ${meta.nameAr}'
                  : '${meta.nameEn} by ${_reciter.name(false)}',
              style: AppStyle.regular14,
            ),
          ],
        ),
      ),
    );
  }
}
