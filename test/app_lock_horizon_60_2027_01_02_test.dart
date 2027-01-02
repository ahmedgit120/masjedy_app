import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/services/notification_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';

void main() {
  group('app lock horizon (Ahmed 2027-01-02)', () {
    test('lock horizon is 60 days, not the 8-day notification cap', () {
      expect(AppLockService.horizonDays, 60);
    });

    test('renewal reminder fires 7 days before last window ends', () {
      final now = DateTime(2027, 1, 2, 12);
      final windows = [
        AppLockWindow(
          prayer: 'fajr',
          start: now.add(const Duration(days: 59)),
          end: now.add(const Duration(days: 59, minutes: 15)),
        ),
      ];
      expect(
        AppLockService.renewalReminderAt(windows, now: now),
        now.add(const Duration(days: 52, minutes: 15)),
      );
    });

    test('no reminder when empty or already past', () {
      final now = DateTime(2027, 1, 2, 12);
      expect(AppLockService.renewalReminderAt(const [], now: now), isNull);
      final soon = [
        AppLockWindow(
          prayer: 'fajr',
          start: now.add(const Duration(days: 3)),
          end: now.add(const Duration(days: 3, minutes: 15)),
        ),
      ];
      expect(AppLockService.renewalReminderAt(soon, now: now), isNull);
    });

    test('coverage uses stored horizon beyond armed activities', () {
      final status = AppLockStatus.fromChannel({
        'platform': 'ios',
        'armedUntilEpoch': 1798765432.0,
        'storedUntilEpoch': 1803000000.0,
      });
      expect(status.coverageUntil, status.storedUntil);
      expect(
        status.coverageRemaining(now: status.armedUntil)!.inDays,
        greaterThan(40),
      );
    });

    test('renewal reminder id is not a managed prayer id', () {
      // The prayer diff cancels managed stale IDs; the reminder
      // must survive it. Delete-my-data cancels it explicitly.
      expect(
        NotificationService.isManagedNotificationId(
          NotificationService.appLockRenewalReminderId,
        ),
        isFalse,
      );
    });
  });
}
