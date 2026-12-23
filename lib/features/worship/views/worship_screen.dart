import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/features/worship/worship_store.dart';

class WorshipScreen extends StatefulWidget {
  final DateTime? now;
  final Map<String, Set<String>>? initialData;
  const WorshipScreen({super.key, this.now, this.initialData});
  @override
  State<WorshipScreen> createState() => _State();
}

class _State extends State<WorshipScreen> {
  Map<String, Set<String>> _data = {};
  late final DateTime _today;
  @override
  void initState() {
    super.initState();
    final n = widget.now ?? DateTime.now();
    _today = DateTime(n.year, n.month, n.day);
    if (widget.initialData != null) {
      _data = Map.of(widget.initialData!);
    } else {
      WorshipStore.load().then((d) {
        if (mounted) setState(() => _data = d);
      });
    }
  }

  Future<void> _toggle(String task) async {
    final key = worshipDayKey(_today);
    final set = {...?_data[key]};
    set.contains(task) ? set.remove(task) : set.add(task);
    setState(() => _data = {..._data, key: set});
    if (widget.initialData == null) await WorshipStore.save(_data);
  }

  @override
  Widget build(BuildContext context) {
    final ar = context.locale.languageCode == 'ar';
    String t(String a, String e) => ar ? a : e;
    final labels = {
      'fajr': t('الفجر', 'Fajr'),
      'dhuhr': t('الظهر', 'Dhuhr'),
      'asr': t('العصر', 'Asr'),
      'maghrib': t('المغرب', 'Maghrib'),
      'isha': t('العشاء', 'Isha'),
      'morning_adhkar': t('أذكار الصباح', 'Morning adhkar'),
      'evening_adhkar': t('أذكار المساء', 'Evening adhkar'),
      'quran': t('قراءة قرآن', 'Quran reading'),
    };
    final today = _data[worshipDayKey(_today)] ?? {};
    final week = (WorshipStore.completion(_data, _today, 7) * 100).round();
    final year = (WorshipStore.completion(_data, _today, 365) * 100).round();
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        backgroundColor: AppColor.surfaceDim,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          t('تتبع العبادة', 'Worship tracking'),
          style: TextStyle(
            color: AppColor.primaryColor1,
            fontSize: 22.sp,
            fontWeight: FontWeight.w700,
            fontFamily: 'IBMPlexSansArabic',
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(24.w, 16.h, 24.w, 32.h),
              children: [
                Text(t('اليوم', 'Today'), style: AppStyle.semiBold18),
                SizedBox(height: 8.h),
                Text(
                  '${today.length}/${worshipTasks.length} • ${t('سلسلة', 'Streak')} ${WorshipStore.streak(_data, _today)} ${t('يوم', 'days')}',
                  style: AppStyle.regular14,
                ),
                SizedBox(height: 16.h),
                ...worshipTasks.map(
                  (task) => Card(
                    color: AppColor.surfaceContainer,
                    child: CheckboxListTile(
                      value: today.contains(task),
                      onChanged: (_) => _toggle(task),
                      title: Text(
                        labels[task]!,
                        style: AppStyle.medium16.copyWith(
                          color: AppColor.onSurface,
                        ),
                      ),
                      activeColor: AppColor.primaryColor1,
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ),
                ),
                SizedBox(height: 24.h),
                Text(
                  t('آخر 365 يوم', 'Last 365 days'),
                  style: AppStyle.semiBold18,
                ),
                SizedBox(height: 8.h),
                Text(
                  '${t('الأسبوع', 'Week')} $week% • ${t('السنة', 'Year')} $year%',
                  style: AppStyle.regular14,
                ),
                SizedBox(height: 12.h),
                Wrap(
                  spacing: 3,
                  runSpacing: 3,
                  children: List.generate(365, (i) {
                    final d = _today.subtract(Duration(days: 364 - i));
                    final c = (_data[worshipDayKey(d)] ?? {}).length;
                    return Tooltip(
                      message: '${worshipDayKey(d)}: $c/${worshipTasks.length}',
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: AppColor.primaryColor1.withValues(
                            alpha: c == 0
                                ? 0.08
                                : 0.2 + 0.8 * c / worshipTasks.length,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                SizedBox(height: 16.h),
                Text(
                  t(
                    'بياناتك محفوظة على جهازك فقط.',
                    'Your data stays on this device only.',
                  ),
                  style: AppStyle.regular14,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
