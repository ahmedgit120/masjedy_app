import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/core/extensions/time_format_helper.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/model/prayer_countdown_logic.dart';
import 'package:mosques_app/features/home/view/widgets/prayer_countdown_card.dart';
import 'package:mosques_app/features/home/view/widgets/sun_timing_card.dart';

class _PrayerInfo {
  final String nameKey; // translation key, resolved at build time so
  // a language change renames the countdown immediately
  final String time; // 24-hour "HH:MM"
  const _PrayerInfo(this.nameKey, this.time);
}

/// Stateless — only rebuilds when HomeCubit emits new prayer data or when
/// the time-format preference changes (via TimeFormatCubit). The live
/// per-second countdown is isolated inside [_CountdownTimer].
class PrayerCountdownSection extends StatelessWidget {
  final AladhanPrayerTimesModel prayerTimes;

  const PrayerCountdownSection({super.key, required this.prayerTimes});

  @override
  Widget build(BuildContext context) {
    final use24Hour = context.watch<TimeFormatCubit>().state.is24Hour;
    // Fixed design size: LoadedView's FittedBox canvas scales
    // the whole home screen to the device (no scroll).
    const double circleSize = 230;

    return Column(
      children: [
        Text(
          'now_praying'.tr(),
          style: TextStyle(
            fontFamily: 'IBMPlexSansArabic',
            color: AppColor.textSecondary,
            fontSize: 12.sp,
            letterSpacing: 1.5,
          ),
        ),
        SizedBox(height: 8.h),

        // Only this inner widget calls setState every second.
        _CountdownTimer(prayerTimes: prayerTimes, circleSize: circleSize),

        SizedBox(height: 16.h),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            SunTimingCard(
              label: 'sunrise'.tr(),
              time: TimeFormatHelper.format(prayerTimes.sunrise, use24Hour),
              icon: Icons.wb_sunny,
            ),
            SunTimingCard(
              label: 'sunset'.tr(),
              time: TimeFormatHelper.format(prayerTimes.maghrib, use24Hour),
              icon: Icons.wb_sunny_outlined,
            ),
          ],
        ),
      ],
    );
  }
}

/// Owns the 1-second [Timer] and rebuilds only [PrayerCountdownCard].
/// The [_prayers] list is cached in [initState] and refreshed only when
/// [prayerTimes] changes, eliminating per-tick list allocation.
class _CountdownTimer extends StatefulWidget {
  final AladhanPrayerTimesModel prayerTimes;
  final double circleSize;

  const _CountdownTimer({required this.prayerTimes, required this.circleSize});

  @override
  State<_CountdownTimer> createState() => _CountdownTimerState();
}

class _CountdownTimerState extends State<_CountdownTimer> {
  Timer? _timer;
  Duration _remaining = Duration.zero;
  late List<_PrayerInfo> _prayers;
  late _PrayerInfo _current;
  late _PrayerInfo _next;

  @override
  void initState() {
    super.initState();
    _prayers = _buildPrayers();
    _computePrayers();
    _remaining = _computeRemaining();
    _timer = Timer.periodic(const Duration(seconds: 1), _tick);
  }

  @override
  void didUpdateWidget(_CountdownTimer old) {
    super.didUpdateWidget(old);
    if (old.prayerTimes != widget.prayerTimes) {
      _prayers = _buildPrayers();
      _computePrayers();
      setState(() => _remaining = _computeRemaining());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  List<_PrayerInfo> _buildPrayers() => [
    _PrayerInfo('fajr', widget.prayerTimes.fajr),
    _PrayerInfo('dhuhr', widget.prayerTimes.dhuhr),
    _PrayerInfo('asr', widget.prayerTimes.asr),
    _PrayerInfo('maghrib', widget.prayerTimes.maghrib),
    _PrayerInfo('isha', widget.prayerTimes.isha),
  ];

  PrayerCountdownSnapshot _snapshot() {
    DateTime now;
    try {
      // "Now" at the prayer location, not on the device: a manually
      // picked city may be in a completely different timezone.
      now = TimezoneResolver.nowAt(widget.prayerTimes.ianaTimezone);
    } catch (_) {
      // Timezone database unavailable (should not happen after app
      // startup): device time beats a crashed countdown.
      now = DateTime.now();
    }
    return computePrayerCountdown(
      times: _prayers.map((p) => p.time).toList(),
      now: now,
    );
  }

  void _computePrayers() {
    final snap = _snapshot();
    _current = _prayers[snap.currentIndex];
    _next = _prayers[snap.nextIndex];
  }

  Duration _computeRemaining() => _snapshot().remaining;

  void _tick(Timer _) {
    if (!mounted) return;
    _computePrayers();
    setState(() => _remaining = _computeRemaining());
  }

  String _formatCountdown(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return PrayerCountdownCard(
      currentPrayerName: _current.nameKey.tr(),
      nextPrayerName: _next.nameKey.tr(),
      remaining: _remaining,
      formattedCountdown: _formatCountdown(_remaining),
      circleSize: widget.circleSize,
    );
  }
}
