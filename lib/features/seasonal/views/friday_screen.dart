import 'package:easy_localization/easy_localization.dart';
import 'package:mosques_app/core/motion/app_motion.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/calendar/hijri_calendar.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../adhkar/models/adhkar_models.dart';
import '../seasonal_logic.dart';
import 'kahf_screen.dart';
import 'seasonal_widgets.dart';

/// Friday section: status, sunan checklist (editorial labels only,
/// persisted per-Friday on-device), Al-Kahf reader entry, and the
/// bundled OpenDua chapters relevant to Friday (107 blessings on
/// the Prophet, 12/13 going to/entering the mosque, 15 hearing the
/// athan). No new religious text.
class FridayScreen extends StatefulWidget {
  const FridayScreen({super.key, this.now, this.dataset, this.initialChecked});

  /// Test seams.
  final DateTime? now;
  final AdhkarDataset? dataset;
  final Set<String>? initialChecked;

  @override
  State<FridayScreen> createState() => _FridayScreenState();
}

class _FridayScreenState extends State<FridayScreen> {
  Set<String> _checked = {};

  DateTime get _now => widget.now ?? DateTime.now();
  DateTime get _friday => fridayOfWeek(_now);
  String get _prefsKey => fridayChecklistKey(_friday);

  @override
  void initState() {
    super.initState();
    if (widget.initialChecked != null) {
      _checked = {...widget.initialChecked!};
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_prefsKey) ?? const [];
      if (mounted) {
        setState(
          () => _checked = saved.where(kFridaySunanIds.contains).toSet(),
        );
      }
    } catch (_) {
      // Checklist is a convenience; never crash Friday over prefs.
    }
  }

  Future<void> _toggle(String id, bool value) async {
    setState(() {
      if (value) {
        _checked.add(id);
      } else {
        _checked.remove(id);
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, _checked.toList()..sort());
    } catch (_) {}
  }

  String _dateLabel(DateTime day, bool isAr) {
    final month = (isAr
        ? HijriCalendar.gregorianMonthNamesAr
        : HijriCalendar.gregorianMonthNamesEn)[day.month - 1];
    return '${day.day} $month ${day.year}';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.locale.languageCode == 'ar';
    final state = seasonalStateFor(_now);
    final status = state.isFriday
        ? 'friday_today'.tr()
        : state.daysUntilFriday == 1
        ? 'friday_tomorrow'.tr()
        : 'friday_in_days'.tr(namedArgs: {'count': '${state.daysUntilFriday}'});
    return SeasonalScaffold(
      title: 'friday_section'.tr(),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16.w,
          12.h,
          16.w,
          scrollBottomPadding(context),
        ),
        children: [
          SeasonalCard(
            highlighted: state.kahfHighlighted,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(status, style: AppStyle.bold20),
                SizedBox(height: 6.h),
                Text('kahf_subtitle'.tr(), style: AppStyle.regular14),
                SizedBox(height: 12.h),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    AppPageRoute<void>(builder: (_) => const KahfScreen()),
                  ),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text('kahf_read'.tr()),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColor.primaryColor1,
                    foregroundColor: AppColor.onPrimary,
                  ),
                ),
              ],
            ),
          ),
          SeasonalSectionTitle('friday_sunan'.tr()),
          SeasonalCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'friday_sunan_for'.tr(
                    namedArgs: {'date': _dateLabel(_friday, isAr)},
                  ),
                  style: AppStyle.regular14,
                ),
                SizedBox(height: 4.h),
                Text(
                  'friday_sunan_done'.tr(
                    namedArgs: {
                      'done': '${_checked.length}',
                      'total': '${kFridaySunanIds.length}',
                    },
                  ),
                  style: AppStyle.semiBold14.copyWith(
                    color: AppColor.primaryColor1,
                  ),
                ),
                SizedBox(height: 8.h),
                for (final id in kFridaySunanIds)
                  CheckboxListTile(
                    key: ValueKey('sunan-$id'),
                    value: _checked.contains(id),
                    onChanged: (v) => _toggle(id, v ?? false),
                    title: Text('sunan_$id'.tr(), style: AppStyle.medium16),
                    activeColor: AppColor.primaryColor1,
                    checkColor: AppColor.onPrimary,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                  ),
              ],
            ),
          ),
          SeasonalSectionTitle('friday_adhkar'.tr()),
          SeasonalAdhkarLinks(
            chapterNumbers: const [107, 12, 13, 15],
            dataset: widget.dataset,
          ),
        ],
      ),
    );
  }
}
