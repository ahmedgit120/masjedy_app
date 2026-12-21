import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/calendar/calendar_location_context.dart';
import '../../../core/calendar/hijri_calendar.dart';
import '../../../core/calendar/month_prayer_times.dart';
import '../../../core/calendar/share_export.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/cubit/time_format_cubit.dart';
import '../../../core/extensions/time_format_helper.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/timezone_resolver.dart';
import '../../home/view/widgets/centered_action_view.dart';
import 'widgets/share_card.dart';

enum CalendarTab { calendar, monthTimes }

enum CalendarMode { hijri, gregorian }

/// Hijri (Umm al-Qura) + Gregorian calendar and full-month prayer
/// times for the user's saved prayer location.
///
/// Location comes from [CalendarLocationContext] (saved manual city /
/// last fix only — no parallel GPS, no coordinates via route). The
/// optional constructor overrides exist for tests/screenshots only;
/// the app route always constructs the plain screen.
class CalendarScreen extends StatefulWidget {
  final PrayerLocationSnapshot? snapshotOverride;
  final DateTime? initialToday;
  final int? initialOffset;
  final CalendarTab initialTab;
  final CalendarMode initialMode;

  /// Test/screenshot only: force a location gate state.
  final CalendarLocationGate? gateOverride;

  const CalendarScreen({
    super.key,
    this.snapshotOverride,
    this.initialToday,
    this.initialOffset,
    this.initialTab = CalendarTab.calendar,
    this.initialMode = CalendarMode.hijri,
    this.gateOverride,
  });

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen>
    with WidgetsBindingObserver {
  late CalendarTab _tab;
  late CalendarMode _mode;
  late int _viewYear;
  late int _viewMonth;
  late DateTime _selectedDay; // Gregorian, UTC midnight
  late DateTime _today; // Gregorian day at the prayer location
  int _offset = 0;
  PrayerLocationSnapshot? _snapshot;
  CalendarLocationGate _gate = CalendarLocationGate.noLocation;
  bool _gateBusy = false;
  bool _contextLoaded = false;
  bool _userNavigated = false;
  int _generation = 0;

  // Converter state (Hijri -> Gregorian).
  late int _convYear;
  late int _convMonth;
  late int _convDay;
  DateTime? _convGregorianPicked;

  // Memoised month table: rebuilt only when its inputs change.
  String? _tableMemoKey;
  MonthPrayerTable? _tableMemo;

  bool get _arabic => context.locale.languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tab = widget.initialTab;
    _mode = widget.initialMode;
    _offset = HijriCalendar.clampOffset(widget.initialOffset ?? 0);
    final now = widget.initialToday ?? DateTime.now();
    _today = DateTime.utc(now.year, now.month, now.day);
    _selectedDay = _today;
    _syncViewToDay(_today);
    final h = HijriCalendar.fromGregorian(_today, offset: _offset);
    _convYear = h?.year ?? 1448;
    _convMonth = h?.month ?? 1;
    _convDay = h?.day ?? 1;
    _loadContext();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Location/settings may have changed while backgrounded; reload
    // the single context snapshot instead of showing a stale table.
    if (state == AppLifecycleState.resumed) _loadContext();
  }

  void _syncViewToDay(DateTime gregorianDay) {
    if (_mode == CalendarMode.hijri) {
      final h = HijriCalendar.fromGregorian(gregorianDay, offset: _offset);
      if (h != null) {
        _viewYear = h.year;
        _viewMonth = h.month;
        return;
      }
    }
    if (_mode == CalendarMode.hijri) {
      // The day's Hijri label is outside 1356-1500 AH (e.g. the last
      // supported Gregorian day with a +1/+2 display offset). Stay
      // in Hijri mode pinned to the nearest boundary month and let
      // the UI say "out of range" — never silently flip to
      // Gregorian, which would hide that the label does not exist.
      final shifted = DateTime.utc(
        gregorianDay.year,
        gregorianDay.month,
        gregorianDay.day + _offset,
      );
      if (shifted.isBefore(HijriCalendar.minGregorianDay)) {
        _viewYear = HijriCalendar.minYear;
        _viewMonth = 1;
      } else {
        _viewYear = HijriCalendar.maxYear;
        _viewMonth = 12;
      }
      return;
    }
    _viewYear = gregorianDay.year;
    _viewMonth = gregorianDay.month;
  }

  bool get _selectedDayOutOfRange =>
      HijriCalendar.fromGregorian(_selectedDay, offset: _offset) == null;

  /// "Umm al-Qura", or with the manual offset disclosed whenever one
  /// is applied — an offset label must never be attributed purely
  /// to Umm al-Qura.
  String get _ummAlQuraLabel => _offset == 0
      ? 'umm_al_qura'.tr()
      : 'umm_al_qura_with_offset'.tr(
          namedArgs: {'offset': _offset > 0 ? '+$_offset' : '$_offset'},
        );

  Future<void> _loadContext() async {
    final generation = ++_generation;
    final offset = widget.initialOffset ?? await HijriOffsetService.load();
    final result = widget.gateOverride != null
        ? CalendarLocationResult(widget.gateOverride!)
        : widget.snapshotOverride != null
        ? CalendarLocationResult(
            CalendarLocationGate.ready,
            widget.snapshotOverride,
          )
        : await CalendarLocationContext.load();
    if (!mounted || generation != _generation) return;
    final snapshot = result.snapshot;
    setState(() {
      _offset = HijriCalendar.clampOffset(offset);
      _snapshot = snapshot;
      _gate = result.gate;
      _contextLoaded = true;
      _tableMemoKey = null;
      if (snapshot != null && widget.initialToday == null) {
        // "Today" is the day at the prayer location, not the device.
        _today = TimezoneResolver.todayAt(snapshot.ianaTimezone);
      }
      if (!_userNavigated) {
        _selectedDay = _today;
        _syncViewToDay(_today);
        final h = HijriCalendar.fromGregorian(_today, offset: _offset);
        if (h != null) {
          _convYear = h.year;
          _convMonth = h.month;
          _convDay = h.day;
        }
      }
    });
  }

  bool get _gateBlocksTimes =>
      _contextLoaded &&
      _gate != CalendarLocationGate.ready &&
      _gate != CalendarLocationGate.noLocation;

  Future<void> _gatePrimaryAction() async {
    if (_gateBusy) return;
    switch (_gate) {
      case CalendarLocationGate.permissionDeniedForever:
        await Geolocator.openAppSettings();
        return; // resume reloads the gate
      case CalendarLocationGate.serviceDisabled:
        await Geolocator.openLocationSettings();
        return;
      case CalendarLocationGate.permissionDenied:
      case CalendarLocationGate.staleGps:
        setState(() => _gateBusy = true);
        final result = await CalendarLocationContext.refreshWithGps();
        if (!mounted) return;
        setState(() {
          _gateBusy = false;
          _gate = result.gate;
          _snapshot = result.snapshot;
          _tableMemoKey = null;
          if (result.snapshot != null && widget.initialToday == null) {
            _today = TimezoneResolver.todayAt(result.snapshot!.ianaTimezone);
            if (!_userNavigated) {
              _selectedDay = _today;
              _syncViewToDay(_today);
            }
          }
        });
      case CalendarLocationGate.ready:
      case CalendarLocationGate.noLocation:
        return;
    }
  }

  Future<void> _gatePickCity() async {
    await Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamed(Routes.changeLocation);
    if (mounted) _loadContext();
  }

  /// Dedicated accept-permission / update-location gate, like home:
  /// no stored times are shown behind it.
  Widget _locationGateView() {
    final (title, message, actionLabel) = switch (_gate) {
      CalendarLocationGate.staleGps => (
        'calendar_location_stale_title'.tr(),
        'calendar_location_stale_message'.tr(),
        'use_current_location'.tr(),
      ),
      CalendarLocationGate.serviceDisabled => (
        'permission_denied_title'.tr(),
        'location_service_disabled_message'.tr(),
        'permission_denied_open_settings'.tr(),
      ),
      CalendarLocationGate.permissionDeniedForever => (
        'permission_denied_title'.tr(),
        'permission_denied_message'.tr(),
        'permission_denied_open_settings'.tr(),
      ),
      _ => (
        'permission_denied_title'.tr(),
        'permission_denied_message'.tr(),
        'permission_denied_action'.tr(),
      ),
    };
    return CenteredActionView(
      icon: Icons.location_off,
      iconColor: AppColor.textSecondary,
      title: title,
      message: message,
      onRetry: _gateBusy ? () {} : _gatePrimaryAction,
      retryLabel: actionLabel,
      onSecondary: _gateBusy ? null : _gatePickCity,
      secondaryLabel: 'pick_city_manually'.tr(),
    );
  }

  // ── Month navigation ──────────────────────────────────────────────

  bool get _canGoPrev {
    if (_mode == CalendarMode.hijri) {
      return _viewYear > HijriCalendar.minYear || _viewMonth > 1;
    }
    return _viewYear > 1937 || (_viewYear == 1937 && _viewMonth > 3);
  }

  bool get _canGoNext {
    if (_mode == CalendarMode.hijri) {
      return _viewYear < HijriCalendar.maxYear || _viewMonth < 12;
    }
    return _viewYear < 2077 || (_viewYear == 2077 && _viewMonth < 11);
  }

  void _moveMonth(int delta) {
    setState(() {
      _userNavigated = true;
      var y = _viewYear;
      var m = _viewMonth + delta;
      if (m < 1) {
        m = 12;
        y--;
      } else if (m > 12) {
        m = 1;
        y++;
      }
      _viewYear = y;
      _viewMonth = m;
    });
  }

  void _setMode(CalendarMode mode) {
    if (mode == _mode) return;
    setState(() {
      _userNavigated = true;
      // Keep looking at the same stretch of time: anchor on the
      // selected day when it is in view, else the month's first day.
      final anchor = _viewedDays.contains(_selectedDay)
          ? _selectedDay
          : _viewedDays.first;
      _mode = mode;
      _syncViewToDay(anchor);
    });
  }

  List<DateTime> get _viewedDays => _mode == CalendarMode.hijri
      ? HijriCalendar.gregorianDaysOfHijriMonth(
          _viewYear,
          _viewMonth,
          offset: _offset,
        )
      : HijriCalendar.gregorianDaysOfGregorianMonth(_viewYear, _viewMonth);

  String get _viewTitle {
    if (_mode == CalendarMode.hijri) {
      final name = _arabic
          ? HijriCalendar.monthNamesAr[_viewMonth - 1]
          : HijriCalendar.monthNamesEn[_viewMonth - 1];
      return _arabic ? '$name $_viewYear هـ' : '$name $_viewYear AH';
    }
    final name = _arabic
        ? HijriCalendar.gregorianMonthNamesAr[_viewMonth - 1]
        : HijriCalendar.gregorianMonthNamesEn[_viewMonth - 1];
    return '$name $_viewYear';
  }

  // ── Formatting helpers ────────────────────────────────────────────

  static const _weekdaysAr = [
    'الاثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];
  static const _weekdaysEn = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  String _weekdayName(DateTime day) =>
      (_arabic ? _weekdaysAr : _weekdaysEn)[day.weekday - 1];

  String _hijriFull(HijriDateValue h) {
    final name = _arabic
        ? HijriCalendar.monthNamesAr[h.month - 1]
        : HijriCalendar.monthNamesEn[h.month - 1];
    return _arabic
        ? '${h.day} $name ${h.year} هـ'
        : '${h.day} $name ${h.year} AH';
  }

  String _gregorianFull(DateTime d) {
    final name = _arabic
        ? HijriCalendar.gregorianMonthNamesAr[d.month - 1]
        : HijriCalendar.gregorianMonthNamesEn[d.month - 1];
    return '${d.day} $name ${d.year}';
  }

  bool get _use24Hour {
    try {
      return BlocProvider.of<TimeFormatCubit>(context).state.is24Hour;
    } catch (_) {
      return false;
    }
  }

  String _formatTime(String hhmm) {
    final formatted = TimeFormatHelper.format(hhmm, _use24Hour);
    if (!_arabic || _use24Hour) return formatted;
    return formatted.replaceAll(' AM', ' ص').replaceAll(' PM', ' م');
  }

  List<String> get _prayerNames => [
    'fajr'.tr(),
    'sunrise'.tr(),
    'dhuhr'.tr(),
    'asr'.tr(),
    'maghrib'.tr(),
    'isha'.tr(),
  ];

  MonthPrayerTable? get _monthTable {
    final snapshot = _snapshot;
    if (snapshot == null) return null;
    final key =
        '${snapshot.contextKey}|$_mode|$_viewYear-$_viewMonth|off=$_offset'
        '|today=$_today';
    if (_tableMemoKey == key) return _tableMemo;
    final table = MonthPrayerTimesService.build(
      snapshot: snapshot,
      gregorianDays: _viewedDays,
      hijriOffset: _offset,
      todayAtLocation: _today,
    );
    _tableMemoKey = key;
    _tableMemo = table;
    return table;
  }

  // ── Build ─────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColor.surfaceDim,
      appBar: AppBar(
        backgroundColor: AppColor.surfaceDim,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppColor.primaryColor1),
        title: Text(
          'calendar_and_month'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            color: AppColor.onSurface,
            fontSize: 20.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        child: _gateBlocksTimes
            ? _locationGateView()
            : ListView(
                padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 32.h),
                children: [
                  _tabToggle(),
                  SizedBox(height: 16.h),
                  _modeAndNavRow(),
                  SizedBox(height: 12.h),
                  if (_tab == CalendarTab.calendar) ..._calendarSection(),
                  if (_tab == CalendarTab.monthTimes) ..._monthSection(),
                  SizedBox(height: 20.h),
                  _offsetCard(),
                  SizedBox(height: 16.h),
                  _converterCard(),
                ],
              ),
      ),
    );
  }

  Widget _tabToggle() {
    return Container(
      padding: EdgeInsets.all(4.r),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Row(
        children: [
          _toggleButton(
            label: 'calendar'.tr(),
            icon: Icons.calendar_month_outlined,
            selected: _tab == CalendarTab.calendar,
            onTap: () => setState(() => _tab = CalendarTab.calendar),
          ),
          _toggleButton(
            label: 'month_times'.tr(),
            icon: Icons.schedule_outlined,
            selected: _tab == CalendarTab.monthTimes,
            onTap: () => setState(() => _tab = CalendarTab.monthTimes),
          ),
        ],
      ),
    );
  }

  Widget _toggleButton({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Material(
        color: selected ? AppColor.primaryColor1 : Colors.transparent,
        borderRadius: BorderRadius.circular(11.r),
        child: InkWell(
          borderRadius: BorderRadius.circular(11.r),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 10.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 18.sp,
                  color: selected
                      ? AppColor.onPrimary
                      : AppColor.onSurfaceVariant,
                ),
                SizedBox(width: 6.w),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      softWrap: false,
                      style: TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? AppColor.onPrimary
                            : AppColor.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeAndNavRow() {
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8.w,
          runSpacing: 8.h,
          children: [
            _modeChip(
              label: '${'hijri'.tr()} · $_ummAlQuraLabel',
              selected: _mode == CalendarMode.hijri,
              onTap: () => _setMode(CalendarMode.hijri),
            ),
            _modeChip(
              label: 'gregorian'.tr(),
              selected: _mode == CalendarMode.gregorian,
              onTap: () => _setMode(CalendarMode.gregorian),
            ),
          ],
        ),
        SizedBox(height: 8.h),
        Row(
          children: [
            IconButton(
              // In RTL the "previous month" chevron points right.
              icon: Icon(
                _arabic ? Icons.chevron_right : Icons.chevron_left,
                color: _canGoPrev
                    ? AppColor.primaryColor1
                    : AppColor.outlineVariant,
              ),
              onPressed: _canGoPrev ? () => _moveMonth(-1) : null,
            ),
            Expanded(
              child: Text(
                _viewTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w800,
                  color: AppColor.onSurface,
                ),
              ),
            ),
            IconButton(
              icon: Icon(
                _arabic ? Icons.chevron_left : Icons.chevron_right,
                color: _canGoNext
                    ? AppColor.primaryColor1
                    : AppColor.outlineVariant,
              ),
              onPressed: _canGoNext ? () => _moveMonth(1) : null,
            ),
          ],
        ),
      ],
    );
  }

  Widget _modeChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected
          ? AppColor.primaryColor1.withValues(alpha: 0.18)
          : AppColor.surfaceContainer,
      borderRadius: BorderRadius.circular(20.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(20.r),
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20.r),
            border: Border.all(
              color: selected
                  ? AppColor.primaryColor1
                  : AppColor.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: selected
                  ? AppColor.primaryColor1
                  : AppColor.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  // ── Calendar grid ─────────────────────────────────────────────────

  List<Widget> _calendarSection() {
    final days = _viewedDays;
    // Week starts Saturday.
    final leadingBlanks = days.isEmpty ? 0 : (days.first.weekday + 1) % 7;
    final headers = _arabic
        ? const [
            'السبت',
            'الأحد',
            'الاثنين',
            'الثلاثاء',
            'الأربعاء',
            'الخميس',
            'الجمعة',
          ]
        : const ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri'];
    return [
      if (_mode == CalendarMode.hijri && _selectedDayOutOfRange) ...[
        Container(
          padding: EdgeInsets.all(14.r),
          decoration: BoxDecoration(
            color: AppColor.surfaceContainer,
            borderRadius: BorderRadius.circular(14.r),
            border: Border.all(
              color: AppColor.badgeGold.withValues(alpha: 0.5),
            ),
          ),
          child: Text(
            'out_of_range'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: AppColor.badgeGold,
            ),
          ),
        ),
        SizedBox(height: 12.h),
      ],
      Container(
        padding: EdgeInsets.all(12.r),
        decoration: BoxDecoration(
          color: AppColor.surfaceContainer,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(
            color: AppColor.outlineVariant.withValues(alpha: 0.15),
          ),
        ),
        child: Column(
          children: [
            Row(
              children: [
                for (final h in headers)
                  Expanded(
                    child: Text(
                      h,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColor.secondaryColor,
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 8.h),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 0.82,
              ),
              itemCount: leadingBlanks + days.length,
              itemBuilder: (context, index) {
                if (index < leadingBlanks) return const SizedBox.shrink();
                return _dayCell(days[index - leadingBlanks]);
              },
            ),
          ],
        ),
      ),
      SizedBox(height: 16.h),
      _selectedDayCard(),
    ];
  }

  Widget _dayCell(DateTime day) {
    final hijri = HijriCalendar.fromGregorian(day, offset: _offset);
    final isToday = day == _today;
    final isSelected = day == _selectedDay;
    final primary = _mode == CalendarMode.hijri
        ? '${hijri?.day ?? '—'}'
        : '${day.day}';
    final secondary = _mode == CalendarMode.hijri
        ? '${day.day}/${day.month}'
        : '${hijri?.day ?? '—'}';
    return Material(
      color: isToday
          ? AppColor.primaryColor1
          : isSelected
          ? AppColor.surfaceContainerHighest
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(10.r),
        onTap: () => setState(() {
          _userNavigated = true;
          _selectedDay = day;
        }),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10.r),
            border: Border.all(
              color: isSelected && !isToday
                  ? AppColor.primaryColor1
                  : Colors.transparent,
            ),
          ),
          // Scale down at large system text instead of overflowing
          // the fixed-aspect day cell.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  primary,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                    color: isToday
                        ? AppColor.onPrimary
                        : day.weekday == DateTime.friday
                        ? AppColor.badgeGold
                        : AppColor.onSurface,
                  ),
                ),
                Text(
                  secondary,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 9.5.sp,
                    color: isToday
                        ? AppColor.onPrimary.withValues(alpha: 0.75)
                        : AppColor.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  MonthDayTimes? _dayTimes(DateTime day) {
    final snapshot = _snapshot;
    if (snapshot == null) return null;
    return MonthPrayerTimesService.build(
      snapshot: snapshot,
      gregorianDays: [day],
      hijriOffset: _offset,
      todayAtLocation: _today,
    ).days.first;
  }

  Widget _selectedDayCard() {
    final hijri = HijriCalendar.fromGregorian(_selectedDay, offset: _offset);
    final dayTimes = _dayTimes(_selectedDay);
    return Container(
      padding: EdgeInsets.all(16.r),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(
          color: AppColor.outlineVariant.withValues(alpha: 0.15),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_weekdayName(_selectedDay)}'
            '${_selectedDay == _today ? ' · ${'today'.tr()}' : ''}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: AppColor.secondaryColor,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            hijri != null ? _hijriFull(hijri) : 'out_of_range'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 19.sp,
              fontWeight: FontWeight.w800,
              color: AppColor.onSurface,
            ),
          ),
          Text(
            '${_gregorianFull(_selectedDay)} · $_ummAlQuraLabel',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 13.sp,
              color: AppColor.onSurfaceVariant,
            ),
          ),
          if (dayTimes?.times != null) ...[
            SizedBox(height: 12.h),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 14.w,
              runSpacing: 6.h,
              children: [
                for (var i = 0; i < 6; i++)
                  Text(
                    '${_prayerNames[i]} ${_formatTime(dayTimes!.times![i])}',
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 13.sp,
                      color: AppColor.onSurface,
                    ),
                  ),
              ],
            ),
          ],
          SizedBox(height: 12.h),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColor.primaryColor1,
              side: const BorderSide(color: AppColor.primaryColor1),
            ),
            onPressed: () => _shareDay(dayTimes),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: Text('share_day'.tr()),
          ),
        ],
      ),
    );
  }

  void _shareDay(MonthDayTimes? dayTimes) {
    final hijri = HijriCalendar.fromGregorian(_selectedDay, offset: _offset);
    final rows = <List<String>>[
      if (dayTimes?.times != null)
        for (var i = 0; i < 6; i++)
          [_prayerNames[i], _formatTime(dayTimes!.times![i])],
    ];
    showSharePreview(
      context,
      arabic: _arabic,
      pngName: ShareExport.dayPngName,
      pdfName: ShareExport.dayPdfName,
      data: ShareCardData(
        title: hijri != null ? _hijriFull(hijri) : _gregorianFull(_selectedDay),
        subtitleLines: [
          '${_weekdayName(_selectedDay)} · ${_gregorianFull(_selectedDay)}',
        ],
        locationLine: _snapshot?.cityLabel(arabic: _arabic),
        rows: rows,
        footerLines: ['share_footer'.tr()],
      ),
    );
  }

  // ── Month times ───────────────────────────────────────────────────

  List<Widget> _monthSection() {
    if (!_contextLoaded) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: CircularProgressIndicator(color: AppColor.primaryColor1),
          ),
        ),
      ];
    }
    final snapshot = _snapshot;
    if (snapshot == null) {
      return [
        Container(
          padding: EdgeInsets.all(20.r),
          decoration: BoxDecoration(
            color: AppColor.surfaceContainer,
            borderRadius: BorderRadius.circular(16.r),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.location_off_outlined,
                color: AppColor.primaryColor1,
                size: 36,
              ),
              SizedBox(height: 12.h),
              Text(
                'no_location_for_month'.tr(),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'IBMPlexSansArabic',
                  fontSize: 14.sp,
                  height: 1.5,
                  color: AppColor.onSurface,
                ),
              ),
              SizedBox(height: 16.h),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColor.primaryColor1,
                  foregroundColor: AppColor.onPrimary,
                ),
                onPressed: () async {
                  await Navigator.of(
                    context,
                    rootNavigator: true,
                  ).pushNamed(Routes.changeLocation);
                  if (mounted) _loadContext();
                },
                child: Text('choose_location'.tr()),
              ),
            ],
          ),
        ),
      ];
    }

    final table = _monthTable!;
    final city = snapshot.cityLabel(arabic: _arabic);
    return [
      if (city != null)
        Text(
          city,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 16.sp,
            fontWeight: FontWeight.w700,
            color: AppColor.badgeGold,
          ),
        ),
      // Keep Arabic and Latin fragments on separate, bidi-isolated
      // lines so the method/timezone never reorder confusingly.
      Text(
        '$_ummAlQuraLabel · \u2066${snapshot.ianaTimezone}\u2069',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          fontSize: 11.5.sp,
          height: 1.4,
          color: AppColor.textSecondary,
        ),
      ),
      Text(
        '${'calculation_method'.tr()}: \u2066${table.methodName}\u2069',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          fontSize: 11.5.sp,
          height: 1.4,
          color: AppColor.textSecondary,
        ),
      ),
      SizedBox(height: 10.h),
      Container(
        decoration: BoxDecoration(
          color: AppColor.surfaceContainer,
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(
            color: AppColor.outlineVariant.withValues(alpha: 0.15),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16.r),
          // Balanced inner margins on both sides and a flexible
          // column layout sized to the space actually available:
          // all seven columns always fit whole (390px phones and
          // narrower), with cell text scaling down instead of the
          // last column (Isha in RTL) clipping at the edge.
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 10.w),
            child: Column(
              children: [
                _monthRow(['day'.tr(), ..._prayerNames], header: true),
                for (final day in table.days) _monthDayRow(day),
              ],
            ),
          ),
        ),
      ),
      SizedBox(height: 10.h),
      Text(
        'local_calculation_note'.tr(),
        style: TextStyle(
          fontFamily: 'IBMPlexSansArabic',
          fontSize: 11.5.sp,
          height: 1.45,
          color: AppColor.textSecondary,
        ),
      ),
      SizedBox(height: 12.h),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColor.primaryColor1,
          side: const BorderSide(color: AppColor.primaryColor1),
        ),
        onPressed: () => _shareMonth(table),
        icon: const Icon(Icons.share_outlined, size: 18),
        label: Text('share_month'.tr()),
      ),
    ];
  }

  // Shared table geometry: the day column gets a little extra room
  // so it never crowds Fajr, and every cell is separated by a light
  // vertical rule with a horizontal rule under each row.
  static const _monthColumnFlex = [14, 10, 10, 10, 10, 10, 10];

  Widget _monthCell(Widget child, {required int index, bool header = false}) {
    return Expanded(
      flex: _monthColumnFlex[index],
      child: Container(
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(
          horizontal: index == 0 ? 6 : 3,
          vertical: header ? 10 : 7,
        ),
        decoration: BoxDecoration(
          border: index == 0
              ? null
              : BorderDirectional(
                  start: BorderSide(
                    color: AppColor.outlineVariant.withValues(
                      alpha: header ? 0.55 : 0.38,
                    ),
                    width: 0.7,
                  ),
                ),
        ),
        child: child,
      ),
    );
  }

  Widget _monthDayRow(MonthDayTimes day) {
    final primary = _mode == CalendarMode.hijri
        ? '${day.hijriLabel?.day ?? '—'}'
        : '${day.gregorianDay.day}';
    final secondary = _mode == CalendarMode.hijri
        ? '${day.gregorianDay.day}/${day.gregorianDay.month}'
        : '${day.hijriLabel?.day ?? '—'}';
    final isFriday = day.gregorianDay.weekday == DateTime.friday;
    // Friday gets a clear gold wash plus a CLOSED gold frame
    // (top/bottom rules, a leading stripe, and an end rule on the
    // last column's side — Isha in RTL — so the row never looks
    // open at that edge). Today stays the stronger wash, so a
    // Friday that is also today keeps both cues without either
    // swallowing the other.
    final rowColor = day.isToday
        ? AppColor.primaryColor1.withValues(alpha: isFriday ? 0.22 : 0.18)
        : isFriday
        ? AppColor.primaryColor1.withValues(alpha: 0.13)
        : Colors.transparent;
    final fridayRule = BorderSide(
      color: AppColor.primaryColor1.withValues(alpha: 0.75),
      width: 1.1,
    );
    return Container(
      key: isFriday
          ? ValueKey('month-friday-row-${day.gregorianDay.day}')
          : null,
      decoration: BoxDecoration(
        color: rowColor,
        border: isFriday
            ? BorderDirectional(
                start: BorderSide(
                  color: AppColor.primaryColor1.withValues(alpha: 0.9),
                  width: 3.5,
                ),
                // Close the frame on the last column's side (Isha
                // in RTL) — Ahmed: «اقفل الصف».
                end: fridayRule,
                top: fridayRule,
                bottom: fridayRule,
              )
            : Border(
                bottom: BorderSide(
                  color: AppColor.outlineVariant.withValues(alpha: 0.42),
                  width: 0.7,
                ),
              ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _monthCell(
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$primary · $secondary\n${_weekdayName(day.gregorianDay)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 10.5.sp,
                    height: 1.25,
                    fontWeight: day.isToday || isFriday
                        ? FontWeight.w800
                        : FontWeight.w600,
                    color: isFriday ? AppColor.badgeGold : AppColor.onSurface,
                  ),
                ),
              ),
              index: 0,
            ),
            for (var i = 0; i < 6; i++)
              _monthCell(
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    day.times == null ? '—' : _formatTime(day.times![i]),
                    softWrap: false,
                    textAlign: TextAlign.center,
                    // Full Arabic line box (forced strut) so the
                    // time — including the descender tail of «م» —
                    // centres inside the row and never crosses the
                    // Friday frame's bottom rule.
                    strutStyle: StrutStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 11.5.sp,
                      height: 1.35,
                      forceStrutHeight: true,
                    ),
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 11.5.sp,
                      height: 1.35,
                      fontWeight: day.isToday
                          ? FontWeight.w800
                          : isFriday
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: AppColor.onSurface,
                    ),
                  ),
                ),
                index: i + 1,
              ),
          ],
        ),
      ),
    );
  }

  Widget _monthRow(List<String> cells, {required bool header}) {
    return Container(
      decoration: BoxDecoration(
        color: AppColor.surfaceContainerHigh,
        border: Border(
          bottom: BorderSide(
            color: AppColor.primaryColor1.withValues(alpha: 0.55),
            width: 1.2,
          ),
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cells.length; i++)
              _monthCell(
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    cells[i],
                    softWrap: false,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColor.primaryColor1,
                    ),
                  ),
                ),
                index: i,
                header: header,
              ),
          ],
        ),
      ),
    );
  }

  void _shareMonth(MonthPrayerTable table) {
    final rows = <List<String>>[
      for (final day in table.days)
        [
          // Weekday beside the day number in the shared image/PDF
          // (Ahmed: «اظهر ايام الاسبوع علي اليمين»), matching the
          // in-app month table which already shows the weekday.
          '${_weekdayName(day.gregorianDay)} '
              '${_mode == CalendarMode.hijri ? (day.hijriLabel?.day ?? '—') : day.gregorianDay.day}',
          for (var i = 0; i < 6; i++)
            day.times == null ? '—' : _formatTime(day.times![i]),
        ],
    ];
    // Shared image/PDF: no marker for the day it was shared from —
    // only Fridays are distinguished (Ahmed's call). The in-app
    // table keeps its today highlight.
    showSharePreview(
      context,
      arabic: _arabic,
      pngName: ShareExport.monthPngName,
      pdfName: ShareExport.monthPdfName,
      data: ShareCardData(
        isMonth: true,
        title: '${'month_times'.tr()} · $_viewTitle',
        locationLine: _snapshot?.cityLabel(arabic: _arabic),
        headerRow: ['day'.tr(), ..._prayerNames],
        rows: rows,
        fridayRows: {
          for (var i = 0; i < table.days.length; i++)
            if (table.days[i].gregorianDay.weekday == DateTime.friday) i,
        },
        subtitleLines: [
          '$_ummAlQuraLabel · ${'calculation_method'.tr()}: \u2066${table.methodName}\u2069',
        ],
        footerLines: ['share_footer'.tr()],
      ),
    );
  }

  // ── Offset + converter ────────────────────────────────────────────

  Widget _offsetCard() {
    return Container(
      padding: EdgeInsets.all(16.r),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(
          color: AppColor.outlineVariant.withValues(alpha: 0.15),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'hijri_offset'.tr(),
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 15.sp,
              fontWeight: FontWeight.w700,
              color: AppColor.onSurface,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            'hijri_offset_note'.tr(),
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 12.sp,
              height: 1.45,
              color: AppColor.textSecondary,
            ),
          ),
          SizedBox(height: 12.h),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8.w,
            runSpacing: 8.h,
            children: [
              for (
                var v = HijriCalendar.minOffset;
                v <= HijriCalendar.maxOffset;
                v++
              )
                _modeChip(
                  label: v > 0 ? '+$v' : '$v',
                  selected: _offset == v,
                  onTap: () async {
                    setState(() {
                      _offset = v;
                      _tableMemoKey = null;
                      if (!_userNavigated) _syncViewToDay(_today);
                    });
                    try {
                      await HijriOffsetService.save(v);
                    } catch (_) {
                      // Keep the in-session value; persistence failure
                      // must not crash the calendar.
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _converterCard() {
    final convHijri = HijriDateValue(_convYear, _convMonth, _convDay);
    final convGregorian = HijriCalendar.toGregorian(convHijri, offset: _offset);
    final pickedHijri = _convGregorianPicked == null
        ? null
        : HijriCalendar.fromGregorian(_convGregorianPicked!, offset: _offset);
    final monthNames = _arabic
        ? HijriCalendar.monthNamesAr
        : HijriCalendar.monthNamesEn;
    return Container(
      padding: EdgeInsets.all(16.r),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(16.r),
        border: Border.all(
          color: AppColor.outlineVariant.withValues(alpha: 0.15),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'convert_date'.tr(),
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 15.sp,
              fontWeight: FontWeight.w700,
              color: AppColor.onSurface,
            ),
          ),
          if (_offset != 0) ...[
            SizedBox(height: 4.h),
            Text(
              _ummAlQuraLabel,
              style: TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: AppColor.badgeGold,
              ),
            ),
          ],
          SizedBox(height: 12.h),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColor.primaryColor1,
              side: BorderSide(
                color: AppColor.primaryColor1.withValues(alpha: 0.6),
              ),
            ),
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text(
              _convGregorianPicked == null
                  ? 'pick_gregorian_date'.tr()
                  : _gregorianFull(_convGregorianPicked!),
            ),
            onPressed: () async {
              // Clamp: showDatePicker asserts initialDate is inside
              // first/lastDate, and the selected day can sit at or
              // past a range boundary (with an offset label beyond
              // it). Local dates, so no timezone shift at the edges.
              final first = DateTime(1937, 3, 13);
              final last = DateTime(2077, 11, 16);
              final clamped = HijriCalendar.clampGregorianDay(
                _convGregorianPicked ?? _selectedDay,
              );
              final picked = await showDatePicker(
                context: context,
                initialDate: DateTime(clamped.year, clamped.month, clamped.day),
                firstDate: first,
                lastDate: last,
              );
              if (picked != null && mounted) {
                setState(() {
                  _convGregorianPicked = DateTime.utc(
                    picked.year,
                    picked.month,
                    picked.day,
                  );
                });
              }
            },
          ),
          if (_convGregorianPicked != null) ...[
            SizedBox(height: 6.h),
            Text(
              pickedHijri != null
                  ? '= ${_hijriFull(pickedHijri)}'
                  : 'out_of_range'.tr(),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: AppColor.badgeGold,
              ),
            ),
          ],
          SizedBox(height: 16.h),
          Text(
            'hijri_to_gregorian'.tr(),
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: AppColor.onSurfaceVariant,
            ),
          ),
          SizedBox(height: 8.h),
          Row(
            children: [
              Expanded(
                child: _dropdown<int>(
                  value: _convDay,
                  items: [for (var d = 1; d <= 30; d++) d],
                  label: (d) => '$d',
                  onChanged: (v) => setState(() => _convDay = v),
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                flex: 2,
                child: _dropdown<int>(
                  value: _convMonth,
                  items: [for (var m = 1; m <= 12; m++) m],
                  label: (m) => monthNames[m - 1],
                  onChanged: (v) => setState(() => _convMonth = v),
                ),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: _dropdown<int>(
                  value: _convYear,
                  items: [
                    for (
                      var y = HijriCalendar.minYear;
                      y <= HijriCalendar.maxYear;
                      y++
                    )
                      y,
                  ],
                  label: (y) => '$y',
                  onChanged: (v) => setState(() => _convYear = v),
                ),
              ),
            ],
          ),
          SizedBox(height: 6.h),
          Text(
            convGregorian != null
                ? '= ${_weekdayName(convGregorian)} · ${_gregorianFull(convGregorian)}'
                : 'invalid_hijri_date'.tr(),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: AppColor.badgeGold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dropdown<T>({
    required T value,
    required List<T> items,
    required String Function(T) label,
    required ValueChanged<T> onChanged,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10.r),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: AppColor.surfaceContainerHigh,
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            fontSize: 13.sp,
            color: AppColor.onSurface,
          ),
          items: [
            for (final item in items)
              DropdownMenuItem<T>(value: item, child: Text(label(item))),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}
