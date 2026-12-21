import 'package:shared_preferences/shared_preferences.dart';

import '../../features/onboarding/viewmodels/onboarding_cubit.dart';
import '../cubit/location_permission_cubit.dart';
import '../cubit/location_permission_state.dart';
import '../services/background_reschedule_service.dart';
import '../services/prayer_settings_service.dart';
import '../services/shared_location_service.dart';
import '../utils/location_utils.dart';
import '../utils/timezone_resolver.dart';
import 'month_prayer_times.dart';

/// Why the calendar may or may not show location-based times.
enum CalendarLocationGate {
  /// Snapshot is present; times may be shown/shared.
  ready,

  /// Nothing saved yet (fresh install / after delete-my-data).
  noLocation,

  /// GPS-derived location but permission is not currently granted.
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,

  /// GPS-derived location older than 7 days (or with no trustworthy
  /// save time): it may describe a place the user has left.
  staleGps,
}

class CalendarLocationResult {
  final CalendarLocationGate gate;
  final PrayerLocationSnapshot? snapshot;

  const CalendarLocationResult(this.gate, [this.snapshot]);

  bool get isReady => gate == CalendarLocationGate.ready && snapshot != null;
}

/// Loads the single location context the calendar/month screens use,
/// under the SAME gate as the home screen — the calendar must not be
/// a side door around it:
///
/// - A manually picked city always wins and needs no permission,
///   exactly as on home.
/// - A GPS-derived saved location is shown only while location
///   permission is currently granted (re-asked on open, so an expired
///   one-time grant is re-requested) AND the fix is at most
///   [BackgroundRescheduleService.maxLocationAge] (7 days) old.
///   Otherwise the result is a gate with NO snapshot, so no stored
///   times can be displayed or shared.
/// - The timezone is always derived from the coordinates themselves,
///   never from a stored zone that may belong to a previous place.
/// - The country (hence the official calculation method) is used
///   only when its 50 km anchor verifies against the coordinates;
///   otherwise it is unknown ('') and the global default applies.
/// - Manual city/country names are exposed only in manual mode; in
///   GPS mode stale manual names are cleared, never displayed or
///   shared as if they described the GPS place.
/// - The read is coherent: prefs are reloaded first, then every key
///   is read synchronously into locals before any await, so a
///   concurrent writer cannot tear latitude from one place and
///   country/names from another into one snapshot.
class CalendarLocationContext {
  CalendarLocationContext._();

  static Future<CalendarLocationResult> load({
    LocationPermissionGateway? permissionGateway,
    DateTime? now,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      // ── Coherent synchronous read of every key ──────────────────
      final lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      final lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      final isManual =
          prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ??
          false;
      final savedAtMs = prefs.getInt(
        BackgroundRescheduleService.prefsLocationSavedAt,
      );
      final country = (lat == null || lng == null)
          ? ''
          : LocationUtils.verifiedCachedCountry(prefs, lat, lng);
      final cityEn = prefs.getString(OnboardingCubit.kCachedCityName);
      final cityAr = prefs.getString(OnboardingCubit.kCachedCityNameAr);
      final countryEn = prefs.getString(OnboardingCubit.kCachedCountryName);
      final countryAr = prefs.getString(OnboardingCubit.kCachedCountryNameAr);
      // ─────────────────────────────────────────────────────────────

      if (lat == null ||
          lng == null ||
          !BackgroundRescheduleService.isValidCoordinate(lat, lng)) {
        return const CalendarLocationResult(CalendarLocationGate.noLocation);
      }

      if (!isManual) {
        // Same permission gate as home: ask again on this open when
        // merely denied (expired one-time grants included).
        final cubit = LocationPermissionCubit(gateway: permissionGateway);
        final permission = await cubit.ensurePermissionForAppOpen();
        await cubit.close();
        if (permission is! LocationPermissionGranted) {
          return CalendarLocationResult(switch (permission) {
            LocationPermissionDeniedForever() =>
              CalendarLocationGate.permissionDeniedForever,
            LocationServiceDisabled() => CalendarLocationGate.serviceDisabled,
            _ => CalendarLocationGate.permissionDenied,
          });
        }
        final age = savedAtMs == null
            ? null
            : (now ?? DateTime.now()).difference(
                DateTime.fromMillisecondsSinceEpoch(savedAtMs),
              );
        if (age == null ||
            age.isNegative ||
            age > BackgroundRescheduleService.maxLocationAge) {
          return const CalendarLocationResult(CalendarLocationGate.staleGps);
        }
        // Back on GPS: a previously picked city's names must not
        // linger and be shown/shared for this place.
        await _clearManualNames(prefs);
      }

      final settings = await PrayerSettingsService.load(forceReload: true);
      return CalendarLocationResult(
        CalendarLocationGate.ready,
        PrayerLocationSnapshot(
          latitude: lat,
          longitude: lng,
          countryCode: country,
          // Always from the coordinates, never a stored zone.
          ianaTimezone: TimezoneResolver.fromCoordinates(lat, lng),
          cityNameEn: isManual ? cityEn : null,
          cityNameAr: isManual ? cityAr : null,
          countryNameEn: isManual && country.isNotEmpty ? countryEn : null,
          countryNameAr: isManual && country.isNotEmpty ? countryAr : null,
          isManual: isManual,
          settings: settings,
        ),
      );
    } catch (_) {
      return const CalendarLocationResult(CalendarLocationGate.noLocation);
    }
  }

  /// Gate recovery ("allow / use my current location"): re-asks
  /// permission, takes a fresh fix through the same de-duplicated
  /// service home uses, caches it as GPS mode (clearing manual
  /// names), then reloads through the full gate above.
  /// [positionProvider] is injectable for tests.
  static Future<CalendarLocationResult> refreshWithGps({
    LocationPermissionGateway? permissionGateway,
    Future<({double lat, double lng})> Function()? positionProvider,
    DateTime? now,
  }) async {
    final cubit = LocationPermissionCubit(gateway: permissionGateway);
    final permission = await cubit.requestPermission();
    await cubit.close();
    if (permission is! LocationPermissionGranted) {
      return CalendarLocationResult(switch (permission) {
        LocationPermissionDeniedForever() =>
          CalendarLocationGate.permissionDeniedForever,
        LocationServiceDisabled() => CalendarLocationGate.serviceDisabled,
        _ => CalendarLocationGate.permissionDenied,
      });
    }
    try {
      final pos = positionProvider != null
          ? await positionProvider()
          : await SharedLocationService.instance.getCurrentLocation().then(
              (p) => (lat: p.latitude, lng: p.longitude),
            );
      if (!BackgroundRescheduleService.isValidCoordinate(pos.lat, pos.lng)) {
        return const CalendarLocationResult(CalendarLocationGate.staleGps);
      }
      await BackgroundRescheduleService.cacheLastLocation(
        pos.lat,
        pos.lng,
        manual: false,
      );
    } catch (_) {
      return const CalendarLocationResult(CalendarLocationGate.staleGps);
    }
    return load(permissionGateway: permissionGateway, now: now);
  }

  static Future<void> _clearManualNames(SharedPreferences prefs) async {
    for (final key in const [
      OnboardingCubit.kCachedCityName,
      OnboardingCubit.kCachedCityNameAr,
      OnboardingCubit.kCachedCountryName,
      OnboardingCubit.kCachedCountryNameAr,
    ]) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
  }
}
