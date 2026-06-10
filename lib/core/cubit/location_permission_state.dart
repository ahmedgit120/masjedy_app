import 'package:equatable/equatable.dart';

abstract class LocationPermissionState extends Equatable {
  const LocationPermissionState();

  @override
  List<Object?> get props => [];
}

class LocationPermissionInitial extends LocationPermissionState {
  const LocationPermissionInitial();
}

class LocationPermissionGranted extends LocationPermissionState {
  const LocationPermissionGranted();
}

class LocationPermissionDenied extends LocationPermissionState {
  const LocationPermissionDenied();
}

class LocationPermissionDeniedForever extends LocationPermissionState {
  const LocationPermissionDeniedForever();
}

class LocationServiceDisabled extends LocationPermissionState {
  const LocationServiceDisabled();
}
