import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/utils/timezone_resolver.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

// TimezoneResolver.warmUp: lazy/background decode of the
// timezone_finder index ahead of the first real lookup.
// Timing itself is benchmarked outside the test suite (AOT,
// fresh process; see slice report) — no wall-clock assertions
// here, they would be flaky on CI.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => tz_data.initializeTimeZones());

  // Must run first in this file (fresh isolate): the zero-delay
  // yield is load-bearing because finder.ensurePreloaded decodes
  // synchronously despite returning a Future. Without the yield,
  // isWarmedUp would already be true in the caller's sync turn.
  test('warmUp yields before decoding (does not block caller turn)', () async {
    expect(TimezoneResolver.isWarmedUp, isFalse);
    final future = TimezoneResolver.warmUp();
    expect(TimezoneResolver.isWarmedUp, isFalse);
    await future;
    expect(TimezoneResolver.isWarmedUp, isTrue);
  });

  test('warmUp completes, is idempotent and shares one future', () async {
    final first = TimezoneResolver.warmUp();
    final second = TimezoneResolver.warmUp();
    expect(identical(first, second), isTrue);
    await Future.wait([first, second]);
    expect(TimezoneResolver.isWarmedUp, isTrue);
    // Repeat call after completion: same future, still no throw.
    await TimezoneResolver.warmUp();
    expect(TimezoneResolver.isWarmedUp, isTrue);
  });

  test(
    'resolve is correct after warmUp (finder + retained override)',
    () async {
      await TimezoneResolver.warmUp();
      final cairo = TimezoneResolver.resolve(
        latitude: 30.0444,
        longitude: 31.2357,
      );
      expect(cairo.zone, 'Africa/Cairo');
      expect(cairo.isResolved, isTrue);
      expect(cairo.source, TimezoneResolutionSource.finder);

      // Benzu retained override still wins over the finder.
      final benzu = TimezoneResolver.resolve(
        latitude: 35.9167,
        longitude: -5.4375,
      );
      expect(benzu.zone, 'Africa/Ceuta');
      expect(benzu.source, TimezoneResolutionSource.retainedOverride);
    },
  );
}
