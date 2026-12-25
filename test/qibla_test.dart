import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/qibla/qibla_logic.dart';

void main() {
  group('Qibla bearing (great-circle, from true north)', () {
    // Reference values computed independently from the spherical
    // formula for the Kaaba at 21.4225241, 39.8261818.
    final cases = <String, (double, double, double)>{
      'Kuwait City': (29.3759, 47.9774, 224.62),
      'Cairo': (30.0444, 31.2357, 136.14),
      'London': (51.5074, -0.1278, 118.99),
      'New York': (40.7128, -74.0060, 58.48),
      'Jakarta': (-6.2088, 106.8456, 295.15),
      'Sydney': (-33.8688, 151.2093, 277.50),
    };
    cases.forEach((name, c) {
      test(name, () {
        expect(QiblaLogic.bearing(c.$1, c.$2), closeTo(c.$3, 0.05));
      });
    });

    test('distance Kuwait City to Kaaba ~1204 km', () {
      expect(QiblaLogic.distanceKm(29.3759, 47.9774), closeTo(1204, 5));
    });

    test('distance at the Kaaba is zero', () {
      expect(
        QiblaLogic.distanceKm(QiblaLogic.kaabaLat, QiblaLogic.kaabaLng),
        closeTo(0, 0.01),
      );
    });
  });

  group('angles', () {
    test('normalize wraps', () {
      expect(QiblaLogic.normalize(-10), 350);
      expect(QiblaLogic.normalize(370), 10);
      expect(QiblaLogic.normalize(360), 0);
    });

    test('displayDegrees never shows 360', () {
      expect(QiblaLogic.displayDegrees(359.6), 0);
      expect(QiblaLogic.displayDegrees(359.65), 0);
      expect(QiblaLogic.displayDegrees(359.4), 359);
      expect(QiblaLogic.displayDegrees(0.4), 0);
      expect(QiblaLogic.displayDegrees(224.62), 225);
    });

    test('signedDelta takes the shortest turn', () {
      expect(QiblaLogic.signedDelta(350, 10), 20);
      expect(QiblaLogic.signedDelta(10, 350), -20);
      expect(QiblaLogic.signedDelta(224.62, 224.62), 0);
    });

    test('alignment tolerance is 3 degrees', () {
      expect(QiblaLogic.isAligned(222, 224.62), isTrue);
      expect(QiblaLogic.isAligned(220, 224.62), isFalse);
      expect(QiblaLogic.isAligned(359, 1), isTrue);
    });

    test('magnetic to true adds declination (Kuwait ~+3.5)', () {
      expect(QiblaLogic.magneticToTrue(221.1, 3.5), closeTo(224.6, 0.001));
      expect(QiblaLogic.magneticToTrue(358, 5), 3);
    });

    test('cardinal index', () {
      expect(QiblaLogic.cardinalIndex(224.62), 5); // southwest
      expect(QiblaLogic.cardinalIndex(136.14), 3); // southeast
      expect(QiblaLogic.cardinalIndex(0), 0);
      expect(QiblaLogic.cardinalIndex(359), 0);
    });
  });

  group('HeadingSmoother', () {
    test('first reading passes through', () {
      expect(HeadingSmoother().add(123), 123);
    });

    test('smooths across the 359 to 0 wrap, never through 180', () {
      final smoother = HeadingSmoother(alpha: 0.5);
      smoother.add(359);
      final next = smoother.add(1);
      expect(next, closeTo(0, 0.001));
    });

    test('converges to a steady heading', () {
      final smoother = HeadingSmoother();
      var value = 0.0;
      for (var i = 0; i < 60; i++) {
        value = smoother.add(224.62);
      }
      expect(value, closeTo(224.62, 0.01));
    });
  });
}
