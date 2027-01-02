import 'dart:async';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/core/calendar/hijri_calendar.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/core/extensions/time_format_helper.dart';
import 'package:mosques_app/core/routing/routes.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_cubit.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_states.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_countdown_logic.dart';
import 'package:mosques_app/features/worship/worship_store.dart';

/// Home (Ahmed 2027-01-02, reference design): dark navy + gold,
/// greeting, Hijri/Gregorian + location, current-prayer hexagon
/// card with countdown/progress beside a mosque arch, sunrise/
/// maghrib chips, prayer timeline with the current prayer lit,
/// quick actions. NO scroll: one fixed 390x712 canvas scaled by
/// FittedBox to every device, identical layout everywhere.
class LoadedView extends StatefulWidget {
  final AladhanPrayerTimesModel prayerTimes;
  final List<PrayerModel> prayers;

  /// Test/screenshot hooks only; production uses location time.
  final DateTime? nowOverride;
  final String? locationLabel;

  const LoadedView({
    super.key,
    required this.prayerTimes,
    required this.prayers,
    this.nowOverride,
    this.locationLabel,
  });

  static const designSize = Size(390, 752);

  @override
  State<LoadedView> createState() => _LoadedViewState();
}

/// Home palette follows app theme (dark navy/gold, light cream/gold).
Color _hc(int dark, int light) => Color(AppColor.isDark ? dark : light);

Color get _navy => _hc(0xFF050D1D, 0xFFF7F0DE);
Color get _card => _hc(0xFF0C1830, 0xFFFFFBF2);
Color get _card2 => _hc(0xFF101F3C, 0xFFF3E9D2);
Color get _gold => _hc(0xFFD9B36A, 0xFF7A5C14);
Color get _goldLight => _hc(0xFFF0D9A0, 0xFF7A5C14);
Color get _muted => _hc(0xFF9AA7BF, 0xFF5A6B84);

class _LoadedViewState extends State<LoadedView> with WidgetsBindingObserver {
  Timer? _timer;
  late DateTime _now;
  Map<String, PrayerRecordKind> _recorded = {};
  StreamSubscription<BottomNavState>? _navSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _now = _locationNow();
    _loadRecorded();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = _locationNow();
      // Midnight rollover while Home stays alive in the tab stack:
      // yesterday's recorded ticks must not linger into the new day.
      final dayChanged = worshipDayKey(now) != worshipDayKey(_now);
      setState(() => _now = now);
      if (dayChanged) _loadRecorded();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tab return: IndexedStack keeps this state alive, so returning
    // to Home never re-runs initState. Prayers recorded on the
    // worship tab / lock screen must show up here immediately.
    if (_navSub != null) return;
    try {
      _navSub = context.read<BottomNavCubit>().stream.listen((state) {
        if (state is BottomNavChanged && state.index == 0 && mounted) {
          _now = _locationNow();
          _loadRecorded();
        }
      });
    } catch (_) {
      // Standalone (tests/previews): no bottom-nav ancestor.
    }
  }

  @override
  void didUpdateWidget(LoadedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (worshipDayKey(oldWidget.prayerTimes.date) !=
        worshipDayKey(widget.prayerTimes.date)) {
      _now = _locationNow();
      _loadRecorded();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // Recorded while backgrounded (lock screen «صليت», widget):
      // refresh instead of showing the pre-background snapshot.
      setState(() => _now = _locationNow());
      _loadRecorded();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _navSub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadRecorded() async {
    final kinds = await WorshipStore.loadKinds();
    if (!mounted) return;
    // Key by location "now", not prayerTimes.date: just after
    // midnight the cubit may still hold yesterday's times, but
    // recorded ticks belong to the new day.
    setState(() => _recorded = kinds[worshipDayKey(_now)] ?? {});
  }

  /// More is a bottom-nav tab (index 4), not a pushed page:
  /// pushing Routes.more stacked a whole second BottomNavScreen
  /// landing back on Home. Switch tabs; only fall back to the
  /// route when there is no nav ancestor (tests/previews).
  void _goMore() {
    try {
      context.read<BottomNavCubit>().changeTab(4);
    } catch (_) {
      Navigator.of(context, rootNavigator: true).pushNamed(Routes.more);
    }
  }

  /// Push a page and refresh recorded ticks on return (the user
  /// may have recorded prayers on the worship screen).
  Future<void> _push(String route) async {
    await Navigator.of(context, rootNavigator: true).pushNamed(route);
    if (mounted) _loadRecorded();
  }

  DateTime _locationNow() {
    if (widget.nowOverride != null) return widget.nowOverride!;
    try {
      return TimezoneResolver.nowAt(widget.prayerTimes.ianaTimezone);
    } catch (_) {
      return DateTime.now();
    }
  }

  @override
  Widget build(BuildContext context) {
    final use24 = context.watch<TimeFormatCubit>().state.is24Hour;
    final ar = context.locale.languageCode == 'ar';
    final t = widget.prayerTimes;
    final keys = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];
    final times = [t.fajr, t.dhuhr, t.asr, t.maghrib, t.isha];
    final snap = computePrayerCountdown(times: times, now: _now);
    final currentKey = keys[snap.currentIndex];
    final nextKey = keys[snap.nextIndex];
    // Elapsed fraction of the current prayer period.
    final total = _periodMinutes(times, snap);
    final remainMin = snap.remaining.inSeconds / 60;
    final progress = total <= 0 ? 0.0 : (1 - remainMin / total).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.7),
          radius: 1.4,
          colors: [_hc(0xFF0D1E3D, 0xFFFBF5E6), _navy],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: GlassNavBar.clearance(context)),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Fill the full available height on every device: the
            // design canvas height follows the screen aspect ratio,
            // so no empty band is left above the nav bar.
            final designHeight =
                (LoadedView.designSize.width *
                        constraints.maxHeight /
                        constraints.maxWidth)
                    .clamp(792.0, 910.0);
            return FittedBox(
              fit: BoxFit.contain,
              alignment: Alignment.center,
              // Fixed design canvas: FittedBox already scales the
              // whole layout to the device. Letting the system
              // text scaler grow fonts inside the fixed-height
              // hero/timeline overflowed it (87px at 1.3), so the
              // canvas pins text scale to 1.0; every other screen
              // still honours large text.
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.noScaling),
                child: SizedBox(
                  width: LoadedView.designSize.width,
                  height: designHeight,
                  // Reference layout is fixed LTR geometry (menu left,
                  // arch right, timeline rail left) with Arabic text.
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          const SizedBox(height: 6),
                          _header(context, ar),
                          const SizedBox(height: 9),
                          _dateLocation(ar),
                          const SizedBox(height: 9),
                          _hero(ar, use24, currentKey, nextKey, snap, progress),
                          const SizedBox(height: 9),
                          _timeline(ar, use24, currentKey),
                          const SizedBox(height: 9),
                          _quickActions(context, ar),
                          const SizedBox(height: 9),
                          Expanded(child: _richStrip(context, ar)),
                          const SizedBox(height: 9),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Rich bottom strip filling the remaining height: time-aware
  /// morning/evening adhkar + worship tracking entry.
  Widget _richStrip(BuildContext context, bool ar) {
    final morning = _now.hour >= 4 && _now.hour < 15;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 1,
          child: _richCard(
            context,
            icon: morning ? Icons.wb_sunny_outlined : Icons.nightlight_round,
            title: ar
                ? (morning ? 'أذكار الصباح' : 'أذكار المساء')
                : (morning ? 'Morning Adhkar' : 'Evening Adhkar'),
            subtitle: ar
                ? (morning
                      ? 'أصبحنا وأصبح الملك لله'
                      : 'أمسينا وأمسى الملك لله')
                : (morning ? 'Start your morning' : 'End your day'),
            route: Routes.adhkar,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 1,
          child: _richCard(
            context,
            icon: Icons.fact_check_outlined,
            title: ar ? 'متابعة العبادة' : 'Worship Tracking',
            subtitle: ar ? 'الخمس أولًا' : 'Your five prayers first',
            route: Routes.worship,
          ),
        ),
      ],
    );
  }

  Widget _richCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String route,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _push(route),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _hc(0xFF14264C, 0xFFFFFDF7),
                _hc(0xFF0A1730, 0xFFF7F0DE),
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _gold.withValues(alpha: .35)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _gold.withValues(alpha: .4)),
                ),
                child: Icon(icon, color: _gold, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _hc(0xFFEDE6D4, 0xFF16284A),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _goldLight, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, color: _muted, size: 13),
            ],
          ),
        ),
      ),
    );
  }

  int _periodMinutes(List<String> times, PrayerCountdownSnapshot snap) {
    int mins(String s) =>
        int.parse(s.substring(0, 2)) * 60 + int.parse(s.substring(3, 5));
    var start = mins(times[snap.currentIndex]);
    var end = mins(times[snap.nextIndex]);
    if (end <= start) end += 24 * 60;
    return end - start;
  }

  Widget _header(BuildContext context, bool ar) {
    return Row(
      children: [
        _circleBtn(Icons.menu_rounded, _goMore),
        Expanded(
          child: Column(
            children: [
              Text(
                ar ? 'السلام عليكم' : 'As-salamu alaykum',
                style: TextStyle(color: _muted, fontSize: 13),
              ),
              Text(
                ar ? 'مسجدي' : 'Masjedy',
                style: TextStyle(
                  color: _gold,
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 44,
                    height: 1,
                    color: _gold.withValues(alpha: .55),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.diamond, size: 7, color: _gold),
                  ),
                  Container(
                    width: 44,
                    height: 1,
                    color: _gold.withValues(alpha: .55),
                  ),
                ],
              ),
            ],
          ),
        ),
        Stack(
          children: [
            _circleBtn(
              Icons.notifications_none_rounded,
              () => _push(Routes.prayerSettings),
            ),
            PositionedDirectional(
              end: 9,
              top: 9,
              child: CircleAvatar(radius: 3.5, backgroundColor: _gold),
            ),
          ],
        ),
      ],
    );
  }

  Widget _circleBtn(IconData icon, VoidCallback onTap) => Material(
    color: _card2,
    shape: CircleBorder(side: BorderSide(color: _hc(0xFF22345A, 0xFFD8C9A3))),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: 42,
        height: 42,
        child: Icon(icon, color: _hc(0xFFE8E2D2, 0xFF16284A), size: 20),
      ),
    ),
  );

  String _location(bool ar) {
    if (widget.locationLabel != null) return widget.locationLabel!;
    final tz = widget.prayerTimes.ianaTimezone;
    final city = tz.contains('/')
        ? tz.split('/').last.replaceAll('_', ' ')
        : tz;
    const arCities = {
      'Kuwait': 'مدينة الكويت، الكويت',
      'Cairo': 'القاهرة، مصر',
      'Riyadh': 'الرياض، السعودية',
      'Dubai': 'دبي، الإمارات',
      'Doha': 'الدوحة، قطر',
      'Manama': 'المنامة، البحرين',
      'Muscat': 'مسقط، عُمان',
    };
    return ar ? (arCities[city] ?? city) : city;
  }

  Widget _dateLocation(bool ar) {
    final d = widget.prayerTimes.date;
    final h = HijriCalendar.fromGregorian(d);
    final weekdaysAr = [
      'الاثنين',
      'الثلاثاء',
      'الأربعاء',
      'الخميس',
      'الجمعة',
      'السبت',
      'الأحد',
    ];
    final weekdaysEn = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final hijri = h == null
        ? ''
        : ar
        ? '${h.year} هـ ${weekdaysAr[d.weekday - 1]}، ${h.day} ${HijriCalendar.monthNamesAr[h.month - 1]}'
        : '${weekdaysEn[d.weekday - 1]}, ${h.day} ${HijriCalendar.monthNamesEn[h.month - 1]} ${h.year} AH';
    final greg = ar
        ? '${d.day} ${HijriCalendar.gregorianMonthNamesAr[d.month - 1]} ${d.year} م'
        : '${HijriCalendar.gregorianMonthNamesEn[d.month - 1]} ${d.day}, ${d.year}';
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: _card.withValues(alpha: .75),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _hc(0xFF1D2E52, 0xFFCBBD93)),
      ),
      child: Row(
        children: [
          Icon(Icons.calendar_month_outlined, color: _gold, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hijri,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _hc(0xFFEDE6D4, 0xFF16284A),
                    fontSize: 12.5,
                  ),
                ),
                Text(greg, style: TextStyle(color: _muted, fontSize: 11.5)),
              ],
            ),
          ),
          Container(width: 1, height: 30, color: _hc(0xFF22345A, 0xFFD8C9A3)),
          const SizedBox(width: 12),
          Icon(Icons.location_on_outlined, color: _gold, size: 20),
          const SizedBox(width: 5),
          Text(
            _location(ar),
            style: TextStyle(color: _hc(0xFFEDE6D4, 0xFF16284A), fontSize: 13),
          ),
          Icon(Icons.chevron_right_rounded, color: _muted, size: 18),
        ],
      ),
    );
  }

  Widget _hero(
    bool ar,
    bool use24,
    String currentKey,
    String nextKey,
    PrayerCountdownSnapshot snap,
    double progress,
  ) {
    final t = widget.prayerTimes;
    final r = snap.remaining;
    String two(int v) => v.toString().padLeft(2, '0');
    return SizedBox(
      height: 202,
      child: Stack(
        children: [
          // Mosque arch (end side).
          PositionedDirectional(
            end: 0,
            top: 0,
            width: 142,
            height: 202,
            child: ClipPath(
              clipper: _ArchClipper(),
              child: CustomPaint(
                painter: _MosqueArchPainter(
                  scene: homeArchSceneFor(currentKey),
                  progress: progress,
                ),
              ),
            ),
          ),
          // Hexagon current-prayer card (start side, overlapping).
          PositionedDirectional(
            start: 0,
            top: 0,
            width: 232,
            height: 202,
            child: ClipPath(
              clipper: _HexagonClipper(),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      _hc(0xFF16294E, 0xFFF1E7CF),
                      _hc(0xFF081426, 0xFFF3E9D2),
                    ],
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(34, 8, 26, 8),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .35),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _hc(0xFF2A3E66, 0xFFC9B586)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircleAvatar(
                            radius: 3.5,
                            backgroundColor: Color(0xFF3DDC84),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'now_praying'.tr(),
                            style: TextStyle(color: _muted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          switch (currentKey) {
                            'fajr' => Icons.wb_twilight,
                            'dhuhr' || 'asr' => Icons.wb_sunny,
                            'maghrib' => Icons.wb_twilight,
                            _ => Icons.nightlight_round,
                          },
                          color: _goldLight,
                          size: 20,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          currentKey.tr(),
                          style: TextStyle(
                            color: _hc(0xFFFFFFFF, 0xFF16284A),
                            fontSize: 34,
                            fontWeight: FontWeight.w700,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      ar
                          ? 'متبقي لـ${nextKey.tr()}'
                          : 'Remaining to ${nextKey.tr()}',
                      style: TextStyle(color: _muted, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        '${two(r.inHours)} : ${two(r.inMinutes % 60)} : ${two(r.inSeconds % 60)}',
                        style: TextStyle(
                          color: _goldLight,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (final s
                              in ar
                                  ? ['ساعة', 'دقيقة', 'ثانية']
                                  : ['hour', 'min', 'sec'])
                            Text(
                              s,
                              style: TextStyle(color: _muted, fontSize: 10.5),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          ar ? 'مضى من الوقت' : 'Elapsed',
                          style: TextStyle(color: _muted, fontSize: 11.5),
                        ),
                        const SizedBox(width: 8),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            '${two(snap.elapsed.inHours)}:${two(snap.elapsed.inMinutes % 60)}:${two(snap.elapsed.inSeconds % 60)}',
                            style: TextStyle(
                              color: _goldLight,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 6,
                        backgroundColor: _hc(0xFF22345A, 0xFFD8C9A3),
                        valueColor: AlwaysStoppedAnimation(_gold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          PositionedDirectional(
            start: 0,
            top: 0,
            width: 232,
            height: 202,
            child: IgnorePointer(
              child: CustomPaint(painter: _HexagonRimPainter()),
            ),
          ),
          // Sunrise / Maghrib chips under the arch.
          PositionedDirectional(
            end: 0,
            bottom: 0,
            child: Row(
              children: [
                _chip(
                  'sunrise'.tr(),
                  TimeFormatHelper.format(t.sunrise, use24),
                  Icons.wb_twilight,
                ),
                const SizedBox(width: 8),
                _chip(
                  'maghrib'.tr(),
                  TimeFormatHelper.format(t.maghrib, use24),
                  Icons.nightlight_round,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, String time, IconData icon) => Container(
    width: 67,
    padding: const EdgeInsets.symmetric(vertical: 7),
    decoration: BoxDecoration(
      color: _card.withValues(alpha: .92),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _hc(0xFF22345A, 0xFFD8C9A3)),
    ),
    child: Column(
      children: [
        Icon(icon, color: _gold, size: 14),
        Text(label, style: TextStyle(color: _muted, fontSize: 11)),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            time,
            style: TextStyle(
              color: _hc(0xFFFFFFFF, 0xFF16284A),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _timeline(bool ar, bool use24, String currentKey) {
    final t = widget.prayerTimes;
    final rows = <(String, String, IconData)>[
      ('fajr', t.fajr, Icons.wb_twilight),
      ('sunrise', t.sunrise, Icons.wb_sunny_outlined),
      ('dhuhr', t.dhuhr, Icons.wb_sunny),
      ('asr', t.asr, Icons.wb_sunny),
      ('maghrib', t.maghrib, Icons.wb_twilight),
      ('isha', t.isha, Icons.nightlight_round),
    ];
    final nowText = TimeFormatHelper.format(
      '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}',
      use24,
    );
    return Container(
      height: 212,
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      decoration: BoxDecoration(
        color: _card.withValues(alpha: .65),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _hc(0xFF1A2B4D, 0xFFE7DCC0)),
      ),
      child: Stack(
        children: [
          // Timeline rail + now circle on the left, like the reference.
          Positioned(
            left: 64,
            top: 16,
            bottom: 16,
            child: Container(width: 1.5, color: _hc(0xFF3A4E78, 0xFFB7A678)),
          ),
          Positioned(
            left: 0,
            top: 72,
            child: Container(
              width: 72,
              height: 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _hc(0xFF0A1730, 0xFFF7F0DE),
                border: Border.all(
                  color: _hc(0xFF2A3E66, 0xFFC9B586),
                  width: 2,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.schedule, color: _muted, size: 13),
                  Text(
                    ar ? 'الوقت الآن' : 'Now',
                    style: TextStyle(color: _muted, fontSize: 9.5),
                  ),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      nowText,
                      style: TextStyle(
                        color: _hc(0xFFFFFFFF, 0xFF16284A),
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 82),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final (key, time, icon) in rows)
                  _timelineRow(ar, use24, key, time, icon, key == currentKey),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _timelineRow(
    bool ar,
    bool use24,
    String key,
    String time,
    IconData icon,
    bool active,
  ) {
    final recorded = _recorded[key];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('home-prayer-$key'),
        borderRadius: BorderRadius.circular(18),
        onTap: key == 'sunrise' ? null : () => _tapPrayer(ar, key, time),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            // Active gradient stays dark enough for white text at
            // every point (>=4.5:1): the old pale end (0xFFC9A355)
            // gave white/goldLight/recorded labels 1.2-2.4:1.
            gradient: active
                ? const LinearGradient(
                    colors: [Color(0xFF5E470E), Color(0xFF7A5C14)],
                  )
                : null,
            color: active ? null : _card2.withValues(alpha: .8),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: active
                  ? const Color(0xFFD9B36A)
                  : _hc(0xFF1D2E52, 0xFFCBBD93),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: active
                      ? Colors.black.withValues(alpha: .25)
                      : _hc(0xFF16294E, 0xFFF1E7CF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  size: 15,
                  color: active ? Colors.white : _gold,
                ),
              ),
              const SizedBox(width: 8),
              // Flexible: active row carries Current + recorded
              // pills; the name must shrink, never overflow.
              Flexible(
                child: Text(
                  key.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? Colors.white : _hc(0xFFEDE6D4, 0xFF16284A),
                    fontSize: 14.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              const Spacer(),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  TimeFormatHelper.format(time, use24),
                  style: TextStyle(
                    color: active ? Colors.white : _hc(0xFFD8DEEA, 0xFF2A3A55),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (active) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .65),
                    ),
                  ),
                  child: Text(
                    ar ? 'الحالية' : 'Current',
                    style: const TextStyle(color: Colors.white, fontSize: 10.5),
                  ),
                ),
              ],
              if (recorded != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: active
                      ? BoxDecoration(
                          color: Colors.black.withValues(alpha: .35),
                          borderRadius: BorderRadius.circular(12),
                        )
                      : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle,
                        size: 15,
                        color: recorded == PrayerRecordKind.qada
                            ? (active
                                  ? const Color(0xFFFFCC99)
                                  : _hc(0xFFE8A87C, 0xFF9A4A12))
                            : (active
                                  ? const Color(0xFF7CFC9A)
                                  : _hc(0xFF3DDC84, 0xFF14632E)),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        recorded == PrayerRecordKind.qada
                            ? (ar ? 'قضاء' : 'Qada')
                            : (ar ? 'في وقتها' : 'On time'),
                        style: TextStyle(
                          color: active ? Colors.white : _goldLight,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Tapping a prayer whose time has passed asks: prayed on
  /// time, or qada? (Ahmed 2027-01-02.) Future prayers cannot
  /// be recorded yet.
  Future<void> _tapPrayer(bool ar, String key, String time) async {
    final d = widget.prayerTimes.date;
    final at = DateTime(
      d.year,
      d.month,
      d.day,
      int.parse(time.substring(0, 2)),
      int.parse(time.substring(3, 5)),
    );
    if (_now.isBefore(at)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ar ? 'لسه ما جاش وقت ${key.tr()}' : '${key.tr()} has not come yet',
          ),
        ),
      );
      return;
    }
    final kind = await showModalBottomSheet<PrayerRecordKind>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Directionality(
        textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
        child: Container(
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                _hc(0xFF14264C, 0xFFFFFDF7),
                _hc(0xFF081426, 0xFFF3E9D2),
              ],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: _gold.withValues(alpha: .45)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: .6),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 14),
              Icon(Icons.mosque_outlined, color: _gold, size: 30),
              const SizedBox(height: 8),
              Text(
                ar
                    ? 'صلّيت ${key.tr()} إزاي؟'
                    : 'How did you pray ${key.tr()}?',
                style: TextStyle(
                  color: _hc(0xFFFFFFFF, 0xFF16284A),
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _kindButton(
                      sheetContext,
                      ar,
                      PrayerRecordKind.onTime,
                      Icons.schedule,
                      ar ? 'في وقتها' : 'On time',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _kindButton(
                      sheetContext,
                      ar,
                      PrayerRecordKind.qada,
                      Icons.history,
                      ar ? 'قضاء' : 'Qada',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (kind == null || !mounted) return;
    await WorshipStore.recordPrayer(key, kind, day: d);
    if (!mounted) return;
    setState(() => _recorded = {..._recorded, key: kind});
  }

  Widget _kindButton(
    BuildContext ctx,
    bool ar,
    PrayerRecordKind kind,
    IconData icon,
    String label,
  ) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('prayer-kind-${kind.name}'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(ctx).pop(kind),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: _gold.withValues(alpha: .13),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _gold.withValues(alpha: .55)),
          ),
          child: Column(
            children: [
              Icon(icon, color: _goldLight, size: 24),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  color: _hc(0xFFFFFFFF, 0xFF16284A),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickActions(BuildContext context, bool ar) {
    final items = <(IconData, String, String?)>[
      (Icons.explore_outlined, 'qibla'.tr(), Routes.qibla),
      (Icons.menu_book_outlined, ar ? 'القرآن الكريم' : 'Quran', Routes.mushaf),
      (Icons.blur_circular_outlined, 'adhkar'.tr(), Routes.adhkar),
      (
        Icons.calendar_month_outlined,
        ar ? 'التقويم الهجري' : 'Hijri Calendar',
        Routes.calendar,
      ),
      (Icons.grid_view_rounded, 'nav_more'.tr(), null),
    ];
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: _card.withValues(alpha: .8),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _hc(0xFF1D2E52, 0xFFCBBD93)),
      ),
      child: Row(
        children: [
          for (final (icon, label, route) in items)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => route == null ? _goMore() : _push(route),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 36,
                      height: 30,
                      decoration: BoxDecoration(
                        color: _hc(0xFF16294E, 0xFFF1E7CF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _gold.withValues(alpha: .35)),
                      ),
                      child: Icon(icon, color: _gold, size: 19),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _hc(0xFFEDE6D4, 0xFF16284A),
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HexagonClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) {
    const r = 26.0;
    final p = Path()
      ..moveTo(s.width * .22, 0)
      ..lineTo(s.width - r, 0)
      ..quadraticBezierTo(s.width, 0, s.width, r)
      ..lineTo(s.width, s.height * .72)
      ..quadraticBezierTo(s.width, s.height * .86, s.width * .82, s.height)
      ..lineTo(s.width * .24, s.height)
      ..quadraticBezierTo(s.width * .08, s.height, 0, s.height * .62)
      ..lineTo(0, s.height * .34)
      ..quadraticBezierTo(0, s.height * .16, s.width * .22, 0)
      ..close();
    return p;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}

class _HexagonRimPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = _gold.withValues(alpha: .55);
    canvas.drawPath(_HexagonClipper().getClip(s), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _ArchClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) {
    final p = Path()
      ..moveTo(0, s.height)
      ..lineTo(0, s.height * .34)
      ..quadraticBezierTo(0, s.height * .08, s.width * .5, 0)
      ..quadraticBezierTo(s.width, s.height * .08, s.width, s.height * .34)
      ..lineTo(s.width, s.height)
      ..close();
    return p;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}

/// Sun state of the Home arch scene (Ahmed 2027-01-02): the
/// painted mosque follows the current prayer — dawn at Fajr,
/// high sun at Dhuhr, descending sun at Asr, sunset at Maghrib,
/// night + crescent at Isha. [progress] (0..1 through the
/// current prayer period) moves the sun within each scene, so
/// it rises through Fajr and sets through Maghrib.
enum HomeArchScene { fajr, dhuhr, asr, maghrib, isha }

HomeArchScene homeArchSceneFor(String currentKey) => switch (currentKey) {
  'fajr' => HomeArchScene.fajr,
  'dhuhr' => HomeArchScene.dhuhr,
  'asr' => HomeArchScene.asr,
  'maghrib' => HomeArchScene.maghrib,
  _ => HomeArchScene.isha,
};

/// Painted mosque inside the arch (no stock photo, so no
/// licensing issue and it renders identically offline).
class _MosqueArchPainter extends CustomPainter {
  final HomeArchScene scene;
  final double progress;
  const _MosqueArchPainter({required this.scene, required this.progress});

  @override
  void paint(Canvas canvas, Size s) {
    // Sun travel is faster than the prayer period at the edges:
    // sunrise falls early inside Fajr->Dhuhr, sunset at the very
    // start of Maghrib->Isha.
    final raw = progress.clamp(0.0, 1.0);
    final t = switch (scene) {
      HomeArchScene.fajr => (raw * 2.4).clamp(0.0, 1.0),
      HomeArchScene.maghrib => (raw * 1.8).clamp(0.0, 1.0),
      _ => raw,
    };
    // Sky per sun state.
    final (skyColors, starAlpha, silColor, litAlpha) = switch (scene) {
      HomeArchScene.fajr => (
        const [Color(0xFF1B2A52), Color(0xFF6E4A6B), Color(0xFFE8935C)],
        .35,
        const Color(0xFF0A1226),
        .95,
      ),
      HomeArchScene.dhuhr => (
        const [Color(0xFF2E7FC2), Color(0xFF7FC4E8), Color(0xFFD8EEF7)],
        0.0,
        const Color(0xFF14324E),
        .25,
      ),
      HomeArchScene.asr => (
        const [Color(0xFF3A7CA8), Color(0xFF9CC3D6), Color(0xFFF2C078)],
        0.0,
        const Color(0xFF1B2E42),
        .45,
      ),
      HomeArchScene.maghrib => (
        const [Color(0xFF2A2350), Color(0xFF8E4470), Color(0xFFF08A3C)],
        .3,
        const Color(0xFF120E26),
        1.0,
      ),
      HomeArchScene.isha => (
        const [Color(0xFF0B1D42), Color(0xFF3A3A63), Color(0xFFB4713F)],
        .8,
        const Color(0xFF060F22),
        1.0,
      ),
    };
    final sky = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: skyColors,
        stops: const [0, .55, 1],
      ).createShader(Offset.zero & s);
    canvas.drawRect(Offset.zero & s, sky);
    // Stars (fade out by day).
    if (starAlpha > 0) {
      final star = Paint()..color = Colors.white.withValues(alpha: starAlpha);
      for (var i = 0; i < 26; i++) {
        final x = (i * 53 % 100) / 100 * s.width;
        final y = (i * 37 % 45) / 100 * s.height;
        canvas.drawCircle(Offset(x, y), i % 3 == 0 ? 1.3 : .8, star);
      }
    }
    // Sun / crescent per scene; the sun travels with [progress].
    double lerp(double a, double b) => a + (b - a) * t;
    if (scene == HomeArchScene.isha) {
      final moon = Paint()..color = _goldLight;
      canvas.drawCircle(Offset(s.width * .3, s.height * .17), 9, moon);
      canvas.drawCircle(
        Offset(s.width * .35, s.height * .145),
        8,
        Paint()..color = const Color(0xFF14264C),
      );
    } else {
      final (sx, sy, radius, sunColor) = switch (scene) {
        HomeArchScene.fajr => (
          .17,
          lerp(.70, .40),
          13.0,
          const Color(0xFFFFB066),
        ),
        HomeArchScene.dhuhr => (
          lerp(.34, .56),
          .17,
          14.0,
          const Color(0xFFFFE9A8),
        ),
        HomeArchScene.asr => (
          lerp(.58, .68),
          lerp(.30, .52),
          14.0,
          const Color(0xFFFFD27A),
        ),
        HomeArchScene.maghrib => (
          .73,
          lerp(.58, .82),
          16.0,
          const Color(0xFFFF8A3C),
        ),
        HomeArchScene.isha => (.3, .17, 9.0, _goldLight),
      };
      final center = Offset(s.width * sx, s.height * sy);
      // Glow halo, then disc.
      canvas.drawCircle(
        center,
        radius * 2.1,
        Paint()..color = sunColor.withValues(alpha: .28),
      );
      canvas.drawCircle(
        center,
        radius * 1.45,
        Paint()..color = sunColor.withValues(alpha: .4),
      );
      canvas.drawCircle(center, radius, Paint()..color = sunColor);
    }
    // Silhouette: dome, minaret, base.
    final sil = Paint()..color = silColor;
    final baseY = s.height * .82;
    canvas.drawRect(Rect.fromLTRB(0, baseY, s.width, s.height), sil);
    // Main dome.
    final dome = Path()
      ..moveTo(s.width * .18, baseY)
      ..quadraticBezierTo(
        s.width * .2,
        s.height * .52,
        s.width * .44,
        s.height * .44,
      )
      ..quadraticBezierTo(s.width * .68, s.height * .52, s.width * .7, baseY)
      ..close();
    canvas.drawPath(dome, sil);
    canvas.drawRect(
      Rect.fromLTRB(
        s.width * .425,
        s.height * .36,
        s.width * .455,
        s.height * .46,
      ),
      sil,
    );
    canvas.drawCircle(
      Offset(s.width * .44, s.height * .35),
      3,
      Paint()..color = _goldLight,
    );
    // Side dome.
    final side = Path()
      ..moveTo(0, baseY)
      ..quadraticBezierTo(
        s.width * .02,
        s.height * .64,
        s.width * .13,
        s.height * .6,
      )
      ..quadraticBezierTo(s.width * .24, s.height * .64, s.width * .26, baseY)
      ..close();
    canvas.drawPath(side, sil);
    // Minaret.
    canvas.drawRect(
      Rect.fromLTRB(s.width * .8, s.height * .34, s.width * .88, baseY),
      sil,
    );
    final cap = Path()
      ..moveTo(s.width * .77, s.height * .36)
      ..lineTo(s.width * .84, s.height * .2)
      ..lineTo(s.width * .91, s.height * .36)
      ..close();
    canvas.drawPath(cap, sil);
    canvas.drawRect(
      Rect.fromLTRB(
        s.width * .76,
        s.height * .48,
        s.width * .92,
        s.height * .515,
      ),
      sil,
    );
    // Windows / door: lit at dawn, dusk and night, pale by day.
    final lit = Paint()
      ..color = const Color(0xFFFFC46B).withValues(alpha: litAlpha);
    for (final (x, y) in [
      (.3, .72),
      (.44, .68),
      (.58, .72),
      (.84, .42),
      (.84, .58),
      (.13, .74),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(s.width * x, s.height * y),
            width: 5,
            height: 9,
          ),
          const Radius.circular(3),
        ),
        lit,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(s.width * .39, s.height * .74, s.width * .49, baseY),
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
      ),
      lit,
    );
    // Water reflection shimmer.
    final shim = Paint()
      ..color = const Color(0xFFFFC46B).withValues(alpha: .35)
      ..strokeWidth = 1.4;
    for (var i = 0; i < 7; i++) {
      final y = s.height * (.86 + i * .018);
      final w = 14.0 + (i % 3) * 9;
      canvas.drawLine(
        Offset(s.width * .44 - w / 2, y),
        Offset(s.width * .44 + w / 2, y),
        shim,
      );
    }
    // Gold arch rim.
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = _gold.withValues(alpha: .75);
    final arch = Path()
      ..moveTo(1, s.height)
      ..lineTo(1, s.height * .34)
      ..quadraticBezierTo(1, s.height * .08, s.width * .5, 1)
      ..quadraticBezierTo(
        s.width - 1,
        s.height * .08,
        s.width - 1,
        s.height * .34,
      )
      ..lineTo(s.width - 1, s.height);
    canvas.drawPath(arch, rim);
  }

  @override
  bool shouldRepaint(covariant _MosqueArchPainter old) =>
      old.scene != scene || (old.progress - progress).abs() > .001;
}
