import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/constants/app_style.dart';
import 'package:mosques_app/features/worship/worship_store.dart';

/// Period shown on the worship screen: a single day to tick,
/// or the last 7 / 30 days as a summary.
enum WorshipPeriod { day, week, month }

class WorshipScreen extends StatefulWidget {
  final DateTime? now;
  final Map<String, Set<String>>? initialData;
  final WorshipPeriod initialPeriod;
  const WorshipScreen({
    super.key,
    this.now,
    this.initialData,
    this.initialPeriod = WorshipPeriod.day,
  });
  @override
  State<WorshipScreen> createState() => _State();
}

class _State extends State<WorshipScreen> with WidgetsBindingObserver {
  Map<String, Set<String>> _data = {};
  late DateTime _today;

  /// Day being viewed/edited: today by default, earlier days for
  /// backfill (forgot to tick yesterday). Never a future day.
  late DateTime _selectedDay;
  Timer? _midnightTimer;

  /// Load-toggle race guard: toggles made before the stored data
  /// arrives are queued and merged onto it, instead of the late
  /// load overwriting them (and their save clobbering history).
  late WorshipPeriod _period = widget.initialPeriod;
  bool _loaded = false;
  final _pendingToggles = <({String dayKey, String task})>[];
  @override
  void initState() {
    super.initState();
    final n = widget.now ?? DateTime.now();
    _today = DateTime(n.year, n.month, n.day);
    _selectedDay = _today;
    WidgetsBinding.instance.addObserver(this);
    _armMidnightTimer();
    if (widget.initialData != null) {
      _data = Map.of(widget.initialData!);
      _loaded = true;
    } else {
      WorshipStore.load()
          .then((d) {
            if (!mounted) return;
            final merged = {
              for (final e in d.entries) e.key: {...e.value},
            };
            for (final pending in _pendingToggles) {
              _applyToggle(merged, pending.task, pending.dayKey);
            }
            final hadPending = _pendingToggles.isNotEmpty;
            _pendingToggles.clear();
            setState(() {
              _data = merged;
              _loaded = true;
            });
            if (hadPending) WorshipStore.save(_data);
          })
          .catchError((Object _) {
            // Load failed: keep what the user already toggled and
            // persist it rather than discarding their input.
            if (!mounted) return;
            setState(() => _loaded = true);
            if (_pendingToggles.isNotEmpty) {
              _pendingToggles.clear();
              WorshipStore.save(_data);
            }
          });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshToday();
  }

  /// Midnight rollover: this screen can stay alive across
  /// midnight (kept in the nav stack / left open). Without this,
  /// toggles after midnight were written to yesterday and the
  /// header kept showing the old day. A timer fires just after
  /// midnight; resume also re-checks (timer may be suspended).
  void _armMidnightTimer() {
    _midnightTimer?.cancel();
    if (widget.now != null) return; // fixed clock in tests
    final now = DateTime.now();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(
      nextMidnight.difference(now) + const Duration(seconds: 1),
      () {
        _refreshToday();
        _armMidnightTimer();
      },
    );
  }

  void _refreshToday() {
    if (widget.now != null || !mounted) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (today == _today) return;
    setState(() {
      // If the user was viewing "today", follow it across
      // midnight; an explicit backfill day stays put.
      if (_selectedDay == _today) _selectedDay = today;
      _today = today;
    });
  }

  void _applyToggle(
    Map<String, Set<String>> data,
    String task, [
    String? dayKey,
  ]) {
    final key = dayKey ?? worshipDayKey(_selectedDay);
    final set = {...?data[key]};
    set.contains(task) ? set.remove(task) : set.add(task);
    data[key] = set;
  }

  Future<void> _toggle(String task) async {
    _refreshToday();
    // Future guard: never write a day that has not happened
    // (also enforced by the selector disabling "next" at today
    // and by prune() on save).
    if (!WorshipStore.isEditableDay(_selectedDay, _today)) return;
    final next = {
      for (final e in _data.entries) e.key: {...e.value},
    };
    _applyToggle(next, task);
    setState(() => _data = next);
    if (widget.initialData != null) return;
    if (!_loaded) {
      // Do not save yet: saving the partial in-memory map would
      // clobber stored history. Merged + saved when load lands.
      _pendingToggles.add((dayKey: worshipDayKey(_selectedDay), task: task));
      return;
    }
    await WorshipStore.save(_data);
  }

  int _doneOn(DateTime d) => (_data[worshipDayKey(d)] ?? {}).length;

  List<DateTime> _lastDays(int n) => [
    for (var i = n - 1; i >= 0; i--) _today.subtract(Duration(days: i)),
  ];

  String _weekday(DateTime d, bool ar) {
    const arNames = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];
    const enNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return (ar ? arNames : enNames)[d.weekday - 1];
  }

  String _shortDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  void _openDay(DateTime d) => setState(() {
    _selectedDay = d;
    _period = WorshipPeriod.day;
  });

  Widget _periodTabs(bool ar) {
    String t(String a, String e) => ar ? a : e;
    final tabs = [
      (WorshipPeriod.day, t('يوم', 'Day')),
      (WorshipPeriod.week, t('أسبوع', 'Week')),
      (WorshipPeriod.month, t('شهر', 'Month')),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          for (final (period, label) in tabs)
            Expanded(
              child: InkWell(
                key: ValueKey('worship-period-${period.name}'),
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _period = period),
                child: Container(
                  padding: EdgeInsets.symmetric(vertical: 10.h),
                  decoration: BoxDecoration(
                    color: _period == period
                        ? AppColor.primaryColor1
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: AppStyle.semiBold16.copyWith(
                      color: _period == period
                          ? AppColor.onPrimary
                          : AppColor.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summaryCard(bool ar, int days) {
    String t(String a, String e) => ar ? a : e;
    final percent = (WorshipStore.completion(_data, _today, days) * 100)
        .round();
    final done = _lastDays(days).fold(0, (sum, d) => sum + _doneOn(d));
    final possible = days * worshipTasks.length;
    return Card(
      color: AppColor.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColor.primaryColor1.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 14.h),
        child: Row(
          children: [
            SizedBox(
              width: 64,
              height: 64,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: percent / 100,
                    strokeWidth: 6,
                    color: AppColor.primaryColor1,
                    backgroundColor: AppColor.primaryColor1.withValues(
                      alpha: 0.15,
                    ),
                  ),
                  Center(child: Text('$percent%', style: AppStyle.semiBold16)),
                ],
              ),
            ),
            SizedBox(width: 16.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    days == 7
                        ? t('آخر 7 أيام', 'Last 7 days')
                        : t('آخر 30 يوم', 'Last 30 days'),
                    style: AppStyle.semiBold18,
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    '$done/$possible ${t('عبادة', 'acts')} • '
                    '${t('سلسلة', 'Streak')} '
                    '${WorshipStore.streak(_data, _today)} '
                    '${t('يوم', 'days')}',
                    style: AppStyle.regular14,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _taskProgress(bool ar, Map<String, String> labels, int days) {
    final dates = _lastDays(days);
    return Card(
      color: AppColor.surfaceContainer,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
        child: Column(
          children: [
            for (final task in worshipTasks)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 6.h),
                child: Row(
                  children: [
                    SizedBox(
                      width: 110.w,
                      child: Text(labels[task]!, style: AppStyle.medium16),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value:
                              dates
                                  .where(
                                    (d) => (_data[worshipDayKey(d)] ?? {})
                                        .contains(task),
                                  )
                                  .length /
                              days,
                          minHeight: 8,
                          color: AppColor.primaryColor1,
                          backgroundColor: AppColor.primaryColor1.withValues(
                            alpha: 0.15,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 10.w),
                    Text(
                      '${dates.where((d) => (_data[worshipDayKey(d)] ?? {}).contains(task)).length}/$days',
                      style: AppStyle.regular14,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _weekView(bool ar, Map<String, String> labels) {
    String t(String a, String e) => ar ? a : e;
    final dates = _lastDays(7).reversed.toList();
    return [
      _summaryCard(ar, 7),
      SizedBox(height: 16.h),
      for (final d in dates)
        Card(
          color: AppColor.surfaceContainer,
          child: ListTile(
            key: ValueKey('worship-week-${worshipDayKey(d)}'),
            onTap: () => _openDay(d),
            title: Text(
              d == _today
                  ? t('اليوم', 'Today')
                  : '${_weekday(d, ar)} ${_shortDate(d)}',
              style: AppStyle.medium16.copyWith(color: AppColor.onSurface),
            ),
            subtitle: Padding(
              padding: EdgeInsets.only(top: 6.h),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _doneOn(d) / worshipTasks.length,
                  minHeight: 8,
                  color: AppColor.primaryColor1,
                  backgroundColor: AppColor.primaryColor1.withValues(
                    alpha: 0.15,
                  ),
                ),
              ),
            ),
            trailing: Text(
              '${_doneOn(d)}/${worshipTasks.length}',
              style: AppStyle.semiBold16,
            ),
          ),
        ),
      SizedBox(height: 16.h),
      Text(
        t('كل عبادة في الأسبوع', 'Each act this week'),
        style: AppStyle.semiBold18,
      ),
      SizedBox(height: 8.h),
      _taskProgress(ar, labels, 7),
    ];
  }

  List<Widget> _monthView(bool ar, Map<String, String> labels) {
    String t(String a, String e) => ar ? a : e;
    final dates = _lastDays(30);
    final year = (WorshipStore.completion(_data, _today, 365) * 100).round();
    return [
      _summaryCard(ar, 30),
      SizedBox(height: 16.h),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: dates.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 6,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
        ),
        itemBuilder: (context, i) {
          final d = dates[i];
          final c = _doneOn(d);
          return InkWell(
            key: ValueKey('worship-month-${worshipDayKey(d)}'),
            borderRadius: BorderRadius.circular(10),
            onTap: () => _openDay(d),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: AppColor.primaryColor1.withValues(
                  alpha: c == 0 ? 0.08 : 0.2 + 0.8 * c / worshipTasks.length,
                ),
                border: d == _today
                    ? Border.all(color: AppColor.primaryColor1, width: 2)
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${d.day}',
                    style: AppStyle.semiBold16.copyWith(
                      color: c >= 6 ? AppColor.onPrimary : AppColor.onSurface,
                    ),
                  ),
                  Text(
                    '$c/${worshipTasks.length}',
                    style: AppStyle.regular12.copyWith(
                      color: c >= 6
                          ? AppColor.onPrimary
                          : AppColor.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      SizedBox(height: 8.h),
      Text(
        t(
          'اضغط أي يوم عشان تسجّل أو تعدّل عباداته.',
          'Tap any day to tick or edit its acts.',
        ),
        style: AppStyle.regular14,
      ),
      SizedBox(height: 16.h),
      Text(
        t('كل عبادة في الشهر', 'Each act this month'),
        style: AppStyle.semiBold18,
      ),
      SizedBox(height: 8.h),
      _taskProgress(ar, labels, 30),
      SizedBox(height: 24.h),
      Text(t('آخر 365 يوم', 'Last 365 days'), style: AppStyle.semiBold18),
      SizedBox(height: 8.h),
      Text('${t('السنة', 'Year')} $year%', style: AppStyle.regular14),
      SizedBox(height: 12.h),
      Wrap(
        spacing: 3,
        runSpacing: 3,
        children: List.generate(365, (i) {
          final d = _today.subtract(Duration(days: 364 - i));
          final c = _doneOn(d);
          return Tooltip(
            message: '${worshipDayKey(d)}: $c/${worshipTasks.length}',
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: AppColor.primaryColor1.withValues(
                  alpha: c == 0 ? 0.08 : 0.2 + 0.8 * c / worshipTasks.length,
                ),
              ),
            ),
          );
        }),
      ),
    ];
  }

  List<Widget> _dayView(bool ar, Map<String, String> labels) {
    String t(String a, String e) => ar ? a : e;
    final today = _data[worshipDayKey(_selectedDay)] ?? {};
    return [
      Row(
        children: [
          IconButton(
            tooltip: t('اليوم السابق', 'Previous day'),
            icon: Icon(ar ? Icons.chevron_right : Icons.chevron_left),
            onPressed:
                WorshipStore.isEditableDay(
                  _selectedDay.subtract(const Duration(days: 1)),
                  _today,
                )
                ? () => setState(
                    () => _selectedDay = _selectedDay.subtract(
                      const Duration(days: 1),
                    ),
                  )
                : null,
          ),
          Expanded(
            child: Text(
              _selectedDay == _today
                  ? t('اليوم', 'Today')
                  : '${_weekday(_selectedDay, ar)} '
                        '${worshipDayKey(_selectedDay)}',
              textAlign: TextAlign.center,
              style: AppStyle.semiBold18,
            ),
          ),
          IconButton(
            tooltip: t('اليوم التالي', 'Next day'),
            icon: Icon(ar ? Icons.chevron_left : Icons.chevron_right),
            // Future guard: cannot move past today.
            onPressed: _selectedDay.isBefore(_today)
                ? () => setState(
                    () => _selectedDay = _selectedDay.add(
                      const Duration(days: 1),
                    ),
                  )
                : null,
          ),
        ],
      ),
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
              style: AppStyle.medium16.copyWith(color: AppColor.onSurface),
            ),
            activeColor: AppColor.primaryColor1,
            controlAffinity: ListTileControlAffinity.leading,
          ),
        ),
      ),
    ];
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
                _periodTabs(ar),
                SizedBox(height: 16.h),
                ...switch (_period) {
                  WorshipPeriod.day => _dayView(ar, labels),
                  WorshipPeriod.week => _weekView(ar, labels),
                  WorshipPeriod.month => _monthView(ar, labels),
                },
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
