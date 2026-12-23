import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../adhkar/data/adhkar_repository.dart';
import '../../adhkar/models/adhkar_models.dart';
import '../../adhkar/views/adhkar_chapter_screen.dart';

/// Shared Phase 3 chrome, matching the adhkar screens' styling:
/// navy surface, gold accents, max-width column for tablets.
class SeasonalScaffold extends StatelessWidget {
  const SeasonalScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        title: Text(title, style: AppStyle.semiBold18),
        backgroundColor: AppColor.surfaceDim,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        actions: actions,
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
          constraints: const BoxConstraints(maxWidth: 900),
          child: body,
        ),
      ),
    );
  }
}

class SeasonalCard extends StatelessWidget {
  const SeasonalCard({
    super.key,
    required this.child,
    this.highlighted = false,
  });

  final Widget child;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(
          color: highlighted
              ? AppColor.primaryColor1.withValues(alpha: 0.55)
              : AppColor.outlineVariant.withValues(alpha: 0.15),
          width: highlighted ? 1.5 : 1,
        ),
      ),
      child: child,
    );
  }
}

class SeasonalSectionTitle extends StatelessWidget {
  const SeasonalSectionTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 20.h, bottom: 10.h),
      child: Text(title, style: AppStyle.semiBold18),
    );
  }
}

/// Links into bundled OpenDua chapters (Phase 2 dataset, CC BY 4.0),
/// reusing the adhkar chapter reader — no new religious text is
/// introduced by Phase 3. Renders nothing but a spinner/error line
/// until the offline dataset loads.
class SeasonalAdhkarLinks extends StatefulWidget {
  const SeasonalAdhkarLinks({
    super.key,
    required this.chapterNumbers,
    this.dataset,
  });

  /// Hisn al-Muslim chapter numbers, in display order.
  final List<int> chapterNumbers;

  /// Test seam.
  final AdhkarDataset? dataset;

  @override
  State<SeasonalAdhkarLinks> createState() => _SeasonalAdhkarLinksState();
}

class _SeasonalAdhkarLinksState extends State<SeasonalAdhkarLinks> {
  AdhkarDataset? _dataset;
  bool _failed = false;

  bool get _isAr => context.locale.languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _dataset = widget.dataset;
    if (_dataset == null) {
      AdhkarRepository()
          .load()
          .then((d) {
            if (mounted) setState(() => _dataset = d);
          })
          .catchError((_) {
            if (mounted) setState(() => _failed = true);
          });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Text('adhkar_load_error'.tr(), style: AppStyle.regular14);
    }
    final dataset = _dataset;
    if (dataset == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: CircularProgressIndicator(color: AppColor.primaryColor1),
        ),
      );
    }
    // Skip (never crash on) a chapter number the bundled dataset
    // does not contain, e.g. after a future dataset update.
    final byNumber = {for (final c in dataset.chapters) c.number: c};
    final chapters = [
      for (final n in widget.chapterNumbers)
        if (byNumber[n] != null) byNumber[n]!,
    ];
    if (chapters.isEmpty) {
      return Text('adhkar_load_error'.tr(), style: AppStyle.regular14);
    }
    return Column(
      children: [
        for (final chapter in chapters) ...[
          SeasonalCard(
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AdhkarChapterScreen(
                    dataset: dataset,
                    title: chapter.title(_isAr),
                    entries: dataset.entriesOfChapter(chapter.id),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.menu_book_outlined,
                    color: AppColor.primaryColor1,
                    size: 22.sp,
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Text(chapter.title(_isAr), style: AppStyle.medium16),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: AppColor.outlineVariant,
                    size: 20.sp,
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 10.h),
        ],
        const AdhkarAttributionFooter(),
      ],
    );
  }
}
