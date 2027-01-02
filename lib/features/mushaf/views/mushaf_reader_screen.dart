import 'dart:ui' as ui;
import 'package:mosques_app/core/motion/app_motion.dart';

import 'package:flutter/gestures.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../seasonal/views/seasonal_widgets.dart';
import '../mushaf_repository.dart';
import '../mushaf_pages.dart';
import '../recitation/mushaf_recitation_card.dart';
import '../../recitations/recitations.dart';

/// Surah reader (Phase 6): verbatim Tanzil Uthmani v1.1 text
/// (CC BY 3.0), fully offline. Verse numbers are UI chrome beside
/// the text, never inserted into it. Tapping a verse marks it
/// last-read (and advances khatmah progress); the bookmark button
/// toggles a bookmark. Font scale persists on-device only.
/// Recitation audio plays/downloads this surah with the selected
/// MP3Quran reciter. Two reading modes: standard 604-page Mushaf
/// pages with swipe flipping (default) and compact verse cards.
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
  bool _pageMode = true;
  MushafPageStyle _pageStyle = MushafPageStyle.blackGold;
  List<List<MushafVerse>>? _allSurahs;
  PageController? _pageController;
  int _currentPage = 1;
  // One recognizer per visited verse, reused across rebuilds.
  // The old list appended a recognizer per verse per rebuild,
  // so flipping pages leaked thousands until dispose.
  final _recognizers = <(int, int), LongPressGestureRecognizer>{};
  (int, int)? _playingVerse;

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
    MushafStore.loadPageMode().then((v) {
      if (mounted) setState(() => _pageMode = v);
    });
    MushafStore.loadPageStyle().then((v) {
      if (mounted) setState(() => _pageStyle = v);
    });
    VersePlayer.instance.current.addListener(_onPlayingVerse);
    (widget.repository ?? MushafRepository())
        .load()
        .then((all) {
          if (!mounted) return;
          final page = mushafPageFor(widget.surah, widget.initialVerse ?? 1, [
            for (final s in kSurahs) s.verseCount,
          ]);
          setState(() {
            _allSurahs = all;
            _currentPage = page;
            _pageController = PageController(initialPage: page - 1);
          });
        })
        .catchError((_) {});
  }

  void _onPlayingVerse() {
    final v = VersePlayer.instance.current.value;
    if (!mounted) return;
    setState(() => _playingVerse = v);
    // Follow along: flip to the playing verse's page.
    if (v != null && _pageMode && _pageController != null) {
      final page = mushafPageFor(v.$1, v.$2, [
        for (final s in kSurahs) s.verseCount,
      ]);
      if (page != _currentPage) {
        _pageController!.animateToPage(
          page - 1,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
    }
  }

  Future<void> _verseSheet(int surah, int verse) async {
    var repeat = 3;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _isAr
                      ? 'الآية $verse من سورة ${surahMeta(surah).nameAr}'
                      : 'Verse $verse',
                  style: AppStyle.bold20,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    for (final r in [1, 3, 5, 10, 0])
                      ChoiceChip(
                        label: Text(
                          r == 0
                              ? (_isAr ? 'تكرار ∞' : 'Repeat ∞')
                              : (_isAr ? 'تكرار ×$r' : 'Repeat ×$r'),
                        ),
                        selected: repeat == r,
                        onSelected: (_) => setSheet(() => repeat = r),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'verse:$repeat'),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(
                    _isAr ? 'اسمع الآية دي بس' : 'Play this verse only',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(ctx, 'from'),
                  icon: const Icon(Icons.playlist_play),
                  label: Text(
                    _isAr
                        ? 'ابدأ الاستماع من الآية دي'
                        : 'Start listening from this verse',
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'stop'),
                  child: Text(_isAr ? 'إيقاف الاستماع' : 'Stop listening'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'stop') {
      await VersePlayer.instance.stop();
      return;
    }
    final repo = RecitationsRepository();
    final cached = await repo.cachedReciters();
    final saved = await repo.selectedCode();
    final pool = cached.isNotEmpty ? cached : defaultReciters;
    final reciter =
        pool.where((r) => r.code == saved).firstOrNull ?? pool.first;
    if (!reciter.surahs.contains(surah)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isAr
                  ? 'القارئ المختار لا يغطي السورة دي. غيّر القارئ من التلاوات.'
                  : 'The selected reciter does not cover this surah.',
            ),
          ),
        );
      }
      return;
    }
    bool ok;
    try {
      ok = await VersePlayer.instance.start(
        repo: repo,
        downloads: DownloadManager.shared,
        reciter: reciter,
        surah: surah,
        verse: verse,
        mode: action == 'from'
            ? VersePlayMode.fromVerse
            : VersePlayMode.verseOnly,
        repeat: action.startsWith('verse:')
            ? int.parse(action.split(':')[1])
            : 1,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isAr
                  ? 'تعذر التشغيل. تأكد من الإنترنت أو نزّل السورة أولًا.'
                  : 'Could not play. Check your connection or download first.',
            ),
          ),
        );
      }
      return;
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isAr
                ? 'توقيتات الآيات غير متاحة للقارئ ده، فالتشغيل من أول السورة.'
                : 'Ayah timings unavailable for this reciter; playing from surah start.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    VersePlayer.instance.current.removeListener(_onPlayingVerse);
    for (final r in _recognizers.values) {
      r.dispose();
    }
    _pageController?.dispose();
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

  Future<void> _toggleBookmark(int verse) =>
      _toggleBookmarkFor(widget.surah, verse);

  Future<void> _toggleBookmarkFor(int surah, int verse) async {
    final updated = await MushafStore.toggleBookmark(
      MushafPosition(surah, verse),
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
      AppPageRoute<void>(builder: (_) => MushafReaderScreen(surah: surah)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_pageMode &&
        _allSurahs != null &&
        _pageController != null &&
        !_failed) {
      return Scaffold(backgroundColor: _pageBg, body: _body());
    }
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
    if (_pageMode && _allSurahs != null && _pageController != null) {
      return SafeArea(
        child: Column(
          children: [
            _pageTopBar(),
            Expanded(child: _pageView()),
            _pageBottomBar(),
          ],
        ),
      );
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
          _modeToggle(),
          _styleToggle(),
          MushafRecitationCard(surah: widget.surah),
          for (final verse in verses) _verseCard(verse),
          _prevNext(),
        ],
      ),
    );
  }

  Widget _modeToggle() {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 10.h),
      child: SegmentedButton<bool>(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColor.onPrimary
                : AppColor.onSurface,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColor.primaryColor1
                : Colors.transparent,
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: AppColor.primaryColor1.withValues(alpha: .5)),
          ),
          iconColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColor.onPrimary
                : AppColor.onSurface,
          ),
          textStyle: WidgetStatePropertyAll(
            TextStyle(
              fontSize: 14,
              fontFamily: 'IBMPlexSansArabic',
              color: AppColor.onSurface,
            ),
          ),
        ),
        segments: [
          ButtonSegment(
            value: true,
            icon: Icon(
              Icons.menu_book_outlined,
              color: _pageMode ? AppColor.onPrimary : AppColor.onSurface,
            ),
            label: Text(
              _isAr ? 'صفحات المصحف' : 'Mushaf pages',
              style: TextStyle(
                color: _pageMode ? AppColor.onPrimary : AppColor.onSurface,
              ),
            ),
          ),
          ButtonSegment(
            value: false,
            icon: Icon(
              Icons.list_alt_outlined,
              color: !_pageMode ? AppColor.onPrimary : AppColor.onSurface,
            ),
            label: Text(
              _isAr ? 'آيات' : 'Verses',
              style: TextStyle(
                color: !_pageMode ? AppColor.onPrimary : AppColor.onSurface,
              ),
            ),
          ),
        ],
        selected: {_pageMode},
        onSelectionChanged: (v) {
          setState(() => _pageMode = v.first);
          MushafStore.savePageMode(v.first);
        },
      ),
    );
  }

  List<MushafVerse> _versesOnPage(int page) {
    final all = _allSurahs!;
    final start = kMushafPageStarts[page - 1];
    final end = page < kMushafPageCount ? kMushafPageStarts[page] : null;
    final verses = <MushafVerse>[];
    var surah = start.surah;
    var verse = start.verse;
    while (true) {
      if (end != null && surah == end.surah && verse == end.verse) break;
      verses.add(all[surah - 1][verse - 1]);
      verse++;
      if (verse > surahMeta(surah).verseCount) {
        surah++;
        verse = 1;
        if (surah > kMushafSurahCount) break;
      }
    }
    return verses;
  }

  String _arabicDigits(int n) => '$n'.replaceAllMapped(
    RegExp(r'[0-9]'),
    (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m.group(0)!)],
  );

  Widget _pageView() {
    return PageView.builder(
      controller: _pageController,
      // Mushaf flipping: next page is to the left in Arabic.
      reverse: _isAr,
      itemCount: kMushafPageCount,
      onPageChanged: (i) {
        setState(() => _currentPage = i + 1);
        final start = kMushafPageStarts[i];
        final pos = MushafPosition(start.surah, start.verse);
        _lastRead = pos;
        MushafStore.markRead(pos);
      },
      itemBuilder: (context, i) => _mushafPage(i + 1),
    );
  }

  static const _gold = Color(0xFFC9A227);
  bool get _isCream => _pageStyle == MushafPageStyle.cream;
  Color get _pageBg => switch (_pageStyle) {
    MushafPageStyle.blackGold => Colors.black,
    MushafPageStyle.cream => const Color(0xFFFBF6E9),
    MushafPageStyle.appTheme => AppColor.backgroundColor1,
  };
  Color get _pageText => switch (_pageStyle) {
    MushafPageStyle.blackGold => Colors.white,
    MushafPageStyle.cream => const Color(0xFF1A1A1A),
    MushafPageStyle.appTheme => AppColor.onSurface,
  };
  Color get _pageMuted => switch (_pageStyle) {
    MushafPageStyle.blackGold => Colors.white70,
    MushafPageStyle.cream => const Color(0xFF8A6D3B),
    MushafPageStyle.appTheme => AppColor.onSurfaceVariant,
  };
  Color get _pageAccent => switch (_pageStyle) {
    MushafPageStyle.blackGold => _gold,
    MushafPageStyle.cream => const Color(0xFFB08A3C),
    MushafPageStyle.appTheme => AppColor.primaryColor1,
  };
  Color get _pageBannerBg => switch (_pageStyle) {
    MushafPageStyle.blackGold => const Color(0xFF0A0A0A),
    MushafPageStyle.cream => const Color(0xFFF3EAD2),
    MushafPageStyle.appTheme => AppColor.surfaceContainer,
  };
  Color get _pageBarBg => switch (_pageStyle) {
    MushafPageStyle.blackGold => const Color(0xFF1C1C22),
    MushafPageStyle.cream => const Color(0xFFF5EEDB),
    MushafPageStyle.appTheme => AppColor.surfaceContainerHigh,
  };
  // Was a page//10 hizb formula: it labelled page 604 "hizb 61"
  // (there are 60) and most quarter marks were wrong. Show the
  // real juz (from kMushafJuzStarts) + page instead of inventing
  // hizb boundaries we have no data for.
  String get _pageLabel => _isAr
      ? 'الجزء ${_arabicDigits(_pageJuz)} · ${_arabicDigits(_currentPage)}'
      : 'Juz $_pageJuz · $_currentPage';
  void _setPageStyle(MushafPageStyle style, {bool switchToPages = true}) {
    setState(() {
      _pageStyle = style;
      if (switchToPages) _pageMode = true;
    });
    MushafStore.savePageStyle(style);
    if (switchToPages) MushafStore.savePageMode(true);
  }

  Widget _styleToggle() {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 10.h),
      child: SegmentedButton<MushafPageStyle>(
        showSelectedIcon: false,
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColor.onPrimary
                : AppColor.onSurface,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? AppColor.primaryColor1
                : Colors.transparent,
          ),
          side: WidgetStatePropertyAll(
            BorderSide(color: AppColor.primaryColor1.withValues(alpha: .5)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13, fontFamily: 'IBMPlexSansArabic'),
          ),
        ),
        segments: [
          ButtonSegment(
            value: MushafPageStyle.appTheme,
            icon: const Icon(Icons.palette_outlined),
            label: Text(_isAr ? 'التطبيق' : 'App', maxLines: 1),
          ),
          ButtonSegment(
            value: MushafPageStyle.blackGold,
            icon: const Icon(Icons.nightlight_outlined),
            label: Text(_isAr ? 'أسود ذهبي' : 'Black gold', maxLines: 1),
          ),
          ButtonSegment(
            value: MushafPageStyle.cream,
            icon: const Icon(Icons.auto_stories_outlined),
            label: Text(_isAr ? 'كريمي' : 'Cream', maxLines: 1),
          ),
        ],
        selected: {_pageStyle},
        onSelectionChanged: (v) => _setPageStyle(v.first, switchToPages: false),
      ),
    );
  }

  static const _bismillah = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';
  // At-Tin (95) and Al-Qadr (97) carry a shadda on the ba in the
  // Tanzil text; stripping only the plain form duplicated the
  // bismillah header above verse 1 on those pages.
  static const _bismillahShadda = 'بِّسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ';

  int get _pageJuz {
    final start = kMushafPageStarts[_currentPage - 1];
    return mushafJuzFor(start.surah, start.verse, [
      for (final s in kSurahs) s.verseCount,
    ]);
  }

  int get _pageSurah => kMushafPageStarts[_currentPage - 1].surah;

  Widget _pageTopBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(14.w, 6.h, 14.w, 2.h),
      child: Directionality(
        textDirection: ui.TextDirection.rtl,
        child: Row(
          children: [
            InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    surahMeta(_pageSurah).nameAr,
                    style: TextStyle(
                      color: _pageMuted,
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_left, color: _pageAccent, size: 18),
                ],
              ),
            ),
            const Spacer(),
            IconButton(
              constraints: const BoxConstraints(minWidth: 38, minHeight: 40),
              padding: EdgeInsets.zero,
              tooltip: _isAr ? 'شكل المصحف' : 'Mushaf style',
              icon: Icon(
                switch (_pageStyle) {
                  MushafPageStyle.appTheme => Icons.nightlight_outlined,
                  MushafPageStyle.blackGold => Icons.auto_stories_outlined,
                  MushafPageStyle.cream => Icons.palette_outlined,
                },
                color: _pageAccent,
                size: 20,
              ),
              onPressed: () => _setPageStyle(
                MushafPageStyle.values[(_pageStyle.index + 1) %
                    MushafPageStyle.values.length],
              ),
            ),
            IconButton(
              constraints: const BoxConstraints(minWidth: 38, minHeight: 40),
              padding: EdgeInsets.zero,
              tooltip: _isAr ? 'آيات' : 'Verses',
              icon: Icon(Icons.grid_view_rounded, color: _pageAccent, size: 20),
              onPressed: () {
                setState(() => _pageMode = false);
                MushafStore.savePageMode(false);
              },
            ),
            IconButton(
              constraints: const BoxConstraints(minWidth: 38, minHeight: 40),
              padding: EdgeInsets.zero,
              tooltip: _isAr ? 'التلاوة' : 'Recitation',
              icon: Icon(Icons.menu_book_rounded, color: _pageAccent, size: 22),
              onPressed: _openRecitationSheet,
            ),
            const Spacer(),
            Text(
              _isAr ? 'الجزء ${_arabicDigits(_pageJuz)}' : 'Juz $_pageJuz',
              style: TextStyle(
                color: _pageMuted,
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 15,
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              constraints: const BoxConstraints(minWidth: 38, minHeight: 40),
              padding: EdgeInsets.zero,
              tooltip: _isAr ? 'علامة مرجعية' : 'Bookmark',
              icon: Icon(
                _bookmarks.contains(
                      MushafPosition(
                        _pageSurah,
                        kMushafPageStarts[_currentPage - 1].verse,
                      ),
                    )
                    ? Icons.bookmark
                    : Icons.bookmark_border,
                color: _pageAccent,
                size: 20,
              ),
              onPressed: () => _toggleBookmarkFor(
                _pageSurah,
                kMushafPageStarts[_currentPage - 1].verse,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openRecitationSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _pageBannerBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 24.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MushafRecitationCard(surah: _pageSurah),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pageBottomBar() {
    final compact = MediaQuery.sizeOf(context).width < 350;
    return Padding(
      padding: EdgeInsets.fromLTRB(14.w, 4.h, 14.w, 10.h),
      child: Directionality(
        textDirection: ui.TextDirection.ltr,
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 7.h),
              decoration: BoxDecoration(
                border: Border.all(color: _pageAccent.withValues(alpha: .7)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _isCream ? _pageLabel : _arabicDigits(_currentPage),
                style: TextStyle(
                  color: _pageAccent,
                  fontFamily: 'IBMPlexSansArabic',
                  fontSize: 13,
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
                  decoration: BoxDecoration(
                    color: _pageBarBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Directionality(
                    textDirection: ui.TextDirection.ltr,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 40,
                          ),
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(36, 40),
                          ),
                          tooltip: _isAr ? 'إغلاق' : 'Close',
                          icon: const Icon(
                            Icons.stop_rounded,
                            color: Color(0xFFE57373),
                            size: 20,
                          ),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                        if (!compact)
                          IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 40,
                            ),
                            padding: EdgeInsets.zero,
                            tooltip: 'A-',
                            icon: Icon(
                              Icons.text_decrease,
                              color: _pageMuted,
                              size: 20,
                            ),
                            onPressed: () => _setFontScale(_fontScale - 0.1),
                          ),
                        IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 40,
                          ),
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(36, 40),
                          ),
                          tooltip: _isAr ? 'الصفحة السابقة' : 'Previous page',
                          icon: Icon(
                            _isAr
                                ? Icons.skip_next_rounded
                                : Icons.skip_previous_rounded,
                            color: _pageMuted,
                          ),
                          onPressed: _currentPage > 1
                              ? () => _pageController?.previousPage(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeOut,
                                )
                              : null,
                        ),
                        Material(
                          color: const Color(0xFFF2B705),
                          shape: const CircleBorder(),
                          child: IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 40,
                            ),
                            padding: EdgeInsets.zero,
                            tooltip: _isAr
                                ? 'تشغيل التلاوة'
                                : 'Play recitation',
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.black,
                            ),
                            onPressed: _openRecitationSheet,
                          ),
                        ),
                        IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 40,
                          ),
                          padding: EdgeInsets.zero,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(36, 40),
                          ),
                          tooltip: _isAr ? 'الصفحة التالية' : 'Next page',
                          icon: Icon(
                            _isAr
                                ? Icons.skip_previous_rounded
                                : Icons.skip_next_rounded,
                            color: _pageMuted,
                          ),
                          onPressed: _currentPage < kMushafPageCount
                              ? () => _pageController?.nextPage(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeOut,
                                )
                              : null,
                        ),
                        if (!compact)
                          IconButton(
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 40,
                            ),
                            padding: EdgeInsets.zero,
                            tooltip: 'A+',
                            icon: Icon(
                              Icons.text_increase,
                              color: _pageMuted,
                              size: 20,
                            ),
                            onPressed: () => _setFontScale(_fontScale + 0.1),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _surahBanner(int surah) {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(bottom: 10.h),
      padding: EdgeInsets.symmetric(vertical: 7.h),
      decoration: BoxDecoration(
        color: _pageBannerBg,
        border: Border.all(color: _pageAccent.withValues(alpha: .85)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            right: 8.w,
            child: Icon(Icons.diamond_outlined, color: _pageAccent, size: 18),
          ),
          Positioned(
            left: 8.w,
            child: Icon(Icons.diamond_outlined, color: _pageAccent, size: 18),
          ),
          Text(
            'سُورَةُ ${surahMeta(surah).nameAr}',
            style: TextStyle(
              color: _pageText,
              fontFamily: 'AmiriQuran',
              fontSize: 24,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _mushafPage(int page) {
    final verses = _versesOnPage(page);
    final spans = <InlineSpan>[];
    for (final v in verses) {
      var text = v.text;
      if (v.number == 1) {
        spans.add(WidgetSpan(child: _surahBanner(v.surah)));
        if (v.surah != 1 && v.surah != 9) {
          for (final b in [_bismillah, _bismillahShadda]) {
            if (text.startsWith(b)) text = text.substring(b.length).trim();
          }
          spans.add(
            WidgetSpan(
              child: Padding(
                padding: EdgeInsets.only(bottom: 8.h),
                child: Center(
                  child: Text(
                    _bismillah,
                    style: TextStyle(
                      color: _pageText,
                      fontFamily: 'AmiriQuran',
                      fontSize: 26,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      }
      final isLast =
          _lastRead != null &&
          _lastRead!.surah == v.surah &&
          _lastRead!.verse == v.number;
      final isPlaying = _playingVerse == (v.surah, v.number);
      spans.add(
        TextSpan(
          text: '$text ',
          style: TextStyle(
            fontFamily: 'AmiriQuran',
            fontSize: 23.sp * _fontScale,
            height: 1.9,
            color: _pageText,
            // Playing verse must highlight in page mode too, not
            // only in verse-card mode.
            backgroundColor: isPlaying
                ? _pageAccent.withValues(alpha: 0.38)
                : isLast
                ? _gold.withValues(alpha: 0.22)
                : null,
          ),
          recognizer: _recognizers.putIfAbsent(
            (v.surah, v.number),
            () =>
                LongPressGestureRecognizer()
                  ..onLongPress = () => _verseSheet(v.surah, v.number),
          ),
        ),
      );
      spans.add(
        TextSpan(
          text: ' \u06DD${_arabicDigits(v.number)} ',
          style: TextStyle(
            color: _pageAccent,
            fontFamily: 'AmiriQuran',
            fontSize: 20.sp * _fontScale,
            height: 1.9,
          ),
        ),
      );
      spans.add(const TextSpan(text: ' '));
    }
    return Container(
      color: _pageBg,
      padding: EdgeInsets.fromLTRB(14.w, 4.h, 14.w, 4.h),
      child: SingleChildScrollView(
        child: Text.rich(
          TextSpan(children: spans),
          textDirection: ui.TextDirection.rtl,
          textAlign: TextAlign.justify,
        ),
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
        highlighted: isLast || _playingVerse == (widget.surah, verse.number),
        child: Semantics(
          button: true,
          label:
              '${_meta.name(_isAr)} · '
              '${'mushaf_verse'.tr(namedArgs: {'number': '${verse.number}'})}'
              '${isLast ? ' · ${'mushaf_last_read'.tr()}' : ''}',
          child: InkWell(
            // Tap marks the verse as last-read.
            onTap: () => _markRead(verse.number),
            onLongPress: () => _verseSheet(widget.surah, verse.number),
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
                        minWidth: 40,
                        minHeight: 40,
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
                    fontFamily: 'AmiriQuran',
                    fontSize: 24.sp * _fontScale,
                    height: 1.9,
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

}
