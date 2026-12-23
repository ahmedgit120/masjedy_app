import 'package:equatable/equatable.dart';
import 'package:mosques_app/features/home/model/home_model.dart';

abstract class HomeState extends Equatable {
  const HomeState();
}

class HomeInitial extends HomeState {
  const HomeInitial();

  @override
  List<Object?> get props => [];
}

class HomeLoading extends HomeState {
  const HomeLoading();

  @override
  List<Object?> get props => [];
}

/// Prayer times successfully loaded and ready to display.
///
/// [currentPrayerName] is included in equality so that prayer transitions
/// (same data, different active prayer) trigger BlocBuilder rebuilds.
class HomeLoaded extends HomeState {
  final AladhanPrayerTimesModel prayerTimes;
  final List<PrayerModel> prayers;
  final String? currentPrayerName;

  /// True when scheduling prayer notifications for [prayerTimes]
  /// failed, so the UI can warn once instead of failing silently.
  final bool schedulingFailed;

  const HomeLoaded({
    required this.prayerTimes,
    required this.prayers,
    this.currentPrayerName,
    this.schedulingFailed = false,
  });

  @override
  List<Object?> get props => [prayerTimes, currentPrayerName, schedulingFailed];
}

/// Prayer times failed to load.
///
/// [statusCode] helps distinguish between different error types:
/// - 0: Network error (no internet)
/// - 408: Timeout
/// - 429: Rate limited
/// - 500+: Server error
/// - null: Unknown error
class HomeError extends HomeState {
  final String message;
  final int? statusCode;

  /// True when the user's manually picked city could not be
  /// calculated. The UI offers retry / change-city; the app must
  /// never silently fall back to GPS in this case.
  final bool manualCityFailed;

  const HomeError({
    required this.message,
    this.statusCode,
    this.manualCityFailed = false,
  });

  @override
  List<Object?> get props => [message, statusCode, manualCityFailed];

  /// Whether this is a network connectivity error.
  bool get isNetworkError => statusCode == 0;

  /// Whether this is a timeout error.
  bool get isTimeout => statusCode == 408;

  /// Whether this is a rate limit error.
  bool get isRateLimited => statusCode == 429;

  /// Whether this is a server error (5xx).
  bool get isServerError => statusCode != null && statusCode! >= 500;
}

/// GPS location permission was denied and cannot proceed.
class HomePermissionDenied extends HomeState {
  final String message;

  /// True when the system will no longer show the permission prompt,
  /// so the only way forward is the app settings screen.
  final bool permanentlyDenied;

  const HomePermissionDenied({
    required this.message,
    this.permanentlyDenied = false,
  });

  @override
  List<Object?> get props => [message, permanentlyDenied];
}
