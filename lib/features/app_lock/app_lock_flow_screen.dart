import 'dart:async';

import 'package:flutter/material.dart';

import 'package:mosques_app/features/worship/worship_store.dart';

import 'app_lock_service.dart';
import 'app_lock_theme_preview.dart';

/// The in-app rich lock screen (both platforms): the shield
/// over a chosen app (Android Midnight overlay / iOS Apple
/// template) says «دخول / Enter», and the rich themed screen
/// with the actual choices lives here, inside Masjedy — the
/// same widget as the picker preview.
///
/// Simplified flow (Ahmed, 2026-12-26 — the old flow was longer
/// than it needs to be; no on-time/late/success steps):
/// - «صليت الحمد لله»: lock lifts for the rest of the window,
///   this screen closes and the user is simply in Masjedy; they
///   then open whichever app they want themselves. We never
///   auto-open the app that was locked.
/// - «ذكّرني بعد 5 دقائق»: apps open for 5 minutes, then the
///   lock returns and this same screen repeats.
/// - «فتح للطوارئ» (red text): lock lifts for the window.
///
/// Shows the REAL prayer times and a live countdown/progress
/// from the window's start/end instants (QA-C10 — previously
/// hard-coded sample times and a frozen countdown). When the
/// window ends while this screen is open, it closes itself.
class AppLockFlowScreen extends StatefulWidget {
  const AppLockFlowScreen({
    super.key,
    required this.theme,
    required this.prayer,
    required this.remaining,
    this.prayerTimes = const {},
    this.windowStart,
    this.windowEnd,
    this.service,
    this.onDone,
    this.onActionDone,
    this.now,
  });

  final String theme;
  final String prayer;

  /// mm:ss left in the lock window at presentation time. Used
  /// only when [windowEnd] is unknown; otherwise the countdown
  /// is computed live from [windowEnd].
  final String remaining;

  /// Real display times ('fajr'..'isha' -> 'HH:mm') from native.
  final Map<String, String> prayerTimes;
  final DateTime? windowStart;
  final DateTime? windowEnd;
  final AppLockService? service;

  /// Called after an action lifts/snoozes the lock; defaults to
  /// popping back to wherever Masjedy already was (home).
  final VoidCallback? onDone;
  final void Function(String action)? onActionDone;

  /// Injectable clock for tests.
  final DateTime Function()? now;

  @override
  State<AppLockFlowScreen> createState() => _AppLockFlowScreenState();
}

class _AppLockFlowScreenState extends State<AppLockFlowScreen> {
  Timer? _timer;
  bool _acted = false;

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    if (widget.windowEnd != null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (!_now().isBefore(widget.windowEnd!)) {
          // Window over: the shield lifts natively; don't keep
          // the user on a lock screen for a finished window.
          _timer?.cancel();
          if (!_acted) _finish();
          return;
        }
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _remainingText {
    final end = widget.windowEnd;
    if (end == null) return widget.remaining;
    final seconds = end.difference(_now()).inSeconds.clamp(0, 1 << 31);
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  double? get _progress {
    final start = widget.windowStart;
    final end = widget.windowEnd;
    if (start == null || end == null || !end.isAfter(start)) return null;
    final total = end.difference(start).inMilliseconds;
    final elapsed = _now().difference(start).inMilliseconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  void _finish() {
    if (widget.onDone != null) {
      widget.onDone!();
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _act(
    Future<void> Function(AppLockService) action, {
    String name = 'prayed',
  }) async {
    // Gate (B9): one action only — a double tap, or prayed
    // then emergency, must not record/fire twice.
    if (_acted) return;
    _acted = true;
    _timer?.cancel();
    try {
      // Never trap the user on this screen if the native side
      // hangs or throws (B9): the shield lift is best-effort,
      // leaving is not. PopScope blocks back, so an escaping
      // exception here would strand the user on the lock.
      await action(
        widget.service ?? AppLockService(),
      ).timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {
      // Fall through to leaving; native status reflects reality.
    }
    if (!mounted) return;
    if (widget.onActionDone != null) {
      widget.onActionDone!(name);
    } else {
      _finish();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: AppLockThemePreview(
          theme: widget.theme,
          prayer: widget.prayer,
          remaining: _remainingText,
          prayerTimes: widget.prayerTimes,
          progress: _progress,
          onPrayed: () => _act((s) async {
            // «صليت الحمد لله» adds the prayer straight to the
            // tracking table as prayed on time (Ahmed 2027-01-02).
            try {
              await WorshipStore.recordPrayer(
                widget.prayer,
                PrayerRecordKind.onTime,
                day: _now(),
              );
            } catch (_) {
              // Tracking failure must not block lifting the lock.
            }
            await s.prayed();
          }, name: 'prayed'),
          onRemindLater: () => _act((s) => s.remindLater(), name: 'remind'),
          onEmergency: () => _act((s) => s.emergencyOpen(), name: 'emergency'),
        ),
      ),
    );
  }
}
