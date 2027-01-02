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

  /// Test only: replace the context load (deterministic
  /// gate-leak/reload timing). The app route never sets this.
  final Future<CalendarLocationResult> Function()? loadOverride;

  const CalendarScreen({
    super.key,
    this.snapshotOverride,
    this.initialToday,
    this.initialOffset,
    this.initialTab = CalendarTab.calendar,
    this.initialMode = CalendarMode.hijri,
    this.gateOverride,
    this.loadOverride,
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
  bool _sharePreviewOpen = false;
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

  double get _textScale => MediaQuery.textScalerOf(context).scale(1);

  /// ScreenUtil size with a floor/cap so tablet/landscape does not
  /// shrink or balloon table type; the system text scaler still
  /// applies on top (no FittedBox cancelling it in live UI).
  double _cappedSp(double value, double max) =>
      value.sp.clamp(value * 0.92, max).toDouble();

  BoxDecoration _cardDecoration({double radius = 22}) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [AppColor.surfaceContainer, AppColor.surfaceContainerLow],
    ),
    borderRadius: BorderRadius.circular(radius.r),
    border: Border.all(
      color: AppColor.primaryColor1.withValues(
        alpha: AppColor.isDark ? 0.24 : 0.30,
      ),
    ),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: AppColor.isDark ? 0.22 : 0.07),
        blurRadius: 18,
        offset: const Offset(0, 8),
      ),
    ],
  );

  Widget _todayHero() {
    final hijri = HijriCalendar.fromGregorian(_today, offset: _offset);
    final dark = AppColor.isDark;
    return Container(
      key: const ValueKey('calendar-today-hero'),
      padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 16.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: dark
              ? const [Color(0xFF1B315C), Color(0xFF0A1730)]
              : const [Color(0xFFFFF8EA), Color(0xFFF1E2BC)],
        ),
        borderRadius: BorderRadius.circular(26.r),
        border: Border.all(
          color: AppColor.primaryColor1.withValues(alpha: dark ? 0.45 : 0.38),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColor.primaryColor1.withValues(alpha: dark ? 0.14 : 0.12),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 58.r,
            height: 58.r,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColor.primaryColor1.withValues(
                alpha: dark ? 0.16 : 0.14,
              ),
              border: Border.all(
                color: AppColor.primaryColor1.withValues(alpha: 0.55),
              ),
            ),
            child: Icon(
              Icons.nightlight_round,
              color: AppColor.primaryColor1,
              size: 30.sp,
            ),
          ),
          SizedBox(width: 14.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${'today'.tr()} · ${_weekdayName(_today)}',
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: AppColor.primaryColor1,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  hijri != null ? _hijriFull(hijri) : _gregorianFull(_today),
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 21.sp,
                    height: 1.25,
                    fontWeight: FontWeight.w900,
                    color: AppColor.onSurface,
                  ),
                ),
                Text(
                  '${_gregorianFull(_today)} · $_ummAlQuraLabel',
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 12.5.sp,
                    color: AppColor.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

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
    // Gate-leak window closed: the previous snapshot/gate are
    // zeroed BEFORE the async reload, so stale times can never be
    // shown or shared while loading (e.g. resume after permission
    // was revoked or the place changed). An open share preview is
    // invalidated for the same reason — it holds the old place's
    // card.
    if (_sharePreviewOpen && mounted) {
      _sharePreviewOpen = false;
      Navigator.of(context, rootNavigator: true).pop();
    }
    if (_contextLoaded || _snapshot != null) {
      setState(() {
        _snapshot = null;
        _gate = CalendarLocationGate.noLocation;
        _contextLoaded = false;
        _tableMemoKey = null;
        _tableMemo = null;
      });
    } else {
      _snapshot = null;
      _gate = CalendarLocationGate.noLocation;
      _contextLoaded = false;
      _tableMemoKey = null;
      _tableMemo = null;
    }
    final offset = widget.initialOffset ?? await HijriOffsetService.load();
    final result = widget.loadOverride != null
        ? await widget.loadOverride!()
        : widget.gateOverride != null
        ? CalendarLocationResult(widget.gateOverride!)
        : widget.snapshotOverride != null
        ? CalendarLocationResult(
            CalendarLocationGate.ready,
            widget.snapshotOverride,
          )
        : await CalendarLocationContext.load(checkFreshFix: true);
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
        setState(() {
          _gateBusy = true;
          _snapshot = null;
          _tableMemoKey = null;
          _tableMemo = null;
        });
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
      case CalendarLocationGate.timezoneUnresolved:
        // Manual city zone unresolved: picking a city again is the
        // recovery; never fall back to GPS silently.
        await _gatePickCity();
        return;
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

  /// Permission/stale gate for the TIMES sections only. The
  /// calendar grid, Hijri offset and converter are pure calendar
  /// maths and always work; no stored times are shown or shared
  /// behind this card, and opening the calendar never pops a
  /// permission dialog by itself (the button below is the ask).
  Widget _locationGateCard() {
    final (title, message, actionLabel) = switch (_gate) {
      CalendarLocationGate.timezoneUnresolved => (
        'calendar_timezone_unresolved_title'.tr(),
        'calendar_timezone_unresolved_message'.tr(),
        'pick_city_manually'.tr(),
      ),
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
    return Container(
      padding: EdgeInsets.all(20.r),
      decoration: _cardDecoration(),
      child: Column(
        children: [
          Icon(Icons.location_off, color: AppColor.textSecondary, size: 40),
          SizedBox(height: 12.h),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 17.sp,
              fontWeight: FontWeight.w800,
              color: AppColor.onSurface,
            ),
          ),
          SizedBox(height: 8.h),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'IBMPlexSansArabic',
              fontSize: 13.sp,
              height: 1.5,
              color: AppColor.textSecondary,
            ),
          ),
          SizedBox(height: 16.h),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColor.primaryColor1,
              foregroundColor: AppColor.onPrimary,
              minimumSize: const Size(48, 48),
            ),
            onPressed: _gateBusy ? null : _gatePrimaryAction,
            child: Text(actionLabel, textAlign: TextAlign.center),
          ),
          SizedBox(height: 8.h),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _gateBusy ? null : _gatePickCity,
            child: Text('pick_city_manually'.tr(), textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }

  /// Fallback-zone label: the zone was not resolved from this
  /// place's coordinates, so times are approximate and sharing
  /// (image/PDF) is blocked rather than exporting them as the
  /// place's own times.
  Widget _timezoneFallbackBanner() {
    return Container(
      key: const ValueKey('timezone-fallback-banner'),
      padding: EdgeInsets.all(12.r),
      decoration: BoxDecoration(
        color: AppColor.surfaceContainer,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: AppColor.badgeGold.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_outlined,
            color: AppColor.badgeGold,
            size: 20.sp,
          ),
          SizedBox(width: 8.w),
          Expanded(
            child: Text(
              'timezone_fallback_message'.tr(),
              style: TextStyle(
                fontFamily: 'IBMPlexSansArabic',
                fontSize: 12.5.sp,
                height: 1.5,
                color: AppColor.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool get _timezoneIsFallback => _snapshot?.timezoneIsFallback ?? false;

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
        iconTheme: IconThemeData(color: AppColor.primaryColor1),
        title: Text(
          'calendar_and_month'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            color: AppColor.onSurface,
            fontSize: 20.sp,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      body: SafeArea(
        // Tablet/landscape: content is capped and centered instead
        // of stretching edge to edge; phones are unaffected.
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 32),
              children: [
                _todayHero(),
                SizedBox(height: 14.h),
                _tabToggle(),
                SizedBox(height: 16.h),
                _modeAndNavRow(),
                SizedBox(height: 12.h),
                if (_tab == CalendarTab.calendar) ..._calendarSection(),
                if (_tab == CalendarTab.monthTimes)
                  ...(_gateBlocksTimes
                      ? [_locationGateCard()]
                      : _monthSection()),
                SizedBox(height: 20.h),
                _offsetCard(),
                SizedBox(height: 16.h),
                _converterCard(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabToggle() {
    return Container(
      padding: EdgeInsets.all(4.r),
      decoration: _cardDecoration(radius: 18),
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
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: ExcludeSemantics(
          child: Material(
            color: selected ? AppColor.primaryColor1 : Colors.transparent,
            borderRadius: BorderRadius.circular(14.r),
            child: InkWell(
              borderRadius: BorderRadius.circular(14.r),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 10.h, horizontal: 6),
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
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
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
                    ],
                  ),
                ),
              ),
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
              tooltip: 'previous_month'.tr(),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              // In RTL the "previous month" chevron points right.
              icon: Icon(
                _arabic ? Icons.chevron_right : Icons.chevron_left,
                color: _canGoPrev ? AppColor.primaryColor1 : AppColor.outline,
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
              tooltip: 'next_month'.tr(),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(
                _arabic ? Icons.chevron_left : Icons.chevron_right,
                color: _canGoNext ? AppColor.primaryColor1 : AppColor.outline,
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
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: ExcludeSemantics(
        child: Material(
          // Solid gold when selected (like ChipTheme), not a wash.
          color: selected ? AppColor.primaryColor1 : AppColor.surfaceContainer,
          borderRadius: BorderRadius.circular(20.r),
          child: InkWell(
            borderRadius: BorderRadius.circular(20.r),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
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
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'IBMPlexSansArabic',
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? AppColor.onPrimary
                        : AppColor.onSurfaceVariant,
                  ),
                ),
              ),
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
        decoration: _cardDecoration(),
        // Large system text: the week grid grows wider and scrolls
        // horizontally so day numbers stay full-size and whole,
        // instead of wrapping digit-by-digit or being scaled down.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minWidth = _textScale > 1.3 ? 360 * _textScale : 0.0;
            final width = constraints.maxWidth > minWidth
                ? constraints.maxWidth
                : minWidth;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (final h in headers)
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                h,
                                maxLines: 1,
                                softWrap: false,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'IBMPlexSansArabic',
                                  fontSize: 11.sp,
                                  fontWeight: FontWeight.w700,
                                  color: AppColor.primaryColor1,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: 8.h),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      // Row height grows with system text scale; text
                      // is never scaled back down by a FittedBox. Cell
                      // WIDTH cannot reach 48dp on phones at 1.0 (7
                      // columns x 48dp = 336dp before padding, over a
                      // 320-390dp screen) — documented exception;
                      // height is always >= 48dp, and at large text
                      // the scrolled grid gives cells full width.
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                        mainAxisExtent: (62 * _textScale.clamp(1.0, 2.0))
                            .clamp(62.0, 132.0)
                            .toDouble(),
                      ),
                      itemCount: leadingBlanks + days.length,
                      itemBuilder: (context, index) {
                        if (index < leadingBlanks) {
                          return const SizedBox.shrink();
                        }
                        return _dayCell(days[index - leadingBlanks]);
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      SizedBox(height: 16.h),
      _selectedDayCard(),
      if (_gateBlocksTimes) ...[SizedBox(height: 16.h), _locationGateCard()],
    ];
  }

  Widget _dayCell(DateTime day) {
    final hijri = HijriCalendar.fromGregorian(day, offset: _offset);
    final isToday = day == _today;
    final isSelected = day == _selectedDay;
    final isFriday = day.weekday == DateTime.friday;
    final primary = _mode == CalendarMode.hijri
        ? '${hijri?.day ?? '—'}'
        : '${day.day}';
    final secondary = _mode == CalendarMode.hijri
        ? '${day.day}/${day.month}'
        : '${hijri?.day ?? '—'}';
    final semanticsLabel = [
      _weekdayName(day),
      if (hijri != null) _hijriFull(hijri),
      _gregorianFull(day),
      if (isFriday) 'friday_label'.tr(),
      if (isToday) 'today'.tr(),
      if (isSelected) 'selected'.tr(),
    ].join(' · ');
    return Semantics(
      button: true,
      selected: isSelected,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: Material(
          color: isToday
              ? AppColor.primaryColor1
              : isSelected
              ? AppColor.surfaceContainerHighest
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14.r),
          child: InkWell(
            borderRadius: BorderRadius.circular(14.r),
            onTap: () => setState(() {
              _userNavigated = true;
              _selectedDay = day;
            }),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14.r),
                border: Border.all(
                  color: isSelected && !isToday
                      ? AppColor.primaryColor1
                      : Colors.transparent,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    primary,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: _cappedSp(16, 20),
                      fontWeight: FontWeight.w700,
                      color: isToday
                          ? AppColor.onPrimary
                          : isFriday
                          ? AppColor.badgeGold
                          : AppColor.onSurface,
                    ),
                  ),
                  Text(
                    secondary,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: _cappedSp(9.5, 12),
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
      decoration: _cardDecoration(),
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
          if (!_gateBlocksTimes &&
              dayTimes?.times != null &&
              _timezoneIsFallback) ...[
            SizedBox(height: 12.h),
            _timezoneFallbackBanner(),
          ],
          if (!_gateBlocksTimes && dayTimes?.times != null) ...[
            SizedBox(height: 12.h),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 14.w,
              runSpacing: 6.h,
              children: [
                for (var i = 0; i < 6; i++)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10.w,
                      vertical: 7.h,
                    ),
                    decoration: BoxDecoration(
                      color: AppColor.primaryColor1.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(999.r),
                      border: Border.all(
                        color: AppColor.primaryColor1.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Text(
                      '${_prayerNames[i]} ${_formatTime(dayTimes!.times![i])}',
                      style: TextStyle(
                        fontFamily: 'IBMPlexSansArabic',
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: AppColor.onSurface,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          // No location / uncalculable day: no share button at all
          // instead of sharing an empty date card.
          if (!_gateBlocksTimes && dayTimes?.times != null) ...[
            SizedBox(height: 12.h),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColor.primaryColor1,
                side: BorderSide(color: AppColor.primaryColor1),
                minimumSize: const Size(48, 48),
              ),
              // Fallback zone: share (image/PDF) blocked, not
              // silently exported as this place's times.
              onPressed: _timezoneIsFallback ? null : () => _shareDay(dayTimes),
              icon: const Icon(Icons.share_outlined, size: 18),
              label: Text('share_day'.tr()),
            ),
          ],
        ],
      ),
    );
  }

  /// Tracked share preview: [_loadContext] pops it if the gate/
  /// place changes underneath, so a stale card can never be sent.
  Future<void> _openSharePreview({
    required ShareCardData data,
    required String pngName,
    required String pdfName,
  }) async {
    if (_timezoneIsFallback) return; // never export fallback times
    _sharePreviewOpen = true;
    try {
      await showSharePreview(
        context,
        arabic: _arabic,
        pngName: pngName,
        pdfName: pdfName,
        data: data,
      );
    } finally {
      _sharePreviewOpen = false;
    }
  }

  void _shareDay(MonthDayTimes? dayTimes) {
    if (_snapshot == null || dayTimes?.times == null || _timezoneIsFallback) {
      return;
    }
    final hijri = HijriCalendar.fromGregorian(_selectedDay, offset: _offset);
    final rows = <List<String>>[
      if (dayTimes?.times != null)
        for (var i = 0; i < 6; i++)
          [_prayerNames[i], _formatTime(dayTimes!.times![i])],
    ];
    _openSharePreview(
      pngName: ShareExport.dayPngName,
      pdfName: ShareExport.dayPdfName,
      data: ShareCardData(
        title: hijri != null ? _hijriFull(hijri) : _gregorianFull(_selectedDay),
        subtitleLines: [
          '${_weekdayName(_selectedDay)} · ${_gregorianFull(_selectedDay)}',
        ],
        locationLine: _snapshot?.cityLabel(arabic: _arabic),
        methodLine: _snapshot == null
            ? null
            : '${'calculation_method'.tr()}: '
                  '\u2066${MonthPrayerTimesService.build(snapshot: _snapshot!, gregorianDays: [_selectedDay], hijriOffset: _offset, todayAtLocation: _today).methodName}\u2069',
        rows: rows,
        footerLines: ['share_footer'.tr()],
      ),
    );
  }

  // ── Month times ───────────────────────────────────────────────────

  List<Widget> _monthSection() {
    if (!_contextLoaded) {
      return [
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
              Icon(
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
        // The IANA zone name is a clock setting, never displayed or
        // shared as a place label (manual or GPS).
        _ummAlQuraLabel,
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
      if (snapshot.timezoneIsFallback) ...[
        SizedBox(height: 10.h),
        _timezoneFallbackBanner(),
      ],
      SizedBox(height: 10.h),
      Container(
        decoration: _cardDecoration(),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22.r),
          // Balanced inner margins on both sides and a flexible
          // column layout sized to the space actually available:
          // all seven columns always fit whole (390px phones and
          // narrower), with cell text scaling down instead of the
          // last column (Isha in RTL) clipping at the edge.
          // Large system text: the table grows wider and scrolls
          // horizontally with full-size numbers, instead of a
          // FittedBox shrinking the text back down. At 1.0 it fits
          // the available width exactly as before.
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Responsive fit: at normal text scale the table
              // ALWAYS fits the available width (all seven columns
              // visible, Maghrib/Isha included) — the old fixed
              // 560dp minimum forced horizontal scrolling on every
              // phone and hid the last columns off-screen. Only
              // large system text (>1.3) grows the table and
              // scrolls, keeping numbers full-size.
              final minWidth = _textScale > 1.3
                  ? 560 * (_textScale / 1.3).clamp(1.0, 1.6)
                  : 0.0;
              final width = constraints.maxWidth > minWidth
                  ? constraints.maxWidth
                  : minWidth;
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        _monthRow(['day'.tr(), ..._prayerNames], header: true),
                        for (final day in table.days) _monthDayRow(day),
                      ],
                    ),
                  ),
                ),
              );
            },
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
          side: BorderSide(color: AppColor.primaryColor1),
          minimumSize: const Size(48, 48),
        ),
        onPressed: snapshot.timezoneIsFallback
            ? null
            : () => _shareMonth(table),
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
    final rowLabel = [
      _weekdayName(day.gregorianDay),
      if (day.hijriLabel != null) _hijriFull(day.hijriLabel!),
      _gregorianFull(day.gregorianDay),
      if (isFriday) 'friday_label'.tr(),
      if (day.isToday) 'today'.tr(),
      if (day.times != null)
        for (var i = 0; i < 6; i++)
          '${_prayerNames[i]} ${_formatTime(day.times![i])}',
    ].join(' · ');
    return Semantics(
      label: rowLabel,
      child: ExcludeSemantics(
        child: Container(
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
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$primary · $secondary',
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'IBMPlexSansArabic',
                            fontSize: _cappedSp(10.5, 13),
                            height: 1.25,
                            fontWeight: day.isToday || isFriday
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: isFriday
                                ? AppColor.badgeGold
                                : AppColor.onSurface,
                          ),
                        ),
                      ),
                      // Longest weekday (الأربعاء / Wednesday) scales
                      // down on one line instead of wrapping mid-word
                      // in the narrow day column at 320dp.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _weekdayName(day.gregorianDay),
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'IBMPlexSansArabic',
                            fontSize: _cappedSp(10.5, 13),
                            height: 1.25,
                            fontWeight: day.isToday || isFriday
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: isFriday
                                ? AppColor.badgeGold
                                : AppColor.onSurface,
                          ),
                        ),
                      ),
                    ],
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
                          fontSize: _cappedSp(11.5, 14),
                          height: 1.35,
                          forceStrutHeight: true,
                        ),
                        style: TextStyle(
                          fontFamily: 'IBMPlexSansArabic',
                          fontSize: _cappedSp(11.5, 14),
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
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'IBMPlexSansArabic',
                      fontSize: _cappedSp(11.5, 14),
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
    if (_timezoneIsFallback || table.timezoneIsFallback) return;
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
    _openSharePreview(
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
        subtitleLines: [_ummAlQuraLabel],
        methodLine:
            '${'calculation_method'.tr()}: \u2066${table.methodName}\u2069',
        footerLines: ['share_footer'.tr()],
      ),
    );
  }

  // ── Offset + converter ────────────────────────────────────────────

  Widget _offsetCard() {
    return Container(
      padding: EdgeInsets.all(16.r),
      decoration: _cardDecoration(),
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
      decoration: _cardDecoration(),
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
          // Large system text: fields stack full-width so month
          // names stay whole instead of squeezing into thirds.
          if (_textScale > 1.3)
            Column(
              children: [
                _dropdown<int>(
                  semanticsLabel: 'converter_day'.tr(),
                  value: _convDay,
                  items: [for (var d = 1; d <= 30; d++) d],
                  label: (d) => '$d',
                  onChanged: (v) => setState(() => _convDay = v),
                ),
                SizedBox(height: 8.h),
                _dropdown<int>(
                  semanticsLabel: 'converter_month'.tr(),
                  value: _convMonth,
                  items: [for (var m = 1; m <= 12; m++) m],
                  label: (m) => monthNames[m - 1],
                  onChanged: (v) => setState(() => _convMonth = v),
                ),
                SizedBox(height: 8.h),
                _dropdown<int>(
                  semanticsLabel: 'converter_year'.tr(),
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
              ],
            )
          else
            Row(
              children: [
                Expanded(
                  child: _dropdown<int>(
                    semanticsLabel: 'converter_day'.tr(),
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
                    semanticsLabel: 'converter_month'.tr(),
                    value: _convMonth,
                    items: [for (var m = 1; m <= 12; m++) m],
                    label: (m) => monthNames[m - 1],
                    onChanged: (v) => setState(() => _convMonth = v),
                  ),
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: _dropdown<int>(
                    semanticsLabel: 'converter_year'.tr(),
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
    required String semanticsLabel,
    required T value,
    required List<T> items,
    required String Function(T) label,
    required ValueChanged<T> onChanged,
  }) {
    return Semantics(
      label: semanticsLabel,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsets.symmetric(horizontal: 10.w),
        decoration: BoxDecoration(
          color: AppColor.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14.r),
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
      ),
    );
  }
}
