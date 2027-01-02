import 'dart:ui' as ui;
import 'package:mosques_app/core/motion/app_motion.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:mosques_app/core/widgets/tablet_width.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../seasonal/views/seasonal_widgets.dart';
import '../../../core/routing/routes.dart';
import '../mushaf_repository.dart';
import 'mushaf_reader_screen.dart';

/// Mushaf home (Phase 6): continue-reading, khatmah progress,
/// bookmarks, and the searchable list of all 114 surahs.
/// Fully offline (bundled Tanzil Uthmani text, CC BY 3.0).
class MushafScreen extends StatefulWidget {
  const MushafScreen({
    super.key,
    this.initialLastRead,
    this.initialBookmarks,
    this.initialKhatmahFurthest,
    this.initialKhatmahCompleted,
  });

  /// Test seams; null = load from [MushafStore].
  final MushafPosition? initialLastRead;
  final List<MushafPosition>? initialBookmarks;
  final int? initialKhatmahFurthest;
  final int? initialKhatmahCompleted;

  @override
  State<MushafScreen> createState() => _MushafScreenState();
}

class _MushafScreenState extends State<MushafScreen> {
  String _query = '';
  MushafPosition? _lastRead;
  List<MushafPosition> _bookmarks = const [];
  int _khatmahFurthest = 0;
  int _khatmahCompleted = 0;

  bool get _isAr => context.locale.languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _lastRead = widget.initialLastRead;
    _bookmarks = widget.initialBookmarks ?? const [];
    _khatmahFurthest = widget.initialKhatmahFurthest ?? 0;
    _khatmahCompleted = widget.initialKhatmahCompleted ?? 0;
    if (widget.initialLastRead == null &&
        widget.initialBookmarks == null &&
        widget.initialKhatmahFurthest == null) {
      _reload();
    }
  }

  Future<void> _reload() async {
    final last = await MushafStore.loadLastRead();
    final bookmarks = await MushafStore.loadBookmarks();
    final furthest = await MushafStore.loadKhatmahFurthest();
    final completed = await MushafStore.loadKhatmahCompleted();
    if (!mounted) return;
    setState(() {
      _lastRead = last;
      _bookmarks = bookmarks;
      _khatmahFurthest = furthest;
      _khatmahCompleted = completed;
    });
  }

  Future<void> _openReader(int surah, {int? verse}) async {
    await Navigator.of(context).push(
      AppPageRoute<void>(
        builder: (_) => MushafReaderScreen(surah: surah, initialVerse: verse),
      ),
    );
    // Reading state may have changed in the reader.
    await _reload();
  }

  String _positionLabel(MushafPosition pos) =>
      '${surahMeta(pos.surah).name(_isAr)} · '
      '${'mushaf_verse'.tr(namedArgs: {'number': '${pos.verse}'})}';

  @override
  Widget build(BuildContext context) {
    final results = searchSurahs(_query);
    return SeasonalScaffold(
      title: 'mushaf'.tr(),
      body: TabletWidth(
        maxWidth: 840,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16.w,
            12.h,
            16.w,
            scrollBottomPadding(context),
          ),
          children: [
            _headerCard(),
            SizedBox(height: 12.h),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(
                context,
                rootNavigator: true,
              ).pushNamed(Routes.recitations),
              icon: const Icon(Icons.headphones_outlined),
              label: Text(_isAr ? 'التلاوات الصوتية' : 'Audio recitations'),
            ),
            SizedBox(height: 12.h),
            _searchField(),
            SizedBox(height: 12.h),
            if (results.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 24.h),
                child: Text(
                  'mushaf_no_results'.tr(),
                  textAlign: TextAlign.center,
                  style: AppStyle.regular16,
                ),
              )
            else
              for (final surah in results) _surahRow(surah),
          ],
        ),
      ),
    );
  }

  Widget _headerCard() {
    final percent = (_khatmahFurthest / kMushafVerseCount * 100).floor();
    return SeasonalCard(
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('mushaf'.tr(), style: AppStyle.bold20),
          SizedBox(height: 4.h),
          Text('mushaf_subtitle'.tr(), style: AppStyle.regular14),
          if (_lastRead != null) ...[
            SizedBox(height: 12.h),
            Semantics(
              button: true,
              label: '${'mushaf_continue'.tr()} ${_positionLabel(_lastRead!)}',
              child: OutlinedButton.icon(
                onPressed: () =>
                    _openReader(_lastRead!.surah, verse: _lastRead!.verse),
                icon: const Icon(Icons.bookmark_outline),
                label: Text(
                  '${'mushaf_continue'.tr()} · ${_positionLabel(_lastRead!)}',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColor.primaryColor1,
                  side: BorderSide(color: AppColor.primaryColor1),
                ),
              ),
            ),
          ],
          SizedBox(height: 14.h),
          Row(
            children: [
              Expanded(
                child: Text('mushaf_khatmah'.tr(), style: AppStyle.semiBold16),
              ),
              Text(
                'mushaf_khatmah_progress'.tr(
                  namedArgs: {
                    'percent': '$percent',
                    'done': '$_khatmahFurthest',
                    'total': '$kMushafVerseCount',
                  },
                ),
                style: AppStyle.regular14,
              ),
            ],
          ),
          SizedBox(height: 8.h),
          Semantics(
            label: 'mushaf_khatmah_semantics'.tr(
              namedArgs: {'percent': '$percent'},
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999.r),
              child: LinearProgressIndicator(
                value: _khatmahFurthest / kMushafVerseCount,
                minHeight: 8.h,
                backgroundColor: AppColor.primaryContainer.withValues(
                  alpha: 0.25,
                ),
                valueColor: AlwaysStoppedAnimation(AppColor.primaryColor1),
              ),
            ),
          ),
          if (_khatmahCompleted > 0) ...[
            SizedBox(height: 8.h),
            Text(
              'mushaf_khatmah_completed'.tr(
                namedArgs: {'count': '$_khatmahCompleted'},
              ),
              style: AppStyle.regular14,
            ),
          ],
          if (_khatmahFurthest > 0) ...[
            SizedBox(height: 8.h),
            TextButton.icon(
              onPressed: () async {
                await MushafStore.startNewKhatmah();
                await _reload();
              },
              icon: const Icon(Icons.restart_alt),
              label: Text('mushaf_khatmah_new'.tr()),
              style: TextButton.styleFrom(
                foregroundColor: AppColor.primaryColor1,
              ),
            ),
          ],
          if (_bookmarks.isNotEmpty) ...[
            SizedBox(height: 10.h),
            Text('mushaf_bookmarks'.tr(), style: AppStyle.semiBold16),
            SizedBox(height: 8.h),
            Wrap(
              spacing: 8.w,
              runSpacing: 8.h,
              children: [
                for (final pos in _bookmarks)
                  Semantics(
                    button: true,
                    label: '${'mushaf_bookmark'.tr()} ${_positionLabel(pos)}',
                    child: ActionChip(
                      avatar: Icon(
                        Icons.bookmark,
                        size: 16,
                        color: AppColor.primaryColor1,
                      ),
                      label: Text(_positionLabel(pos)),
                      onPressed: () => _openReader(pos.surah, verse: pos.verse),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _searchField() {
    return Semantics(
      textField: true,
      label: 'mushaf_search_hint'.tr(),
      child: TextField(
        onChanged: (v) => setState(() => _query = v),
        style: AppStyle.regular16,
        decoration: InputDecoration(
          hintText: 'mushaf_search_hint'.tr(),
          hintStyle: AppStyle.regular14,
          prefixIcon: Icon(Icons.search, color: AppColor.primaryColor1),
          filled: true,
          fillColor: AppColor.surfaceContainer,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16.r),
            borderSide: BorderSide(
              color: AppColor.outlineVariant.withValues(alpha: 0.15),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16.r),
            borderSide: BorderSide(
              color: AppColor.outlineVariant.withValues(alpha: 0.15),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16.r),
            borderSide: BorderSide(color: AppColor.primaryColor1),
          ),
        ),
      ),
    );
  }

  Widget _surahRow(SurahMeta surah) {
    final revelation = surah.isMakki
        ? 'mushaf_makki'.tr()
        : 'mushaf_madani'.tr();
    final verses = 'mushaf_verses_count'.tr(
      namedArgs: {'count': '${surah.verseCount}'},
    );
    return Padding(
      padding: EdgeInsets.only(bottom: 10.h),
      child: SeasonalCard(
        child: Semantics(
          button: true,
          label:
              '${'mushaf_surah'.tr(namedArgs: {'number': '${surah.number}'})} '
              '${surah.name(_isAr)}, $verses, $revelation',
          child: InkWell(
            onTap: () => _openReader(surah.number),
            child: Row(
              children: [
                Container(
                  width: 44.w,
                  height: 44.w,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColor.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Text(
                    '${surah.number}',
                    style: AppStyle.semiBold14.copyWith(
                      color: AppColor.badgeGold,
                    ),
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isAr ? surah.nameAr : surah.nameEn,
                        textDirection: _isAr
                            ? ui.TextDirection.rtl
                            : ui.TextDirection.ltr,
                        style: AppStyle.medium16,
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        '\u2066${_isAr ? surah.nameEn : surah.nameAr}\u2069 · '
                        '$verses · $revelation',
                        style: AppStyle.regular14,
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
