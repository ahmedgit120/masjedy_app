import 'package:geolocator/geolocator.dart';
import 'location_service.dart';

/// Singleton that de-duplicates concurrent [getCurrentLocation] calls.
///
/// When multiple cubits request the device position at the same time only
/// one GPS call is made; all callers share the same [Future] and receive
/// the same [Position]. The result is also cached for [_cacheDuration] so
/// rapid sequential calls skip a second hardware round-trip.
class SharedLocationService {
  SharedLocationService._();
  static final SharedLocationService instance = SharedLocationService._();

  static const _cacheDuration = Duration(seconds: 30);

  /// Shared relocation policy for home-resume and calendar-open
  /// fresh-fix checks: movement beyond this re-aims prayer times,
  /// and checks are throttled to this gap so rapid foreground flips
  /// (or home+calendar racing) never spin the GPS repeatedly. The
  /// in-flight/cache de-duplication below is the second layer.
  static const double relocationThresholdMeters = 1000;
  static const Duration positionCheckThrottle = Duration(seconds: 60);

  final _inner = LocationService();
  Future<Position>? _pending;
  Position? _cached;
  DateTime? _cachedAt;

  Future<Position> getCurrentLocation() async {
    final cached = _cached;
    final cachedAt = _cachedAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheDuration) {
      return cached;
    }

    // De-duplicate: if a request is already in flight return the same Future.
    _pending ??= _fetchAndCache();
    try {
      return await _pending!;
    } finally {
      _pending = null;
    }
  }

  /// Call this when you know the cached position is stale (e.g. after a long
  /// app backgrounding) so the next [getCurrentLocation] hits the GPS.
  void invalidateCache() {
    _cached = null;
    _cachedAt = null;
  }

  /// Delete-my-data: forget the cached position entirely. An
  /// in-flight fetch may still complete for its original caller,
  /// but its result is not cached after a reset.
  void reset() {
    _cached = null;
    _cachedAt = null;
    _generation++;
  }

  int _generation = 0;

  Future<Position> _fetchAndCache() async {
    final generation = _generation;
    final pos = await _inner.getCurrentLocation();
    if (generation == _generation) {
      _cached = pos;
      _cachedAt = DateTime.now();
    }
    return pos;
  }
}
