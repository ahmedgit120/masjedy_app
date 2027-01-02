import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../data/adhkar_repository.dart';
import '../models/adhkar_models.dart';

/// Entries of one chapter (or an explicit entry list, e.g. a tag or
/// favorites), with per-entry repetition counter, favorite toggle,
/// transliteration/translation toggles and the OpenDua attribution
/// footer. Fully offline.
class AdhkarChapterScreen extends StatefulWidget {
  const AdhkarChapterScreen({
    super.key,
    required this.dataset,
    required this.title,
    required this.entries,
    this.preferredVariationId,
    this.highlightEntryId,
    this.initialFavorites,
    this.nowOverride,
  });

  final AdhkarDataset dataset;
  final String title;
  final List<AdhkarEntry> entries;

  /// e.g. 'morning' / 'evening' for the morning-evening chapter.
  final String? preferredVariationId;
  final String? highlightEntryId;

  /// Test seam / already-loaded favorites; loaded from prefs if null.
  final Set<String>? initialFavorites;

  /// Test seam for the time-aware morning/evening wording.
  final DateTime? nowOverride;

  @override
  State<AdhkarChapterScreen> createState() => _AdhkarChapterScreenState();
}

class _AdhkarChapterScreenState extends State<AdhkarChapterScreen> {
  Set<String> _favorites = {};
  bool? _showTransliteration;
  bool? _showTranslation;

  /// Load-toggle race guards: favorite toggles made before the
  /// stored set arrives are queued and merged onto it (a late
  /// load must not overwrite them, nor their save clobber the
  /// stored favorites); display toggles the user already touched
  /// are not overwritten by the late preference load.
  bool _favoritesLoaded = false;
  final _pendingFavoriteToggles = <String>[];
  bool _transliterationTouched = false;
  bool _translationTouched = false;
  final _entryKeys = <String, GlobalKey>{};

  bool get _isAr => context.locale.languageCode == 'ar';
  bool get _transliteration => _showTransliteration ?? !_isAr;
  bool get _translation => _showTranslation ?? !_isAr;

  @override
  void initState() {
    super.initState();
    _favorites = {...?widget.initialFavorites};
    if (widget.initialFavorites == null) {
      AdhkarPreferences.loadFavorites().then((ids) {
        if (!mounted) return;
        final merged = {...ids};
        for (final id in _pendingFavoriteToggles) {
          if (!merged.remove(id)) merged.add(id);
        }
        final hadPending = _pendingFavoriteToggles.isNotEmpty;
        _pendingFavoriteToggles.clear();
        setState(() {
          _favorites = merged;
          _favoritesLoaded = true;
        });
        if (hadPending) AdhkarPreferences.saveFavorites(_favorites);
      });
    } else {
      _favoritesLoaded = true;
    }
    AdhkarPreferences.loadBool(AdhkarPreferences.kShowTransliterationKey).then((
      value,
    ) {
      if (mounted && value != null && !_transliterationTouched) {
        setState(() => _showTransliteration = value);
      }
    });
    AdhkarPreferences.loadBool(AdhkarPreferences.kShowTranslationKey).then((
      value,
    ) {
      if (mounted && value != null && !_translationTouched) {
        setState(() => _showTranslation = value);
      }
    });
    final highlight = widget.highlightEntryId;
    if (highlight != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final keyContext = _entryKeys[highlight]?.currentContext;
        if (keyContext != null) {
          Scrollable.ensureVisible(
            keyContext,
            duration: const Duration(milliseconds: 350),
            alignment: 0.05,
          );
        }
      });
    }
  }

  Future<void> _toggleFavorite(AdhkarEntry entry) async {
    setState(() {
      if (!_favorites.remove(entry.id)) _favorites.add(entry.id);
    });
    if (!_favoritesLoaded) {
      // Queue only: saving the partial set now would clobber
      // stored favorites; merged + saved when the load lands.
      _pendingFavoriteToggles.add(entry.id);
      return;
    }
    await AdhkarPreferences.saveFavorites(_favorites);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: Text(
          widget.title,
          style: AppStyle.semiBold18.copyWith(fontSize: 16.sp),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              16.w,
              8.h,
              16.w,
              scrollBottomPadding(context),
            ),
            itemCount: widget.entries.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) return _togglesRow();
              if (index == widget.entries.length + 1) {
                return const AdhkarAttributionFooter();
              }
              final entry = widget.entries[index - 1];
              return StaggeredAppear(
                index: index - 1,
                child: Padding(
                  key: _entryKeys.putIfAbsent(entry.id, GlobalKey.new),
                  padding: EdgeInsets.only(bottom: 14.h),
                  child: AdhkarEntryCard(
                    entry: entry,
                    chapterTitle: widget.dataset
                        .chapterById(entry.chapterId)
                        .title(_isAr),
                    isAr: _isAr,
                    showTransliteration: _transliteration,
                    showTranslation: _translation,
                    preferredVariationId: widget.preferredVariationId,
                    nowOverride: widget.nowOverride,
                    isFavorite: _favorites.contains(entry.id),
                    onToggleFavorite: () => _toggleFavorite(entry),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _togglesRow() {
    return Container(
      margin: EdgeInsets.only(bottom: 14.h),
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppColor.surfaceContainerHigh, AppColor.surfaceContainer],
        ),
        borderRadius: BorderRadius.circular(18.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.w),
                decoration: BoxDecoration(
                  color: AppColor.primaryColor1.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.auto_stories_outlined,
                  color: AppColor.primaryColor1,
                  size: 20.sp,
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  widget.title,
                  style: AppStyle.semiBold16,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
                decoration: BoxDecoration(
                  color: AppColor.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(999.r),
                ),
                child: Text(
                  'adhkar_entries_count'.tr(
                    namedArgs: {'count': '${widget.entries.length}'},
                  ),
                  style: AppStyle.medium12.copyWith(
                    color: AppColor.primaryColor1,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Row(
            children: [
              Expanded(
                child: _ToggleChip(
                  label: 'adhkar_show_transliteration'.tr(),
                  selected: _transliteration,
                  onTap: () {
                    _transliterationTouched = true;
                    setState(() => _showTransliteration = !_transliteration);
                    AdhkarPreferences.saveBool(
                      AdhkarPreferences.kShowTransliterationKey,
                      value: _showTransliteration!,
                    );
                  },
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: _ToggleChip(
                  label: 'adhkar_show_translation'.tr(),
                  selected: _translation,
                  onTap: () {
                    _translationTouched = true;
                    setState(() => _showTranslation = !_translation);
                    AdhkarPreferences.saveBool(
                      AdhkarPreferences.kShowTranslationKey,
                      value: _showTranslation!,
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        // Solid gold when selected (like ChipTheme): a translucent
        // wash left the label/icon low-contrast, esp. in dark.
        color: selected ? AppColor.primaryColor1 : AppColor.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24.r),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24.r),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24.r),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(
                  alpha: selected ? 0.65 : 0.25,
                ),
              ),
            ),
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? Icons.check_circle : Icons.circle_outlined,
                  size: 18.sp,
                  color: selected ? AppColor.onPrimary : AppColor.primaryColor1,
                ),
                SizedBox(width: 6.w),
                Flexible(
                  child: Text(
                    label,
                    style: AppStyle.medium14.copyWith(
                      color: selected ? AppColor.onPrimary : AppColor.onSurface,
                      fontWeight: selected ? FontWeight.w700 : null,
                    ),
                    maxLines: 2,
                    textAlign: TextAlign.center,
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

/// Verbatim attribution footer shown at the end of every adhkar
/// list, so the credit travels with the content.
class AdhkarAttributionFooter extends StatelessWidget {
  const AdhkarAttributionFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 8.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('adhkar_source'.tr(), style: AppStyle.semiBold14),
          SizedBox(height: 6.h),
          Text(
            kOpenDuaAttribution,
            textDirection: ui.TextDirection.ltr,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 12,
              height: 1.6,
              color: AppColor.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class AdhkarEntryCard extends StatefulWidget {
  const AdhkarEntryCard({
    super.key,
    required this.entry,
    required this.chapterTitle,
    required this.isAr,
    required this.showTransliteration,
    required this.showTranslation,
    required this.isFavorite,
    required this.onToggleFavorite,
    this.preferredVariationId,
    this.nowOverride,
  });

  final AdhkarEntry entry;
  final String chapterTitle;
  final bool isAr;
  final bool showTransliteration;
  final bool showTranslation;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final String? preferredVariationId;
  final DateTime? nowOverride;

  @override
  State<AdhkarEntryCard> createState() => _AdhkarEntryCardState();
}

class _AdhkarEntryCardState extends State<AdhkarEntryCard> {
  late AdhkarCounter _counter;
  late String _variationId;

  @override
  void initState() {
    super.initState();
    _counter = AdhkarCounter(widget.entry.repeat);
    _variationId = widget.entry
        .defaultVariation(
          widget.preferredVariationId,
          widget.nowOverride ?? DateTime.now(),
        )
        .id;
  }

  @override
  void didUpdateWidget(AdhkarEntryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id) {
      _counter = AdhkarCounter(widget.entry.repeat);
      _variationId = widget.entry
          .defaultVariation(
            widget.preferredVariationId,
            widget.nowOverride ?? DateTime.now(),
          )
          .id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final variation = entry.variationById(_variationId);
    return Container(
      padding: EdgeInsets.all(18.w),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColor.surfaceContainerHigh, AppColor.surfaceContainer],
        ),
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.28),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                constraints: BoxConstraints(minWidth: 38.w, minHeight: 38.w),
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(horizontal: 8.w),
                decoration: BoxDecoration(
                  color: AppColor.primaryColor1,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Text(
                  '${entry.number}',
                  style: AppStyle.semiBold14.copyWith(
                    color: AppColor.onPrimary,
                  ),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  widget.chapterTitle,
                  style: AppStyle.semiBold14.copyWith(
                    color: AppColor.secondaryColor,
                  ),
                ),
              ),
              if (!entry.isInvocation)
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 4.w),
                  child: Text(
                    (entry.type == 'narration'
                            ? 'adhkar_narration'
                            : 'adhkar_instruction')
                        .tr(),
                    style: AppStyle.regular12,
                  ),
                ),
              Semantics(
                button: true,
                label:
                    (widget.isFavorite
                            ? 'adhkar_remove_favorite'
                            : 'adhkar_add_favorite')
                        .tr(),
                child: IconButton(
                  icon: Icon(
                    widget.isFavorite ? Icons.favorite : Icons.favorite_border,
                    color: AppColor.primaryColor1,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: widget.onToggleFavorite,
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12.h),
            child: Divider(
              height: 1,
              color: AppColor.primaryColor1.withValues(alpha: 0.22),
            ),
          ),
          if (entry.variations.length > 1) ...[
            Wrap(
              spacing: 8.w,
              runSpacing: 8.h,
              children: [
                for (final option in entry.variations)
                  _ToggleChip(
                    label: option.label(widget.isAr),
                    selected: option.id == _variationId,
                    onTap: () => setState(() {
                      _variationId = option.id;
                      _counter.reset();
                    }),
                  ),
              ],
            ),
            SizedBox(height: 10.h),
          ],
          for (final block in variation.blocks) ...[
            _BlockView(
              block: block,
              isAr: widget.isAr,
              showTransliteration: widget.showTransliteration,
              showTranslation: widget.showTranslation,
            ),
            SizedBox(height: 12.h),
          ],
          if (entry.isInvocation)
            _CounterRow(
              counter: _counter,
              onTap: () => setState(_counter.increment),
              onReset: () => setState(_counter.reset),
            ),
        ],
      ),
    );
  }
}

class _BlockView extends StatelessWidget {
  const _BlockView({
    required this.block,
    required this.isAr,
    required this.showTransliteration,
    required this.showTranslation,
  });

  final AdhkarBlock block;
  final bool isAr;
  final bool showTransliteration;
  final bool showTranslation;

  @override
  Widget build(BuildContext context) {
    final arabic = block.arabic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (arabic != null && arabic.isNotEmpty)
          Text(
            arabic,
            textDirection: ui.TextDirection.rtl,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: block.isRecitation ? 21.sp : 17.sp,
              height: 1.9,
              color: AppColor.onSurface,
            ),
          ),
        if (block.isRecitation && block.times > 1)
          Padding(
            padding: EdgeInsets.only(top: 6.h),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: AppColor.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Text(
                  'adhkar_repeat_times'.tr(
                    namedArgs: {'count': '${block.times}'},
                  ),
                  style: AppStyle.medium12.copyWith(
                    color: AppColor.primaryColor1,
                  ),
                ),
              ),
            ),
          ),
        if (block.isRecitation &&
            showTransliteration &&
            block.transliteration != null)
          Padding(
            padding: EdgeInsets.only(top: 8.h),
            child: Text(
              block.transliteration!,
              textDirection: ui.TextDirection.ltr,
              style: AppStyle.regular14.copyWith(
                height: 1.6,
                fontStyle: FontStyle.italic,
                // ʿ ʾ ḥ ṣ ḍ ṭ ẓ are not in IBM Plex Sans Arabic;
                // embedded Noto Sans subset carries them (tofu fix).
                fontFamily: 'MasjedyTranslit',
              ),
            ),
          ),
        if (block.isRecitation && showTranslation && block.translation != null)
          Padding(
            padding: EdgeInsets.only(top: 6.h),
            child: Text(
              block.translation!,
              textDirection: ui.TextDirection.ltr,
              style: AppStyle.regular14.copyWith(height: 1.6),
            ),
          ),
        if (!block.isRecitation && block.textEn != null && !isAr)
          Padding(
            padding: EdgeInsets.only(top: 6.h),
            child: Text(
              block.textEn!,
              textDirection: ui.TextDirection.ltr,
              style: AppStyle.regular14.copyWith(height: 1.6),
            ),
          ),
      ],
    );
  }
}

class _CounterRow extends StatelessWidget {
  const _CounterRow({
    required this.counter,
    required this.onTap,
    required this.onReset,
  });

  final AdhkarCounter counter;
  final VoidCallback onTap;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final done = counter.isComplete;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            liveRegion: true,
            label: 'adhkar_counter_semantics'.tr(
              namedArgs: {
                'count': '${counter.count}',
                'target': '${counter.target}',
              },
            ),
            child: Material(
              color: done
                  ? AppColor.primaryContainer
                  : AppColor.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14.r),
              child: InkWell(
                key: const ValueKey('adhkar-counter-button'),
                onTap: done ? null : onTap,
                borderRadius: BorderRadius.circular(14.r),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 64),
                  alignment: Alignment.center,
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            done
                                ? Icons.check_circle
                                : Icons.touch_app_outlined,
                            size: 19.sp,
                            color: AppColor.primaryColor1,
                          ),
                          SizedBox(width: 8.w),
                          Text(
                            done
                                ? '${'adhkar_counter_done'.tr()} ${counter.count}/${counter.target}'
                                : '${'adhkar_counter'.tr()}  ${counter.count}/${counter.target}',
                            style: AppStyle.semiBold16.copyWith(
                              color: AppColor.primaryColor1,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 8.h),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999.r),
                        child: LinearProgressIndicator(
                          value: counter.target == 0
                              ? 0
                              : (counter.count / counter.target).clamp(0, 1),
                          minHeight: 6.h,
                          backgroundColor: AppColor.surfaceDim,
                          valueColor: AlwaysStoppedAnimation(
                            AppColor.primaryColor1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: 8.w),
        Semantics(
          button: true,
          label: 'adhkar_counter_reset'.tr(),
          child: IconButton(
            icon: Icon(Icons.refresh, color: AppColor.onSurfaceVariant),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: counter.count == 0 ? null : onReset,
          ),
        ),
      ],
    );
  }
}
