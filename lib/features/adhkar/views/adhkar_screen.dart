import 'package:easy_localization/easy_localization.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../data/adhkar_repository.dart';
import '../models/adhkar_models.dart';
import 'adhkar_chapter_screen.dart';

/// Adhkar home: morning/evening quick access, search, favorites,
/// topical categories (dataset tags) and all 132 chapters.
/// Content is the bundled OpenDua v0.0.5 dataset — fully offline.
class AdhkarScreen extends StatefulWidget {
  const AdhkarScreen({super.key, this.dataset, this.repository, this.now});

  /// Test seams: inject a parsed dataset or a repository.
  final AdhkarDataset? dataset;
  final AdhkarRepository? repository;

  /// Clock seam for the time-aware morning/evening hero.
  final DateTime? now;

  @override
  State<AdhkarScreen> createState() => _AdhkarScreenState();
}

class _AdhkarScreenState extends State<AdhkarScreen> {
  AdhkarDataset? _dataset;
  bool _loadFailed = false;
  String _query = '';
  bool _favoritesOnly = false;
  Set<String> _favorites = {};
  final _searchController = TextEditingController();

  bool get _isAr => context.locale.languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _dataset = widget.dataset;
    if (_dataset == null) {
      (widget.repository ?? AdhkarRepository())
          .load()
          .then((dataset) {
            if (mounted) setState(() => _dataset = dataset);
          })
          .catchError((_) {
            if (mounted) setState(() => _loadFailed = true);
          });
    }
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
    final ids = await AdhkarPreferences.loadFavorites();
    if (mounted) setState(() => _favorites = ids);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openChapter(
    AdhkarChapter chapter, {
    String? variationId,
    String? highlightEntryId,
  }) {
    final dataset = _dataset!;
    Navigator.of(context)
        .push(
          AppPageRoute<void>(
            builder: (_) => AdhkarChapterScreen(
              dataset: dataset,
              title: chapter.title(_isAr),
              entries: dataset.entriesOfChapter(chapter.id),
              preferredVariationId: variationId,
              highlightEntryId: highlightEntryId,
            ),
          ),
        )
        .then((_) => _loadFavorites());
  }

  void _openEntries(String title, List<AdhkarEntry> entries) {
    final dataset = _dataset!;
    Navigator.of(context)
        .push(
          AppPageRoute<void>(
            builder: (_) => AdhkarChapterScreen(
              dataset: dataset,
              title: title,
              entries: entries,
            ),
          ),
        )
        .then((_) => _loadFavorites());
  }

  void _openEntry(AdhkarEntry entry) {
    final dataset = _dataset!;
    _openChapter(
      dataset.chapterById(entry.chapterId),
      highlightEntryId: entry.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: Text('adhkar'.tr(), style: AppStyle.semiBold18),
        backgroundColor: AppColor.surfaceDim,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new,
            color: AppColor.primaryColor1,
            size: 20.sp,
          ),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loadFailed) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(24.w),
          child: Text(
            'adhkar_load_error'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular16,
          ),
        ),
      );
    }
    final dataset = _dataset;
    if (dataset == null) {
      return Center(
        child: CircularProgressIndicator(color: AppColor.primaryColor1),
      );
    }
    final searching = _query.trim().isNotEmpty;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 0),
              sliver: SliverList.list(
                children: [
                  _timeHero(dataset),
                  SizedBox(height: 12.h),
                  Text(
                    'adhkar_subtitle'.tr(),
                    style: AppStyle.regular14.copyWith(height: 1.5),
                  ),
                  SizedBox(height: 14.h),
                  _quickAccessRow(dataset),
                  SizedBox(height: 12.h),
                  _collectionsRow(dataset),
                  SizedBox(height: 14.h),
                  _searchField(),
                  SizedBox(height: 10.h),
                  _favoritesChip(),
                  SizedBox(height: 16.h),
                ],
              ),
            ),
            if (_favoritesOnly)
              _favoritesSliver(dataset)
            else if (searching)
              _searchSliver(dataset)
            else ...[
              _sectionTitle('adhkar_categories'.tr()),
              _tagsSliver(dataset),
              _sectionTitle('adhkar_all_chapters'.tr()),
              _chaptersSliver(dataset),
            ],
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                scrollBottomPadding(context),
              ),
              sliver: SliverToBoxAdapter(child: AdhkarAttributionFooter()),
            ),
          ],
        ),
      ),
    );
  }

  /// Hero for the wording that fits the clock right now:
  /// «أصبحنا وأصبح الملك لله» by day, «أمسينا وأمسى الملك
  /// لله» at night (Ahmed 2027-01-02).
  Widget _timeHero(AdhkarDataset dataset) {
    final current = adhkarTimeVariationId(widget.now ?? DateTime.now());
    final morning = current == 'morning';
    final chapter = dataset.chapterById(kMorningEveningChapterId);
    return Semantics(
      button: true,
      label: morning ? 'adhkar_morning'.tr() : 'adhkar_evening'.tr(),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24.r),
        child: InkWell(
          onTap: () => _openChapter(chapter, variationId: current),
          borderRadius: BorderRadius.circular(24.r),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24.r),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: AppColor.isDark
                    ? const [Color(0xFF16294E), Color(0xFF0A1730)]
                    : const [Color(0xFFFFF6DE), Color(0xFFF1E2BC)],
              ),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.55),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.all(20.w),
              child: Row(
                children: [
                  Container(
                    width: 56.w,
                    height: 56.w,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColor.isDark
                          ? const Color(0xFFD9B36A).withValues(alpha: 0.16)
                          : Colors.white.withValues(alpha: 0.72),
                      border: Border.all(
                        color: AppColor.primaryColor1.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Icon(
                      morning
                          ? Icons.wb_sunny_outlined
                          : Icons.nightlight_outlined,
                      color: AppColor.isDark
                          ? const Color(0xFFF0D9A0)
                          : const Color(0xFF7A5C14),
                      size: 30.sp,
                    ),
                  ),
                  SizedBox(width: 14.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          morning
                              ? 'adhkar_morning'.tr()
                              : 'adhkar_evening'.tr(),
                          style: AppStyle.bold18.copyWith(
                            color: AppColor.isDark
                                ? const Color(0xFFF0D9A0)
                                : const Color(0xFF7A5C14),
                          ),
                        ),
                        SizedBox(height: 4.h),
                        Text(
                          morning
                              ? 'adhkar_phrase_morning'.tr()
                              : 'adhkar_phrase_evening'.tr(),
                          style: AppStyle.semiBold16.copyWith(
                            color: AppColor.isDark
                                ? Colors.white
                                : const Color(0xFF162033),
                            height: 1.6,
                          ),
                        ),
                        SizedBox(height: 8.h),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 5.h,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD9B36A),
                            borderRadius: BorderRadius.circular(999.r),
                          ),
                          child: Text(
                            'adhkar_start_now'.tr(),
                            style: AppStyle.semiBold14.copyWith(
                              color: const Color(0xFF2A2000),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickAccessRow(AdhkarDataset dataset) {
    final chapter = dataset.chapterById(kMorningEveningChapterId);
    // Time-aware: highlight whichever wording fits now.
    final current = adhkarTimeVariationId(widget.now ?? DateTime.now());
    return Row(
      children: [
        Expanded(
          child: _QuickCard(
            icon: Icons.wb_sunny_outlined,
            label: 'adhkar_morning'.tr(),
            highlighted: current == 'morning',
            onTap: () => _openChapter(chapter, variationId: 'morning'),
          ),
        ),
        SizedBox(width: 12.w),
        Expanded(
          child: _QuickCard(
            icon: Icons.nightlight_outlined,
            label: 'adhkar_evening'.tr(),
            highlighted: current == 'evening',
            onTap: () => _openChapter(chapter, variationId: 'evening'),
          ),
        ),
      ],
    );
  }

  Widget _collectionsRow(AdhkarDataset dataset) {
    return Row(
      children: [
        Expanded(
          child: _QuickCard(
            icon: Icons.favorite_outline,
            label: 'adhkar_loved_ones'.tr(),
            onTap: () => _openEntries(
              'adhkar_loved_ones'.tr(),
              entriesOfChapters(dataset, kLovedOnesChapterIds),
            ),
          ),
        ),
        SizedBox(width: 12.w),
        Expanded(
          child: _QuickCard(
            iconWidget: BabyAdhkarIcon(
              color: AppColor.primaryColor1,
              size: 30.sp,
            ),
            label: 'adhkar_kids'.tr(),
            onTap: () => _openEntries(
              'adhkar_kids'.tr(),
              entriesOfChapters(dataset, kKidsChapterIds),
            ),
          ),
        ),
      ],
    );
  }

  Widget _searchField() {
    return Semantics(
      textField: true,
      label: 'adhkar_search_hint'.tr(),
      child: TextField(
        controller: _searchController,
        onChanged: (value) => setState(() => _query = value),
        style: AppStyle.regular16,
        decoration: InputDecoration(
          hintText: 'adhkar_search_hint'.tr(),
          hintStyle: AppStyle.regular14,
          prefixIcon: Icon(Icons.search, color: AppColor.primaryColor1),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
          filled: true,
          fillColor: AppColor.surfaceContainer,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14.r),
            borderSide: BorderSide.none,
          ),
          contentPadding: EdgeInsets.symmetric(
            horizontal: 16.w,
            vertical: 14.h,
          ),
        ),
      ),
    );
  }

  Widget _favoritesChip() {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        button: true,
        selected: _favoritesOnly,
        label: 'adhkar_favorites'.tr(),
        child: Material(
          color: _favoritesOnly
              ? AppColor.primaryColor1
              : AppColor.surfaceContainer,
          borderRadius: BorderRadius.circular(24.r),
          child: InkWell(
            onTap: () => setState(() => _favoritesOnly = !_favoritesOnly),
            borderRadius: BorderRadius.circular(24.r),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _favoritesOnly ? Icons.favorite : Icons.favorite_border,
                    size: 18.sp,
                    color: _favoritesOnly
                        ? AppColor.onPrimary
                        : AppColor.primaryColor1,
                  ),
                  SizedBox(width: 6.w),
                  Text(
                    '${'adhkar_favorites'.tr()} (${_favorites.length})',
                    style: AppStyle.medium14.copyWith(
                      color: _favoritesOnly
                          ? AppColor.onPrimary
                          : AppColor.onSurface,
                      fontWeight: _favoritesOnly ? FontWeight.w700 : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 10.h),
      sliver: SliverToBoxAdapter(
        child: Text(
          title,
          style: AppStyle.bold18.copyWith(color: AppColor.primaryColor1),
        ),
      ),
    );
  }

  Widget _tagsSliver(AdhkarDataset dataset, [List<AdhkarTag>? tags]) {
    final shownTags = tags ?? dataset.tags;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.crossAxisExtent >= 640 ? 3 : 2;
          // Card contents scale with ScreenUtil (.w/.sp), so the
          // fixed extent must scale with width too or tablets
          // overflow.
          final textScale = MediaQuery.textScalerOf(
            context,
          ).scale(1).clamp(1.0, 1.6);
          final extent = (160 * constraints.crossAxisExtent / 390 * textScale)
              .clamp(152.0, 420.0);
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: extent,
            ),
            itemCount: shownTags.length,
            itemBuilder: (context, index) {
              final tag = shownTags[index];
              return _CategoryCard(
                tag: tag,
                isAr: _isAr,
                onTap: () => _openEntries(
                  tag.title(_isAr),
                  dataset.entriesWithTag(tag.id),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _chaptersSliver(AdhkarDataset dataset) {
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.crossAxisExtent >= 640 ? 2 : 1;
          if (columns == 1) {
            return SliverList.builder(
              itemCount: dataset.chapters.length,
              itemBuilder: (context, index) => Padding(
                padding: EdgeInsets.only(bottom: 10.h),
                child: _ChapterTile(
                  chapter: dataset.chapters[index],
                  isAr: _isAr,
                  onTap: () => _openChapter(dataset.chapters[index]),
                ),
              ),
            );
          }
          return SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 84,
            ),
            itemCount: dataset.chapters.length,
            itemBuilder: (context, index) => _ChapterTile(
              chapter: dataset.chapters[index],
              isAr: _isAr,
              onTap: () => _openChapter(dataset.chapters[index]),
            ),
          );
        },
      ),
    );
  }

  Widget _searchSliver(AdhkarDataset dataset) {
    final categories = searchAdhkarCategories(dataset, _query);
    final chapters = searchAdhkarChapters(dataset, _query);
    final entries = searchAdhkar(dataset, _query);
    if (categories.isEmpty && chapters.isEmpty && entries.isEmpty) {
      return SliverPadding(
        padding: EdgeInsets.all(24.w),
        sliver: SliverToBoxAdapter(
          child: Text(
            'adhkar_no_results'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular16,
          ),
        ),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        if (categories.isNotEmpty) ...[
          _sectionTitle('adhkar_categories'.tr()),
          _tagsSliver(dataset, categories),
          if (chapters.isNotEmpty || entries.isNotEmpty)
            _sectionTitle('adhkar_all_chapters'.tr()),
        ],
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: 16.w),
          sliver: SliverList.list(
            children: [
              for (final chapter in chapters)
                Padding(
                  padding: EdgeInsets.only(bottom: 10.h),
                  child: _ChapterTile(
                    chapter: chapter,
                    isAr: _isAr,
                    onTap: () => _openChapter(chapter),
                  ),
                ),
              for (final entry in entries)
                Padding(
                  padding: EdgeInsets.only(bottom: 10.h),
                  child: _EntryTile(
                    entry: entry,
                    chapterTitle: dataset
                        .chapterById(entry.chapterId)
                        .title(_isAr),
                    onTap: () => _openEntry(entry),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _favoritesSliver(AdhkarDataset dataset) {
    final entries = dataset.entries
        .where((entry) => _favorites.contains(entry.id))
        .toList();
    if (entries.isEmpty) {
      return SliverPadding(
        padding: EdgeInsets.all(24.w),
        sliver: SliverToBoxAdapter(
          child: Text(
            'adhkar_no_favorites'.tr(),
            textAlign: TextAlign.center,
            style: AppStyle.regular16.copyWith(height: 1.6),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      sliver: SliverList.list(
        children: [
          for (final entry in entries)
            Padding(
              padding: EdgeInsets.only(bottom: 10.h),
              child: _EntryTile(
                entry: entry,
                chapterTitle: dataset.chapterById(entry.chapterId).title(_isAr),
                onTap: () => _openEntry(entry),
              ),
            ),
        ],
      ),
    );
  }
}

/// Icon per dataset category id; unknown categories fall back to
/// a generic remembrance icon so new tags never break the grid.
IconData _categoryIcon(String tagId) => switch (tagId) {
  'morning-and-evening' => Icons.wb_twilight_outlined,
  'sleep-and-waking' => Icons.bedtime_outlined,
  'prayer-and-the-masjid' => Icons.mosque_outlined,
  'wudu-and-purification' => Icons.water_drop_outlined,
  'food-and-drink' => Icons.restaurant_outlined,
  'fasting' => Icons.nightlight_outlined,
  'home-and-family' => Icons.home_outlined,
  'travel' => Icons.flight_takeoff_outlined,
  'hajj-and-umrah' => Icons.travel_explore_outlined,
  'weather-and-nature' => Icons.cloud_outlined,
  'distress-and-anxiety' => Icons.favorite_outline,
  'illness-and-healing' => Icons.healing_outlined,
  'protection-and-refuge' => Icons.shield_outlined,
  'forgiveness-and-repentance' => Icons.volunteer_activism_outlined,
  'provision-and-debt' => Icons.savings_outlined,
  'knowledge-and-guidance' => Icons.menu_book_outlined,
  'gatherings-and-greetings' => Icons.groups_outlined,
  'death-and-the-deceased' => Icons.eco_outlined,
  'dhikr-and-praise' => Icons.auto_awesome_outlined,
  _ => Icons.favorite_outline,
};

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.tag,
    required this.isAr,
    required this.onTap,
  });

  final AdhkarTag tag;
  final bool isAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tag.title(isAr),
      child: Material(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(16.r),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16.r),
          child: Container(
            padding: EdgeInsets.all(14.w),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 40.w,
                  height: 40.w,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColor.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _categoryIcon(tag.id),
                    color: AppColor.primaryColor1,
                    size: 22.sp,
                  ),
                ),
                SizedBox(height: 8.h),
                Text(
                  tag.title(isAr),
                  style: AppStyle.semiBold16,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'adhkar_entries_count'.tr(
                    namedArgs: {'count': '${tag.entryCount}'},
                  ),
                  style: AppStyle.regular12,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Original baby pictogram drawn for Masjedy (head, outstretched
/// arms, diaper gap and bent legs) — no third-party artwork.
class BabyAdhkarIcon extends StatelessWidget {
  const BabyAdhkarIcon({super.key, required this.color, this.size = 28});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _BabyAdhkarPainter(color)),
    );
  }
}

class _BabyAdhkarPainter extends CustomPainter {
  const _BabyAdhkarPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    Offset p(double x, double y) => Offset(x * w, y * h);
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Head.
    canvas.drawCircle(p(0.5, 0.17), 0.155 * w, fill);

    // Torso with arms reaching out and slightly down.
    final torso = Path()
      ..moveTo(0.30 * w, 0.37 * h)
      ..lineTo(0.70 * w, 0.37 * h)
      ..quadraticBezierTo(0.78 * w, 0.37 * h, 0.85 * w, 0.45 * h)
      ..lineTo(0.94 * w, 0.54 * h)
      ..quadraticBezierTo(0.97 * w, 0.60 * h, 0.92 * w, 0.63 * h)
      ..quadraticBezierTo(0.87 * w, 0.66 * h, 0.80 * w, 0.60 * h)
      ..lineTo(0.69 * w, 0.52 * h)
      ..lineTo(0.69 * w, 0.68 * h)
      ..lineTo(0.31 * w, 0.68 * h)
      ..lineTo(0.31 * w, 0.52 * h)
      ..lineTo(0.20 * w, 0.60 * h)
      ..quadraticBezierTo(0.13 * w, 0.66 * h, 0.08 * w, 0.63 * h)
      ..quadraticBezierTo(0.03 * w, 0.60 * h, 0.06 * w, 0.54 * h)
      ..lineTo(0.15 * w, 0.45 * h)
      ..quadraticBezierTo(0.22 * w, 0.37 * h, 0.30 * w, 0.37 * h)
      ..close();
    canvas.drawPath(torso, fill);

    // Bent legs below the diaper gap, as thick rounded strokes.
    final leg = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.155 * w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(
      Path()
        ..moveTo(0.39 * w, 0.76 * h)
        ..lineTo(0.27 * w, 0.88 * h)
        ..lineTo(0.39 * w, 0.96 * h),
      leg,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0.61 * w, 0.76 * h)
        ..lineTo(0.73 * w, 0.88 * h)
        ..lineTo(0.61 * w, 0.96 * h),
      leg,
    );
  }

  @override
  bool shouldRepaint(_BabyAdhkarPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _QuickCard extends StatelessWidget {
  const _QuickCard({
    this.icon,
    this.iconWidget,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;

  /// The wording that fits the current time (morning/evening).
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(16.r),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16.r),
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: EdgeInsets.all(16.w),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(
                  alpha: highlighted ? 0.9 : 0.35,
                ),
                width: highlighted ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: [
                iconWidget ??
                    Icon(icon, color: AppColor.primaryColor1, size: 28.sp),
                SizedBox(width: 10.w),
                Expanded(child: Text(label, style: AppStyle.semiBold16)),
                if (highlighted)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 8.w,
                      vertical: 3.h,
                    ),
                    decoration: BoxDecoration(
                      color: AppColor.primaryContainer.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(999.r),
                    ),
                    child: Text(
                      'adhkar_now'.tr(),
                      style: AppStyle.medium12.copyWith(
                        color: AppColor.badgeGold,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({
    required this.chapter,
    required this.isAr,
    required this.onTap,
  });

  final AdhkarChapter chapter;
  final bool isAr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: chapter.title(isAr),
      child: Material(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(14.r),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14.r),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
            child: Row(
              children: [
                Container(
                  width: 40.w,
                  height: 40.w,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColor.surfaceContainerHigh,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${chapter.number}',
                    style: AppStyle.semiBold14.copyWith(
                      color: AppColor.primaryColor1,
                    ),
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        chapter.title(isAr),
                        style: AppStyle.medium16,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        chapter.entryCount == 1
                            ? 'adhkar_entry_count_one'.tr()
                            : 'adhkar_entries_count'.tr(
                                namedArgs: {'count': '${chapter.entryCount}'},
                              ),
                        style: AppStyle.regular12,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: AppColor.textSecondary,
                  size: 20.sp,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.chapterTitle,
    required this.onTap,
  });

  final AdhkarEntry entry;
  final String chapterTitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: chapterTitle,
      child: Material(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(14.r),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14.r),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '$chapterTitle · ${entry.number}',
                  style: AppStyle.regular12.copyWith(
                    color: AppColor.secondaryColor,
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  entry.previewArabic,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppStyle.regular16.copyWith(height: 1.7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
