import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';

import 'location_permission_state.dart';

/// Platform calls behind the permission gate, injectable for tests.
abstract interface class LocationPermissionGateway {
  Future<bool> isLocationServiceEnabled();
  Future<LocationPermission> checkPermission();
  Future<LocationPermission> requestPermission();
}

class GeolocatorPermissionGateway implements LocationPermissionGateway {
  const GeolocatorPermissionGateway();

  @override
  Future<bool> isLocationServiceEnabled() =>
      Geolocator.isLocationServiceEnabled();

  @override
  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();

  @override
  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();
}

/// Location permission gate, re-verified on every app open and resume.
///
/// One-time grants ("allow once" on Android, "Allow Once" on iOS) report
/// as [LocationPermission.whileInUse] for that session only; on the next
/// launch the platform reports [LocationPermission.denied] again. So the
/// rule is simple and matches the product decision: whenever permission
/// is not currently granted, ask again on this open — until the user
/// grants while-in-use/always. Permanently-denied and service-disabled
/// never trigger a request loop; the UI shows the accept-permission
/// screen with a settings button instead.
class LocationPermissionCubit extends Cubit<LocationPermissionState> {
  LocationPermissionCubit({LocationPermissionGateway? gateway})
    : _gateway = gateway ?? const GeolocatorPermissionGateway(),
      super(LocationPermissionInitial());

  final LocationPermissionGateway _gateway;
  bool _requestInFlight = false;

  bool get isGranted => state is LocationPermissionGranted;

  /// Read-only check; never shows the system dialog.
  Future<LocationPermissionState> checkPermission() async {
    final next = await _readCurrent();
    _emit(next);
    return state;
  }

  /// Check, and if permission is merely denied (including an expired
  /// one-time grant), ask again right now. Called on every app open and
  /// every resume, so "allow once" users are re-asked each time until
  /// they grant a lasting permission.
  Future<LocationPermissionState> ensurePermissionForAppOpen() async {
    var current = await _readCurrent();
    _emit(current);
    if (current is LocationPermissionDenied) {
      current = await _request();
      _emit(current);
    }
    return state;
  }

  /// Explicit user action (permission screen button / mosques tab).
  /// Still never loops on permanently-denied or service-disabled.
  Future<LocationPermissionState> requestPermission() async {
    final current = await _readCurrent();
    if (current is LocationPermissionGranted ||
        current is LocationPermissionDeniedForever ||
        current is LocationServiceDisabled) {
      _emit(current);
      return state;
    }
    final next = await _request();
    _emit(next);
    return state;
  }

  Future<LocationPermissionState> _readCurrent() async {
    try {
      final serviceEnabled = await _gateway.isLocationServiceEnabled();
      if (!serviceEnabled) return LocationServiceDisabled();
      return _fromPermission(await _gateway.checkPermission());
    } catch (_) {
      return LocationPermissionDenied();
    }
  }

  Future<LocationPermissionState> _request() async {
    if (_requestInFlight) return state;
    _requestInFlight = true;
    try {
      final serviceEnabled = await _gateway.isLocationServiceEnabled();
      if (!serviceEnabled) return LocationServiceDisabled();
      return _fromPermission(await _gateway.requestPermission());
    } catch (_) {
      return LocationPermissionDenied();
    } finally {
      _requestInFlight = false;
    }
  }

  void _emit(LocationPermissionState next) {
    if (!isClosed) emit(next);
  }

  LocationPermissionState _fromPermission(LocationPermission permission) =>
      switch (permission) {
        LocationPermission.always ||
        LocationPermission.whileInUse => LocationPermissionGranted(),
        LocationPermission.deniedForever => LocationPermissionDeniedForever(),
        // denied and unableToDetermine both mean "not granted, askable".
        _ => LocationPermissionDenied(),
      };
}
