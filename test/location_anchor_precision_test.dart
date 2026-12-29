import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/utils/location_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Audit 2026-12-29: the country anchor (loc_utils_lat/lng) was the
// one stored location kept at full GPS precision indefinitely,
// while last_known_* is rounded to 4 decimals (~11 m) and anything
// leaving the device to 3. The anchor only feeds 1 km / 50 km
// distance checks, so it must be rounded on every write, and a
// legacy full-precision anchor must be migrated on next resolve.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocationUtils.resetCaches();
  });

  test('roundAnchorCoordinate keeps 4 decimals', () {
    expect(LocationUtils.roundAnchorCoordinate(30.0444201), 30.0444);
    expect(LocationUtils.roundAnchorCoordinate(31.2357123), 31.2357);
    expect(LocationUtils.roundAnchorCoordinate(-33.8688197), -33.8688);
  });

  test('resolveCountryForFix stores rounded anchor only', () async {
    final code = await LocationUtils.resolveCountryForFix(
      30.0444201,
      31.2357123,
      geocoder: (_, _) async => 'EG',
    );
    expect(code, 'EG');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(LocationUtils.anchorLatPrefsKey), 30.0444);
    expect(prefs.getDouble(LocationUtils.anchorLngPrefsKey), 31.2357);
  });

  test('saveManualCountry stores rounded anchor only', () async {
    await LocationUtils.saveManualCountry('EG', 30.0444201, 31.2357123);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(LocationUtils.anchorLatPrefsKey), 30.0444);
    expect(prefs.getDouble(LocationUtils.anchorLngPrefsKey), 31.2357);
  });

  test('legacy full-precision anchor is migrated on resolve', () async {
    SharedPreferences.setMockInitialValues({
      LocationUtils.countryCodePrefsKey: 'EG',
      LocationUtils.anchorLatPrefsKey: 30.0444201,
      LocationUtils.anchorLngPrefsKey: 31.2357123,
    });
    // Same place: verified cache returns without geocoding, but the
    // stored anchor must still be rounded down.
    final code = await LocationUtils.resolveCountryForFix(
      30.0444201,
      31.2357123,
      geocoder: (_, _) async => 'XX',
    );
    expect(code, 'EG');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(LocationUtils.anchorLatPrefsKey), 30.0444);
    expect(prefs.getDouble(LocationUtils.anchorLngPrefsKey), 31.2357);
  });
}
