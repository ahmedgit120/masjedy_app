import 'dart:async';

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
    final today = _data[worshipDayKey(_selectedDay)] ?? {};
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
                            : worshipDayKey(_selectedDay),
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
