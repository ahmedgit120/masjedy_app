import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../seasonal/views/seasonal_widgets.dart';
import 'recitation_gate.dart';

/// Disabled recitation structure in the Mushaf reader (Phase 7).
///
/// Shows where listening/download will live, but every control is
/// disabled while [RecitationGate] is closed for licensing. No
/// audio is bundled, streamed, downloaded, or cached, and tapping
/// does nothing (buttons have null onPressed).
class RecitationDisabledCard extends StatelessWidget {
  const RecitationDisabledCard({super.key, required this.surah});

  final int surah;

  @override
  Widget build(BuildContext context) {
    assert(!RecitationGate.isEnabled);
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h),
      child: SeasonalCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.headphones_outlined, color: AppColor.primaryColor1),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    'recitation_title'.tr(),
                    style: AppStyle.semiBold16,
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 4.h,
                  ),
                  decoration: BoxDecoration(
                    color: AppColor.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999.r),
                  ),
                  child: Text(
                    'recitation_coming_soon'.tr(),
                    style: AppStyle.semiBold14.copyWith(
                      color: AppColor.badgeGold,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8.h),
            Text('recitation_disabled_note'.tr(), style: AppStyle.regular14),
            SizedBox(height: 12.h),
            // Narrow screens: Play/Download stack full-width so
            // "Play surah N" is never truncated by the download
            // button squeezing it.
            LayoutBuilder(
              builder: (context, constraints) {
                final play = FilledButton.icon(
                  // Disabled: licensing gate closed (Phase 7).
                  onPressed: null,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(
                    'recitation_play_surah'.tr(namedArgs: {'number': '$surah'}),
                    textAlign: TextAlign.center,
                  ),
                );
                final download = OutlinedButton.icon(
                  // Disabled: licensing gate closed (Phase 7).
                  onPressed: null,
                  icon: const Icon(Icons.download_outlined),
                  label: Text(
                    'recitation_download'.tr(),
                    textAlign: TextAlign.center,
                  ),
                );
                if (constraints.maxWidth < 340) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      play,
                      SizedBox(height: 10.h),
                      download,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: play),
                    SizedBox(width: 12.w),
                    Expanded(child: download),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
