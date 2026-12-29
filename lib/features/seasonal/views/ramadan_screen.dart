import 'dart:async';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:mosques_app/core/widgets/bottom_clearance.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/calendar/calendar_location_context.dart';
import '../../../core/calendar/hijri_calendar.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_style.dart';
import '../../../core/services/adhan_prayer_service.dart';
import '../../../core/utils/timezone_resolver.dart';
import '../../adhkar/models/adhkar_models.dart';
import '../seasonal_logic.dart';
import 'seasonal_widgets.dart';

/// Today's fasting boundaries from the existing local prayer
/// calculation (same engine/settings/timezone as Home & Calendar).
class RamadanTimes {
  const RamadanTimes({
    required this.fajrHhMm,
    required this.maghribHhMm,
    required this.fajrInstant,
    required this.maghribInstant,
    this.fajrTomorrowInstant,
    required this.timezoneIsFallback,
  });

  final String fajrHhMm;
  final String maghribHhMm;
  final DateTime fajrInstant;
  final DateTime maghribInstant;
  final DateTime? fajrTomorrowInstant;
  final bool timezoneIsFallback;
}

typedef RamadanTimesLoader = Future<RamadanTimes?> Function();

/// Default loader: the calendar's gated location context (manual
/// city wins; GPS only with permission + fresh fix — Ramadan must
/// not become a side door around that gate), then the sync local
/// calculation for today/tomorrow at that place. Null = no usable
/// location; the screen then shows Hijri date + adhkar only.
Future<RamadanTimes?> loadRamadanTimes() async {
  final result = await CalendarLocationContext.load();
  final snapshot = result.snapshot;
  if (!result.isReady || snapshot == null) return null;
  final today = TimezoneResolver.todayAt(snapshot.ianaTimezone);
  PrayerCalculationResult calc(DateTime day) =>
      AdhanPrayerService.calculatePrayerTimesSync(
        latitude: snapshot.latitude,
        longitude: snapshot.longitude,
        countryCode: snapshot.countryCode,
        ianaTimezone: snapshot.ianaTimezone,
        date: day,
        settings: snapshot.settings,
      );
  final todayCalc = calc(today);
  DateTime? fajrTomorrow;
  try {
    fajrTomorrow = calc(
      DateTime.utc(today.year, today.month, today.day + 1),
    ).prayerTimes.fajr;
  } catch (_) {
    fajrTomorrow = null; // polar edge: no tomorrow imsak countdown
  }
  final tz = todayCalc.ianaTimezone;
  return RamadanTimes(
    fajrHhMm: TimezoneResolver.formatHhMm(todayCalc.prayerTimes.fajr, tz),
    maghribHhMm: TimezoneResolver.formatHhMm(todayCalc.prayerTimes.maghrib, tz),
    fajrInstant: todayCalc.prayerTimes.fajr,
    maghribInstant: todayCalc.prayerTimes.maghrib,
    fajrTomorrowInstant: fajrTomorrow,
    timezoneIsFallback: snapshot.timezoneIsFallback,
  );
}

/// Ramadan section: Hijri-aware status/countdown, today's
/// imsak/iftar from the existing prayer calculation, and the
/// bundled OpenDua fasting chapters (67 moon sighting, 68 breaking
/// the fast, 73/74/75 fasting etiquette). No new religious text.
class RamadanScreen extends StatefulWidget {
  const RamadanScreen({
    super.key,
    this.now,
    this.hijriOffset,
    this.timesLoader,
    this.dataset,
  });

  /// Test seams.
  final DateTime? now;
  final int? hijriOffset;
  final RamadanTimesLoader? timesLoader;
  final AdhkarDataset? dataset;

  @override
  State<RamadanScreen> createState() => _RamadanScreenState();
}

class _RamadanScreenState extends State<RamadanScreen> {
  int _offset = 0;
  RamadanTimes? _times;
  bool _timesLoaded = false;
  Timer? _ticker;

  /// Local day the loaded times belong to; a screen left open
  /// across midnight must reload instead of showing yesterday's
  /// imsak/iftar under today's Hijri date.
  DateTime? _timesDay;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _offset = widget.hijriOffset ?? 0;
    if (widget.hijriOffset == null) {
      HijriOffsetService.load().then((o) {
        if (mounted) setState(() => _offset = o);
      });
    }
    _loadTimes();
    // Minute ticker keeps the countdown honest while open; fixed
    // in tests via widget.now (no ticker then).
    if (widget.now == null) {
      _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
        if (!mounted) return;
        final now = DateTime.now();
        final day = DateTime(now.year, now.month, now.day);
        if (_timesDay != null && day != _timesDay) {
          _loadTimes();
        } else {
          setState(() {});
        }
      });
    }
  }

  void _loadTimes() {
    final now = _now;
    _timesDay = DateTime(now.year, now.month, now.day);
    (widget.timesLoader ?? loadRamadanTimes)()
        .then((t) {
          if (mounted) {
            setState(() {
              _times = t;
              _timesLoaded = true;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => _timesLoaded = true);
        });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _formatRemaining(Duration d) {
    if (d.isNegative) d = Duration.zero;
    // Round up to whole minutes: 30 seconds left must not read
    // as "in 0m" before the boundary has actually passed.
    final totalMinutes = (d.inSeconds + 59) ~/ 60;
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    return context.locale.languageCode == 'ar'
        ? (h > 0 ? '$h س $m د' : '$m د')
        : (h > 0 ? '${h}h ${m}m' : '${m}m');
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.locale.languageCode == 'ar';
    final state = seasonalStateFor(_now, hijriOffset: _offset);
    final hijri = state.hijriToday;
    return SeasonalScaffold(
      title: 'ramadan'.tr(),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16.w,
          12.h,
          16.w,
          scrollBottomPadding(context),
        ),
        children: [
          SeasonalCard(
            highlighted: state.isRamadan,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hijri != null)
                  Text(
                    'hijri_today'.tr(
                      namedArgs: {
                        'day': '${hijri.day}',
                        'month': (isAr
                            ? HijriCalendar.monthNamesAr
                            : HijriCalendar.monthNamesEn)[hijri.month - 1],
                        'year': '${hijri.year}',
                      },
                    ),
                    style: AppStyle.regular14,
                  ),
                SizedBox(height: 8.h),
                Text(_statusLine(state), style: AppStyle.bold20),
                if (state.isRamadan) ...[
                  SizedBox(height: 6.h),
                  Text(
                    'ramadan_days_remaining'.tr(
                      namedArgs: {'count': '${state.ramadanDaysRemaining}'},
                    ),
                    style: AppStyle.regular14,
                  ),
                  if (state.isLastTenNights) ...[
                    SizedBox(height: 10.h),
                    _chip(
                      state.isOddLastTenNight
                          ? 'ramadan_odd_night'.tr()
                          : 'ramadan_last_ten'.tr(),
                    ),
                  ],
                ] else if (state.nextRamadanStart != null && hijri != null) ...[
                  SizedBox(height: 6.h),
                  Text(
                    'ramadan_starts_on'.tr(
                      namedArgs: {
                        'year':
                            '${hijri.month > 9 || (state.isRamadan) ? hijri.year + 1 : hijri.year}',
                        'date': _gregorianLabel(state.nextRamadanStart!, isAr),
                      },
                    ),
                    style: AppStyle.regular14,
                  ),
                ],
              ],
            ),
          ),
          SeasonalSectionTitle('${'iftar'.tr()} · ${'imsak'.tr()}'),
          _timesCard(),
          SeasonalSectionTitle('ramadan_adhkar'.tr()),
          SeasonalAdhkarLinks(
            chapterNumbers: const [68, 67, 73, 74, 75],
            dataset: widget.dataset,
          ),
        ],
      ),
    );
  }

  String _statusLine(SeasonalState state) {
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

  String _gregorianLabel(DateTime day, bool isAr) {
    final month = (isAr
        ? HijriCalendar.gregorianMonthNamesAr
        : HijriCalendar.gregorianMonthNamesEn)[day.month - 1];
    return '${day.day} $month ${day.year}';
  }

  Widget _chip(String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
      decoration: BoxDecoration(
        color: AppColor.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(999.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: 0.5),
        ),
      ),
      child: Text(
        label,
        style: AppStyle.medium12.copyWith(color: AppColor.badgeGold),
      ),
    );
  }

  Widget _timesCard() {
    if (!_timesLoaded) {
      return SeasonalCard(
        child: Center(
          child: CircularProgressIndicator(color: AppColor.primaryColor1),
        ),
      );
    }
    final times = _times;
    if (times == null) {
      return SeasonalCard(
        child: Text(
          'ramadan_no_location'.tr(),
          style: AppStyle.regular14.copyWith(height: 1.6),
        ),
      );
    }
    final next = nextFastingEvent(
      now: _now.toUtc(),
      fajrToday: times.fajrInstant,
      maghribToday: times.maghribInstant,
      fajrTomorrow: times.fajrTomorrowInstant,
    );
    return SeasonalCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _timeBlock('imsak'.tr(), times.fajrHhMm)),
              Expanded(child: _timeBlock('iftar'.tr(), times.maghribHhMm)),
            ],
          ),
          if (next != null) ...[
            SizedBox(height: 12.h),
            Text(
              (next.event == FastingEvent.iftar
                      ? 'iftar_in'
                      : next.isTomorrow
                      ? 'imsak_tomorrow_in'
                      : 'imsak_in')
                  .tr(
                    namedArgs: {
                      'time': _formatRemaining(
                        next.remainingFrom(_now.toUtc()),
                      ),
                    },
                  ),
              style: AppStyle.semiBold16.copyWith(
                color: AppColor.primaryColor1,
              ),
            ),
          ],
          SizedBox(height: 10.h),
          Text(
            times.timezoneIsFallback
                ? 'timezone_fallback_message'.tr()
                : 'ramadan_times_note'.tr(),
            style: AppStyle.regular12.copyWith(height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _timeBlock(String label, String hhMm) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppStyle.regular14),
        SizedBox(height: 4.h),
        Text(hhMm, style: AppStyle.bold24, textDirection: ui.TextDirection.ltr),
      ],
    );
  }
}
