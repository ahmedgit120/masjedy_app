import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../seasonal/kahf_repository.dart' show kTanzilAttribution;
import '../../seasonal/views/seasonal_widgets.dart';
import '../mushaf_repository.dart';
import '../recitation/recitation_disabled_card.dart';

/// Surah reader (Phase 6): verbatim Tanzil Uthmani v1.1 text
/// (CC BY 3.0), fully offline. Verse numbers are UI chrome beside
/// the text, never inserted into it. Tapping a verse marks it
/// last-read (and advances khatmah progress); the bookmark button
/// toggles a bookmark. Font scale persists on-device only.
/// Phase 7: recitation audio is present only as a disabled card
/// (licensing gate closed; see recitation/recitation_gate.dart).
class MushafReaderScreen extends StatefulWidget {
  const MushafReaderScreen({
    super.key,
    required this.surah,
    this.initialVerse,
    this.verses,
    this.repository,
    this.initialLastRead,
    this.initialBookmarks,
  });

  final int surah;

  /// Verse to scroll to on open (continue-reading / bookmark).
  final int? initialVerse;

  /// Test seams.
  final List<MushafVerse>? verses;
  final MushafRepository? repository;
  final MushafPosition? initialLastRead;
  final List<MushafPosition>? initialBookmarks;

  @override
  State<MushafReaderScreen> createState() => _MushafReaderScreenState();
}

class _MushafReaderScreenState extends State<MushafReaderScreen> {
  List<MushafVerse>? _verses;
  bool _failed = false;
  MushafPosition? _lastRead;
  List<MushafPosition> _bookmarks = const [];
  double _fontScale = 1.0;
  final _scrollController = ScrollController();
  final _verseKeys = <int, GlobalKey>{};
  bool _didInitialScroll = false;

  SurahMeta get _meta => surahMeta(widget.surah);
  bool get _isAr => context.locale.languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _verses = widget.verses;
    if (_verses == null) {
      (widget.repository ?? MushafRepository())
          .loadSurah(widget.surah)
          .then((v) {
            if (mounted) setState(() => _verses = v);
          })
          .catchError((_) {
            if (mounted) setState(() => _failed = true);
          });
    }
    _lastRead = widget.initialLastRead;
    _bookmarks = widget.initialBookmarks ?? const [];
    if (widget.initialLastRead == null && widget.initialBookmarks == null) {
      MushafStore.loadLastRead().then((v) {
        if (mounted) setState(() => _lastRead = v);
      });
      MushafStore.loadBookmarks().then((v) {
        if (mounted) setState(() => _bookmarks = v);
      });
    }
    MushafStore.loadFontScale().then((s) {
      if (mounted) setState(() => _fontScale = s);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _setFontScale(double scale) {
    final clamped = scale.clamp(0.8, 1.6);
    setState(() => _fontScale = clamped);
    MushafStore.saveFontScale(clamped);
  }

  void _markRead(int verse) {
    final pos = MushafPosition(widget.surah, verse);
    setState(() => _lastRead = pos);
    MushafStore.markRead(pos);
  }

  Future<void> _toggleBookmark(int verse) async {
    final updated = await MushafStore.toggleBookmark(
      MushafPosition(widget.surah, verse),
    );
    if (mounted) setState(() => _bookmarks = updated);
  }

  void _scrollToVerse(int verse) {
    final ctx = _verseKeys[verse]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 400),
        alignment: 0.05,
      );
    }
  }

  void _openSurah(int surah) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => MushafReaderScreen(surah: surah)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SeasonalScaffold(
      title:
          '${'mushaf_surah'.tr(namedArgs: {'number': '${widget.surah}'})} · '
          '${_meta.name(_isAr)}',
      actions: [
        IconButton(
          tooltip: 'kahf_font_smaller'.tr(),
          icon: Icon(Icons.text_decrease, color: AppColor.primaryColor1),
          onPressed: () => _setFontScale(_fontScale - 0.1),
        ),
        IconButton(
          tooltip: 'kahf_font_larger'.tr(),
          icon: Icon(Icons.text_increase, color: AppColor.primaryColor1),
          onPressed: () => _setFontScale(_fontScale + 0.1),
        ),
      ],
      body: _body(),
    );
  }

  Widget _body() {
    if (_failed) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24.w),
          child: Text(
            'mushaf_load_error'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular16,
          ),
        ),
      );
    }
    final verses = _verses;
    if (verses == null) {
      return Center(
        child: CircularProgressIndicator(color: AppColor.primaryColor1),
      );
    }
    // Scroll to the requested verse once verses are built. All
    // verse cards are built eagerly (SingleChildScrollView +
    // Column, like the Al-Kahf reader), so even verse 286 of
    // Al-Baqarah has a context; a lazy builder would silently
    // fail to jump to far verses.
    if (!_didInitialScroll && widget.initialVerse != null) {
      _didInitialScroll = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToVerse(widget.initialVerse!);
      });
    }
    return SingleChildScrollView(
      controller: _scrollController,
      padding: EdgeInsets.fromLTRB(
        16.w,
        12.h,
        16.w,
        scrollBottomPadding(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          RecitationDisabledCard(surah: widget.surah),
          for (final verse in verses) _verseCard(verse),
          _prevNext(),
          _attribution(),
        ],
      ),
    );
  }

  Widget _header() {
    final revelation = _meta.isMakki
        ? 'mushaf_makki'.tr()
        : 'mushaf_madani'.tr();
    final verses = 'mushaf_verses_count'.tr(
      namedArgs: {'count': '${_meta.verseCount}'},
    );
    final lastHere = _lastRead != null && _lastRead!.surah == widget.surah
        ? _lastRead!.verse
        : null;
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: SeasonalCard(
        highlighted: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isAr ? _meta.nameAr : _meta.nameEn,
              textDirection: _isAr
                  ? ui.TextDirection.rtl
                  : ui.TextDirection.ltr,
              style: AppStyle.bold20,
            ),
            SizedBox(height: 4.h),
            Text(
              '\u2066${_isAr ? _meta.nameEn : _meta.nameAr}\u2069 · $verses · '
              '$revelation',
              style: AppStyle.regular14,
            ),
            SizedBox(height: 4.h),
            Text('mushaf_tap_hint'.tr(), style: AppStyle.regular14),
            if (lastHere != null && lastHere > 1) ...[
              SizedBox(height: 10.h),
              OutlinedButton.icon(
                onPressed: () => _scrollToVerse(lastHere),
                icon: const Icon(Icons.bookmark_outline),
                label: Text(
                  'kahf_continue'.tr(namedArgs: {'number': '$lastHere'}),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColor.primaryColor1,
                  side: BorderSide(color: AppColor.primaryColor1),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _verseCard(MushafVerse verse) {
    final key = _verseKeys.putIfAbsent(verse.number, GlobalKey.new);
    final pos = MushafPosition(widget.surah, verse.number);
    final isLast = pos == _lastRead;
    final isBookmarked = _bookmarks.contains(pos);
    return Padding(
      key: key,
      padding: EdgeInsets.only(bottom: 10.h),
      child: SeasonalCard(
        highlighted: isLast,
        child: Semantics(
          button: true,
          label:
              '${_meta.name(_isAr)} · '
              '${'mushaf_verse'.tr(namedArgs: {'number': '${verse.number}'})}'
              '${isLast ? ' · ${'mushaf_last_read'.tr()}' : ''}',
          child: InkWell(
            // Tap marks the verse as last-read.
            onTap: () => _markRead(verse.number),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 4.h,
                      ),
                      decoration: BoxDecoration(
                        color: AppColor.primaryContainer.withValues(
                          alpha: 0.35,
                        ),
                        borderRadius: BorderRadius.circular(999.r),
                      ),
                      child: Text(
                        '${verse.number}',
                        style: AppStyle.semiBold14.copyWith(
                          color: AppColor.badgeGold,
                        ),
                      ),
                    ),
                    if (isLast) ...[
                      SizedBox(width: 8.w),
                      Icon(
                        Icons.bookmark,
                        size: 16.sp,
                        color: AppColor.primaryColor1,
                      ),
                    ],
                    const Spacer(),
                    IconButton(
                      tooltip: isBookmarked
                          ? 'mushaf_remove_bookmark'.tr()
                          : 'mushaf_add_bookmark'.tr(),
                      icon: Icon(
                        isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                        color: AppColor.primaryColor1,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () => _toggleBookmark(verse.number),
                    ),
                  ],
                ),
                SizedBox(height: 6.h),
                // Verbatim Tanzil text, RTL, never edited in code.
                Text(
                  verse.text,
                  textDirection: ui.TextDirection.rtl,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 22.sp * _fontScale,
                    height: 2.0,
                    color: AppColor.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _prevNext() {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 8.h),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: widget.surah > 1
                  ? () => _openSurah(widget.surah - 1)
                  : null,
              icon: const Icon(Icons.arrow_back_ios_new, size: 16),
              label: Text(
                widget.surah > 1
                    ? surahMeta(widget.surah - 1).name(_isAr)
                    : 'mushaf_previous_surah'.tr(),
                overflow: TextOverflow.ellipsis,
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColor.primaryColor1,
                side: BorderSide(color: AppColor.primaryColor1),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: widget.surah < kMushafSurahCount
                  ? () => _openSurah(widget.surah + 1)
                  : null,
              icon: const Icon(Icons.arrow_forward_ios, size: 16),
              label: Text(
                widget.surah < kMushafSurahCount
                    ? surahMeta(widget.surah + 1).name(_isAr)
                    : 'mushaf_next_surah'.tr(),
                overflow: TextOverflow.ellipsis,
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColor.primaryColor1,
                side: BorderSide(color: AppColor.primaryColor1),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _attribution() {
    return Padding(
      padding: EdgeInsets.only(top: 8.h),
      child: SeasonalCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('kahf_source'.tr(), style: AppStyle.semiBold16),
            SizedBox(height: 8.h),
            Text(
              kTanzilAttribution,
              textDirection: ui.TextDirection.ltr,
              style: TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 13,
                height: 1.6,
                color: AppColor.onSurfaceVariant,
              ),
            ),
            SizedBox(height: 8.h),
            Wrap(
              spacing: 8.w,
              children: [
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse('https://tanzil.net'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('tanzil.net'),
                ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse('https://creativecommons.org/licenses/by/3.0/'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('CC BY 3.0'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
