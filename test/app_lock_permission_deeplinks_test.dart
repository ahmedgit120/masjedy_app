import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Ahmed 2027-01-02: every App Lock permission button must land on
// Masjedy's own settings page directly, not an app list to search.
// These source contracts pin each native destination; the one
// platform exception is overlay on Android 11+, where Android
// officially ignores the package URI (see MainActivity comment).
void main() {
  final kotlin = File(
    'android/app/src/main/kotlin/com/masjedy/app/MainActivity.kt',
  ).readAsStringSync();
  final swift = File('ios/Runner/AppLockManager.swift').readAsStringSync();
  final screen = File(
    'lib/features/app_lock/app_lock_screen.dart',
  ).readAsStringSync();

  String section(String source, String start, String end) {
    final from = source.indexOf(start);
    expect(from, isNonNegative, reason: 'missing $start');
    final to = source.indexOf(end, from);
    expect(to, greaterThan(from), reason: 'missing $end after $start');
    return source.substring(from, to);
  }

  test('Android usage access opens Masjedy switch first', () {
    final body = section(
      kotlin,
      '"openUsageAccessSettings"',
      '"openOverlaySettings"',
    );
    final direct = body.indexOf('ACTION_USAGE_ACCESS_SETTINGS');
    expect(body, contains('Uri.parse("package:\$packageName")'));
    expect(direct, lessThan(body.indexOf('appDetailsIntent()')));
    // The bare list is only a fallback, after the direct intent.
    expect(
      body.indexOf('Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)'),
      greaterThan(direct),
    );
  });

  test('Android overlay sends package URI with live fallbacks', () {
    final body = section(
      kotlin,
      '"openOverlaySettings"',
      '"openExactAlarmSettings"',
    );
    expect(body, contains('ACTION_MANAGE_OVERLAY_PERMISSION'));
    expect(body, contains('Uri.parse("package:\$packageName")'));
    expect(body, contains('appDetailsIntent()'));
    expect(kotlin, contains('openSettingsFirstAvailable'));
  });

  test('Android exact alarm opens Masjedy switch on API 31+', () {
    final body = section(
      kotlin,
      '"openExactAlarmSettings"',
      '"syncSchedule"',
    );
    expect(body, contains('Build.VERSION.SDK_INT >= 31'));
    expect(body, contains('ACTION_REQUEST_SCHEDULE_EXACT_ALARM'));
    expect(body, contains('Uri.parse("package:\$packageName")'));
    expect(body, contains('appDetailsIntent()'));
  });

  test('app-details fallback is Masjedy own settings page', () {
    final body = section(kotlin, 'fun appDetailsIntent', 'fun openSettings');
    expect(body, contains('ACTION_APPLICATION_DETAILS_SETTINGS'));
    expect(body, contains('Uri.parse("package:\$packageName")'));
  });

  test('iOS Screen Time opens Masjedy own Settings page', () {
    final body = section(swift, 'func openSystemSettings', 'MARK: - Picker');
    expect(body, contains('UIApplication.openSettingsURLString'));
  });

  test('every permission row is wired to its deep link', () {
    expect(screen, contains('onTap: _service.openUsageAccessSettings'));
    expect(screen, contains('onTap: _service.openOverlaySettings'));
    expect(screen, contains('onTap: _service.openExactAlarmSettings'));
    expect(screen, contains('requestScreenTimeAuthorization()'));
    expect(screen, contains('openScreenTimeSettings()'));
  });
}
