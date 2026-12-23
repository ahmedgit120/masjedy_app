import 'package:flutter/foundation.dart';
import 'package:mosques_app/core/services/app_logger.dart';
import 'package:geolocator/geolocator.dart';

class LocationService {
  Future<Position> getCurrentLocation() async {
    AppLogger.log('[Loc] A — isLocationServiceEnabled?');
    final serviceEnabled = await Geolocator.isLocationServiceEnabled().timeout(
      const Duration(seconds: 5),
    );
    AppLogger.log('[Loc] B — serviceEnabled=$serviceEnabled');
    if (!serviceEnabled) {
      throw Exception(
        'Location services are disabled. '
        'Please enable GPS on your device and try again.',
      );
    }

    AppLogger.log('[Loc] C — checkPermission');
    final permission = await Geolocator.checkPermission().timeout(
      const Duration(seconds: 5),
    );
    AppLogger.log('[Loc] D — permission=$permission');

    // Only guard; permission requesting belongs to HomeCubit / the caller.
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception(
        'Location permission is not granted. '
        'Please allow location access in app settings.',
      );
    }

    if (kDebugMode) {
      AppLogger.log(
        '[Loc] E — getCurrentPosition (timeout 15s, HIGH accuracy)',
      );
    }
    final pos =
        await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        ).timeout(
          const Duration(seconds: 15),
          onTimeout: () => throw Exception(
            'Location timed out. Please ensure GPS is enabled and try again.',
          ),
        );
    if (kDebugMode) {
      // Never log exact coordinates, even in debug builds.
      AppLogger.log(
        '[Loc] F — position received (accuracy~${pos.accuracy.round()}m)',
      );
    }
    return pos;
  }

  /// Returns a continuous position stream filtered at the OS level.
  ///
  /// [distanceFilter] — minimum metres the device must move before the OS
  /// emits a new position (saves battery). The app-level threshold check in
  /// [MosqueSearchCubit] is separate and coarser.
  Stream<Position> getPositionStream({int distanceFilter = 50}) {
    return Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: distanceFilter,
      ),
    );
  }

  static Future<bool> hasPermission() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.whileInUse ||
          p == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPermission() async {
    try {
      final p = await Geolocator.requestPermission();
      return p == LocationPermission.whileInUse ||
          p == LocationPermission.always;
    } catch (_) {
      return false;
    }
  }
}
