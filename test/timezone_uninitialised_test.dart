import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';

// Uninitialised tzdata: this file deliberately does NOT call
// initializeTimeZones() (each test file runs in its own isolate).
// Resolution must be a flagged tzDataError fallback — never a
// finder zone trusted without validation, never a throw.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('manual city with uninitialised tzdata falls back flagged', () {
    final r = TimezoneResolver.resolve(
      latitude: 30.0444,
      longitude: 31.2357,
      isManual: true,
      previousCachedZone: 'Africa/Cairo',
    );
    expect(r.isFallback, isTrue);
    expect(r.reason, TimezoneFallbackReason.tzDataError);
    // Previous zone cannot be validated either, so it is not
    // returned as if trustworthy; manual never gets device zone.
    expect(r.zone, 'Etc/UTC');
    expect(r.source, TimezoneResolutionSource.utc);
  });

  test('GPS with uninitialised tzdata falls back flagged, no throw', () {
    final r = TimezoneResolver.resolve(latitude: 30.0444, longitude: 31.2357);
    expect(r.isFallback, isTrue);
    expect(r.reason, TimezoneFallbackReason.tzDataError);
    expect(TimezoneResolver.validatedZoneName('Africa/Cairo'), isNull);
  });
}
