import 'package:shared_preferences/shared_preferences.dart';

import '../../features/onboarding/viewmodels/onboarding_cubit.dart';
import '../cubit/location_permission_cubit.dart';
import '../cubit/location_permission_state.dart';
import '../services/background_reschedule_service.dart';
import '../services/data_epoch.dart';
import '../services/notification_service.dart';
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

  /// Manually picked city whose timezone could not be resolved and
  /// has no zone anchored to that same city: an error gate, never
  /// the city name paired with an unrelated/UTC zone.
  timezoneUnresolved,
}

class CalendarLocationResult {
  final CalendarLocationGate gate;
  final PrayerLocationSnapshot? snapshot;

  const CalendarLocationResult(this.gate, [this.snapshot]);

  bool get isReady => gate == CalendarLocationGate.ready && snapshot != null;
}

typedef CalendarPositionProvider =
    Future<({double lat, double lng})> Function();
typedef CalendarCountryGeocoder = Future<String> Function(double, double);

/// Loads the single location context the calendar/month screens use,
/// under the SAME gate as the home screen — the calendar must not be
/// a side door around it:
///
/// - A manually picked city always wins and needs no permission,
///   exactly as on home. No GPS fix is ever taken in manual mode.
/// - A GPS-derived saved location is shown only while location
///   permission is currently granted AND the fix is at most
///   [BackgroundRescheduleService.maxLocationAge] (7 days) old.
///   Otherwise the result is a gate with NO snapshot, so no stored
///   times can be displayed or shared.
/// - Opening the calendar never shows a permission dialog by itself:
///   permission is only *checked* here. Asking happens on the
///   explicit gate action ([refreshWithGps]) and on home.
/// - On open/resume ([load] with `checkFreshFix: true`) in GPS mode
///   with permission already granted, a fresh fix is checked through
///   [SharedLocationService] (de-duplicated with home, throttled):
///   travelling with the app open re-aims the calendar instead of
///   showing the saved place for up to 7 days. Movement beyond
///   [relocationThresholdKm] re-saves the fix and re-resolves the
///   country under the unified anchor policy; a failed fix falls
///   back to the saved location while it is still fresh.
/// - The country (hence the official calculation method) is resolved
///   on every GPS recovery/fresh fix exactly as home/background do
///   ([LocationUtils.resolveCountryForFix]): old country cleared
///   before saving a far fix, border crossings re-geocode, failure
///   yields '' (global default, retried later) — never the previous
///   place's country and never a pinned ''.
/// - The timezone is always derived from the coordinates themselves,
///   never from a stored zone that may belong to a previous place.
/// - Manual city/country names are exposed only in manual mode; in
///   GPS mode stale manual names are cleared, never displayed or
///   shared as if they described the GPS place.
class CalendarLocationContext {
  CalendarLocationContext._();

  /// Movement beyond this on open/resume means the saved times
  /// belong to a different place (same threshold as home resume).
  static const double relocationThresholdKm = 1;

  /// Minimum gap between fresh-fix checks (same throttle as home).
  static const Duration freshCheckThrottle = Duration(seconds: 60);

  static DateTime? _lastFreshCheckAt;
  static Future<({double lat, double lng})?>? _freshCheckInFlight;

  /// Test/delete hook: forget the fresh-check throttle/in-flight.
  static void resetFreshCheck() {
    _lastFreshCheckAt = null;
    _freshCheckInFlight = null;
  }

  static Future<CalendarLocationResult> load({
    LocationPermissionGateway? permissionGateway,
    DateTime? now,
    bool checkFreshFix = false,
    CalendarPositionProvider? positionProvider,
    CalendarCountryGeocoder? geocoder,
    int? epoch,
    Future<bool> Function()? cancelNotifications,
  }) => _load(
    permissionGateway: permissionGateway,
    now: now,
    checkFreshFix: checkFreshFix,
    positionProvider: positionProvider,
    geocoder: geocoder,
    epoch: epoch,
    cancelNotifications: cancelNotifications,
    restarted: false,
  );

  /// True when the saved mode is manual NOW (re-read after reload).
  /// A mode switch during an await (permission check, fresh fix)
  /// hands horizon ownership to the new mode's path: a cancel or
  /// GPS save prepared under the old mode must not land after it.
  static Future<bool> _isManualNow(SharedPreferences prefs) async {
    await prefs.reload();
    return prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ??
        false;
  }

  static Future<CalendarLocationResult> _load({
    LocationPermissionGateway? permissionGateway,
    DateTime? now,
    bool checkFreshFix = false,
    CalendarPositionProvider? positionProvider,
    CalendarCountryGeocoder? geocoder,
    int? epoch,
    Future<bool> Function()? cancelNotifications,
    required bool restarted,
  }) async {
    // Captured before any await/write and passed through every
    // multi-write path below: delete-my-data landing mid-load must
    // stop the writes and must not hand back a ready snapshot.
    final startEpoch = epoch ?? DataEpoch.current;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      // ── Coherent synchronous read of every key ──────────────────
      var lat = prefs.getDouble(BackgroundRescheduleService.prefsLat);
      var lng = prefs.getDouble(BackgroundRescheduleService.prefsLng);
      final isManual =
          prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ??
          false;
      var savedAtMs = prefs.getInt(
        BackgroundRescheduleService.prefsLocationSavedAt,
      );
      var country = (lat == null || lng == null)
          ? ''
          : LocationUtils.verifiedCachedCountry(prefs, lat, lng);
      final cityEn = prefs.getString(OnboardingCubit.kCachedCityName);
      final cityAr = prefs.getString(OnboardingCubit.kCachedCityNameAr);
      final countryEn = prefs.getString(OnboardingCubit.kCachedCountryName);
      final countryAr = prefs.getString(OnboardingCubit.kCachedCountryNameAr);
      final onboardingDone = prefs.getBool('onboarding_done') ?? false;
      // ─────────────────────────────────────────────────────────────

      final hasCoords =
          lat != null &&
          lng != null &&
          BackgroundRescheduleService.isValidCoordinate(lat, lng);

      if (!isManual) {
        // Read-only permission check: opening the calendar must not
        // pop a permission dialog. The gate's explicit action asks.
        final cubit = LocationPermissionCubit(gateway: permissionGateway);
        final permission = await cubit.checkPermission();
        await cubit.close();
        if (permission is! LocationPermissionGranted) {
          if (!hasCoords && !onboardingDone) {
            return const CalendarLocationResult(
              CalendarLocationGate.noLocation,
            );
          }
          // Mode changed while checking permission (manual city
          // picked meanwhile): its horizon is the new mode's, a
          // cancel prepared under GPS mode must not land on it.
          // Reload once under the new mode instead.
          if (await _isManualNow(prefs)) {
            if (restarted) {
              return const CalendarLocationResult(
                CalendarLocationGate.noLocation,
              );
            }
            return _load(
              permissionGateway: permissionGateway,
              now: now,
              checkFreshFix: checkFreshFix,
              positionProvider: positionProvider,
              geocoder: geocoder,
              epoch: startEpoch,
              cancelNotifications: cancelNotifications,
              restarted: true,
            );
          }
          if (!DataEpoch.isCurrent(startEpoch)) {
            return const CalendarLocationResult(
              CalendarLocationGate.noLocation,
            );
          }
          // Permission revoked for the GPS place: its adhan horizon
          // must not keep firing for a place we may no longer
          // locate. Explicit cancel — scheduling an empty plan is
          // guarded into keeping the old horizon.
          await (cancelNotifications ??
              NotificationService.instance.cancelAllPrayerNotifications)();
          return CalendarLocationResult(switch (permission) {
            LocationPermissionDeniedForever() =>
              CalendarLocationGate.permissionDeniedForever,
            LocationServiceDisabled() => CalendarLocationGate.serviceDisabled,
            _ => CalendarLocationGate.permissionDenied,
          });
        }

        if (checkFreshFix) {
          final fix = await _freshFix(positionProvider, now);
          // Manual city picked while the fix was in flight: do not
          // overwrite it with GPS coords; reload under manual mode.
          if (fix != null && await _isManualNow(prefs)) {
            if (restarted) {
              return const CalendarLocationResult(
                CalendarLocationGate.noLocation,
              );
            }
            return _load(
              permissionGateway: permissionGateway,
              now: now,
              checkFreshFix: false,
              positionProvider: positionProvider,
              geocoder: geocoder,
              epoch: startEpoch,
              cancelNotifications: cancelNotifications,
              restarted: true,
            );
          }
          if (fix != null &&
              BackgroundRescheduleService.isValidCoordinate(fix.lat, fix.lng)) {
            final movedKm = hasCoords
                ? LocationUtils.distanceKm(lat, lng, fix.lat, fix.lng)
                : double.infinity;
            if (movedKm > relocationThresholdKm) {
              // Travelled (or first fix): clear the old country
              // BEFORE saving the new coordinates, then resolve the
              // new country — same path as home/background.
              await LocationUtils.prepareForGpsFix(
                fix.lat,
                fix.lng,
                epoch: startEpoch,
              );
              await BackgroundRescheduleService.cacheLastLocation(
                fix.lat,
                fix.lng,
                manual: false,
                epoch: startEpoch,
              );
              country = await LocationUtils.resolveCountryForFix(
                fix.lat,
                fix.lng,
                geocoder: geocoder,
                epoch: startEpoch,
              );
              lat = fix.lat;
              lng = fix.lng;
              savedAtMs = DateTime.now().millisecondsSinceEpoch;
            } else if (hasCoords && _isStale(savedAtMs, now)) {
              // Stale (>7d / untrustworthy) saved GPS, but a fresh
              // fix CONFIRMS the same place (<=1 km): renew savedAt
              // instead of gating forever. A merely old-but-fresh
              // fix does not renew (movement <1 km test), and no
              // fix at all keeps the stale gate.
              await BackgroundRescheduleService.cacheLastLocation(
                fix.lat,
                fix.lng,
                manual: false,
                epoch: startEpoch,
              );
              lat = fix.lat;
              lng = fix.lng;
              savedAtMs = DateTime.now().millisecondsSinceEpoch;
              if (country.isEmpty) {
                country = await LocationUtils.resolveCountryForFix(
                  lat,
                  lng,
                  geocoder: geocoder,
                  epoch: startEpoch,
                );
              }
            } else if (country.isEmpty && hasCoords) {
              // Same place, country still unknown: retry resolving
              // (bounded + negative-cached) instead of pinning MWL.
              country = await LocationUtils.resolveCountryForFix(
                lat,
                lng,
                geocoder: geocoder,
                epoch: startEpoch,
              );
            }
          }
        } else if (country.isEmpty && hasCoords) {
          // Plain load with unknown country: one bounded retry so a
          // transient geocode failure during recovery does not pin
          // the global default method indefinitely.
          country = await LocationUtils.resolveCountryForFix(
            lat,
            lng,
            geocoder: geocoder,
            epoch: startEpoch,
          );
        }

        if (lat == null ||
            lng == null ||
            !BackgroundRescheduleService.isValidCoordinate(lat, lng)) {
          return CalendarLocationResult(
            onboardingDone
                ? CalendarLocationGate.staleGps
                : CalendarLocationGate.noLocation,
          );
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
        await _clearManualNames(prefs, startEpoch);
      } else if (!hasCoords) {
        return const CalendarLocationResult(CalendarLocationGate.noLocation);
      }

      if (!DataEpoch.isCurrent(startEpoch)) {
        return const CalendarLocationResult(CalendarLocationGate.noLocation);
      }
      final settings = await PrayerSettingsService.load(forceReload: true);
      if (!DataEpoch.isCurrent(startEpoch)) {
        return const CalendarLocationResult(CalendarLocationGate.noLocation);
      }
      final resolution = TimezoneResolver.resolve(
        latitude: lat,
        longitude: lng,
        // Manual city: only a zone anchored to that same city may
        // be reused; the global stored zone may be another place's.
        previousCachedZone: TimezoneResolver.anchoredPreviousCachedZone(
          storedZone: prefs.getString(TimezoneResolver.ianaTimezonePrefsKey),
          storedLatitude: prefs.getDouble(BackgroundRescheduleService.prefsLat),
          storedLongitude: prefs.getDouble(
            BackgroundRescheduleService.prefsLng,
          ),
          storedIsManual:
              prefs.getBool(BackgroundRescheduleService.prefsLocationManual) ??
              false,
          latitude: lat,
          longitude: lng,
          isManual: isManual,
        ),
        isManual: isManual,
      );
      // Manual failure with no anchored zone: error gate with no
      // snapshot, so no times are shown/shared under the city name
      // in an unrelated zone. (An anchored fallback stays ready but
      // flagged: labelled in UI, sharing blocked.)
      if (isManual &&
          resolution.isFallback &&
          resolution.source != TimezoneResolutionSource.previousCached) {
        return const CalendarLocationResult(
          CalendarLocationGate.timezoneUnresolved,
        );
      }
      return CalendarLocationResult(
        CalendarLocationGate.ready,
        PrayerLocationSnapshot(
          latitude: lat,
          longitude: lng,
          countryCode: country,
          // From the coordinates; fallback is flagged, never
          // persisted/shared as the place's zone.
          ianaTimezone: resolution.zone,
          timezoneIsFallback: resolution.isFallback,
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

  /// Throttled, de-duplicated fresh fix. Concurrent calendar loads
  /// share one in-flight check; the underlying position comes from
  /// [SharedLocationService], so a simultaneous home-resume check
  /// shares the same GPS round-trip instead of doubling it.
  static Future<({double lat, double lng})?> _freshFix(
    CalendarPositionProvider? positionProvider,
    DateTime? now,
  ) {
    final inFlight = _freshCheckInFlight;
    if (inFlight != null) return inFlight;
    final at = now ?? DateTime.now();
    final last = _lastFreshCheckAt;
    if (last != null && at.difference(last) < freshCheckThrottle) {
      return Future.value(null);
    }
    _lastFreshCheckAt = at;
    final future = () async {
      try {
        final pos = positionProvider != null
            ? await positionProvider().timeout(const Duration(seconds: 5))
            : await SharedLocationService.instance
                  .getCurrentLocation()
                  .timeout(const Duration(seconds: 5))
                  .then((p) => (lat: p.latitude, lng: p.longitude));
        return pos;
      } catch (_) {
        return null; // caller falls back to the saved location
      } finally {
        _freshCheckInFlight = null;
      }
    }();
    _freshCheckInFlight = future;
    return future;
  }

  /// Gate recovery ("allow / use my current location"): re-asks
  /// permission, takes a fresh fix through the same de-duplicated
  /// service home uses, clears any far-away old country before
  /// saving, resolves the new country, caches as GPS mode (clearing
  /// manual names), then reloads through the full gate above.
  /// [positionProvider]/[geocoder] are injectable for tests.
  static Future<CalendarLocationResult> refreshWithGps({
    LocationPermissionGateway? permissionGateway,
    CalendarPositionProvider? positionProvider,
    CalendarCountryGeocoder? geocoder,
    DateTime? now,
    int? epoch,
    Future<bool> Function()? cancelNotifications,
  }) async {
    final startEpoch = epoch ?? DataEpoch.current;
    final cubit = LocationPermissionCubit(gateway: permissionGateway);
    final permission = await cubit.requestPermission();
    await cubit.close();
    if (permission is! LocationPermissionGranted) {
      // Manual city picked while the request was in flight: its
      // horizon must not be cancelled by this GPS-denial path.
      final prefs = await SharedPreferences.getInstance();
      if (await _isManualNow(prefs)) {
        return load(
          permissionGateway: permissionGateway,
          now: now,
          epoch: startEpoch,
          cancelNotifications: cancelNotifications,
        );
      }
      if (!DataEpoch.isCurrent(startEpoch)) {
        return const CalendarLocationResult(CalendarLocationGate.noLocation);
      }
      // Returning to GPS but permission denied: cancel the previous
      // place's horizon explicitly (empty-plan scheduling is
      // guarded into keeping it).
      await (cancelNotifications ??
          NotificationService.instance.cancelAllPrayerNotifications)();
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
      if (!DataEpoch.isCurrent(startEpoch)) {
        return const CalendarLocationResult(CalendarLocationGate.noLocation);
      }
      // Manual city picked while the fix was in flight: keep it,
      // do not overwrite with GPS coords.
      final prefs = await SharedPreferences.getInstance();
      if (await _isManualNow(prefs)) {
        return load(
          permissionGateway: permissionGateway,
          now: now,
          epoch: startEpoch,
          cancelNotifications: cancelNotifications,
        );
      }
      await LocationUtils.prepareForGpsFix(pos.lat, pos.lng, epoch: startEpoch);
      await BackgroundRescheduleService.cacheLastLocation(
        pos.lat,
        pos.lng,
        manual: false,
        epoch: startEpoch,
      );
      await LocationUtils.resolveCountryForFix(
        pos.lat,
        pos.lng,
        geocoder: geocoder,
        epoch: startEpoch,
      );
    } catch (_) {
      return const CalendarLocationResult(CalendarLocationGate.staleGps);
    }
    return load(
      permissionGateway: permissionGateway,
      now: now,
      epoch: startEpoch,
      cancelNotifications: cancelNotifications,
    );
  }

  static bool _isStale(int? savedAtMs, DateTime? now) {
    if (savedAtMs == null) return true;
    final age = (now ?? DateTime.now()).difference(
      DateTime.fromMillisecondsSinceEpoch(savedAtMs),
    );
    return age.isNegative || age > BackgroundRescheduleService.maxLocationAge;
  }

  static Future<void> _clearManualNames(
    SharedPreferences prefs,
    int epoch,
  ) async {
    for (final key in const [
      OnboardingCubit.kCachedCityName,
      OnboardingCubit.kCachedCityNameAr,
      OnboardingCubit.kCachedCountryName,
      OnboardingCubit.kCachedCountryNameAr,
    ]) {
      if (!DataEpoch.isCurrent(epoch)) return;
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
  }
}
