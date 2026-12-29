import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/calendar/hijri_calendar.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../seasonal_logic.dart';
import 'friday_screen.dart';
import 'kahf_screen.dart';
import 'ramadan_screen.dart';
import 'seasonal_widgets.dart';

/// Phase 3 hub, reached from More. Always visible (season only
/// highlights); Ramadan and Friday cards show live status.
class SeasonalScreen extends StatefulWidget {
  const SeasonalScreen({super.key, this.now, this.hijriOffset});

  /// Test seams.
  final DateTime? now;
  final int? hijriOffset;

  @override
  State<SeasonalScreen> createState() => _SeasonalScreenState();
}

class _SeasonalScreenState extends State<SeasonalScreen> {
  int _offset = 0;

  @override
  void initState() {
    super.initState();
    _offset = widget.hijriOffset ?? 0;
    if (widget.hijriOffset == null) {
      HijriOffsetService.load().then((o) {
        if (mounted) setState(() => _offset = o);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = seasonalStateFor(
      widget.now ?? DateTime.now(),
      hijriOffset: _offset,
    );
    return SeasonalScaffold(
      title: 'seasonal'.tr(),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16.w,
          12.h,
          16.w,
          scrollBottomPadding(context),
        ),
        children: [
          Text(
            'seasonal_subtitle'.tr(),
            style: AppStyle.regular14.copyWith(height: 1.6),
          ),
          SizedBox(height: 16.h),
          _hubCard(
            icon: Icons.nightlight_round_outlined,
            title: 'ramadan'.tr(),
            subtitle: _ramadanSubtitle(state),
            highlighted: state.isRamadan || state.ramadanNear,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RamadanScreen()),
            ),
          ),
          SizedBox(height: 12.h),
          _hubCard(
            icon: Icons.mosque_outlined,
            title: 'friday_section'.tr(),
            subtitle: state.isFriday
                ? 'friday_today'.tr()
                : state.daysUntilFriday == 1
                ? 'friday_tomorrow'.tr()
                : 'friday_in_days'.tr(
                    namedArgs: {'count': '${state.daysUntilFriday}'},
                  ),
            highlighted: state.kahfHighlighted,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const FridayScreen()),
            ),
          ),
          SizedBox(height: 12.h),
          _hubCard(
            icon: Icons.menu_book_outlined,
            title: 'kahf'.tr(),
            subtitle: 'kahf_subtitle'.tr(),
            highlighted: state.kahfHighlighted,
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const KahfScreen())),
          ),
        ],
      ),
    );
  }

  String _ramadanSubtitle(SeasonalState state) {
    if (state.isRamadan) {
      return 'ramadan_day_of'.tr(
        namedArgs: {
          'day': '${state.ramadanDay}',
          'length': '${state.ramadanLength}',
        },
      );
    }
    final days = state.daysUntilRamadan;
    if (days == null) return 'ramadan'.tr();
    if (days == 0) return 'ramadan_starts_today'.tr();
    return 'ramadan_countdown_days'.tr(namedArgs: {'count': '$days'});
  }

  Widget _hubCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool highlighted,
    required VoidCallback onTap,
  }) {
    return SeasonalCard(
      highlighted: highlighted,
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, color: AppColor.primaryColor1, size: 28.sp),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppStyle.semiBold18),
                  SizedBox(height: 4.h),
                  Text(subtitle, style: AppStyle.regular14),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: AppColor.outlineVariant,
              size: 20.sp,
            ),
          ],
        ),
      ),
    );
  }
}
