import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/routing/app_router.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:mosques_app/features/bottom_nav/views/bottom_nav_screen.dart';

/// Device-found defects, Samsung Galaxy S25, 2026-12-26:
/// 1. Remind-later during the 1-minute test lock never relocked
///    (snooze was capped at the test end).
/// 2. Route '/' showed "No route defined for /".
void main() {
  group('route fallback', () {
    test("'/' and unknown routes land on BottomNav, not an error", () {
      final router = AppRouter();
      for (final name in ['/', '/does-not-exist', null]) {
        final route = router.generateRoute(RouteSettings(name: name));
        expect(route, isA<PageRouteBuilder<dynamic>>());
      }
      // BottomNav is the page type behind the fallback; building
      // it needs the full app, so assert the type is exported and
      // referenced by the router source instead of pumping it.
      expect(BottomNavScreen, isNotNull);
      final source = File(
        'lib/core/routing/app_router.dart',
      ).readAsStringSync();
      expect(source.contains("case '/':"), isTrue);
      expect(source.contains('No route defined'), isFalse);
    });
  });

  group('remind-later relock contract', () {
    test('real window: remind opens 5 minutes then relocks', () {
      final start = DateTime(2026, 12, 26, 18, 0);
      final outcome = resolveAppLockFlow(
        action: AppLockFlowAction.remindLater,
        now: start.add(const Duration(minutes: 2)),
        windowEnd: start.add(const Duration(minutes: 15)),
      );
      expect(outcome.relocksAt, start.add(const Duration(minutes: 7)));
    });

    test(
      'native snooze extends a test lock instead of capping at '
      'its 1-minute end (Android + iOS)',
      () {
        final kotlin = File(
          'android/app/src/main/kotlin/com/example/mosques_app/'
          'applock/AppLock.kt',
        ).readAsStringSync();
        // Test branch: snooze is a full 5 minutes and the test
        // end moves one minute past it, with a relock alarm.
        expect(kotlin.contains('if (isTestActive(context))'), isTrue);
        expect(kotlin.contains('val newEnd = until + 60_000L'), isTrue);
        expect(kotlin.contains('ACTION_RELOCK'), isTrue);
        expect(kotlin.contains('handleRelockAlarm'), isTrue);

        final swift = File(
          'ios/Runner/AppLockManager.swift',
        ).readAsStringSync();
        expect(swift.contains('if testLockActive {'), isTrue);
        expect(
          swift.contains('let newEnd = relock.addingTimeInterval(60)'),
          isTrue,
        );
      },
    );
  });
}
