import 'package:equatable/equatable.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

enum MosqueErrorType { network, location, server }

/// Why nearby mosques cannot use the device location right now.
enum MosquePermissionIssue {
  /// Denied, but the system prompt can still be shown.
  denied,

  /// Denied forever; only app settings can re-enable it.
  permanentlyDenied,

  /// Device location services (GPS) are switched off.
  serviceDisabled,
}

abstract class MosqueSearchState extends Equatable {
  const MosqueSearchState();

  @override
  List<Object?> get props => [];
}

class MosqueSearchInitial extends MosqueSearchState {
  const MosqueSearchInitial();
}

class MosqueSearchLocating extends MosqueSearchState {
  const MosqueSearchLocating();
}

class MosqueSearchLoading extends MosqueSearchState {
  const MosqueSearchLoading();
}

class MosqueSearchSuccess extends MosqueSearchState {
  final List<MosqueModel> mosques;
  const MosqueSearchSuccess(this.mosques);

  @override
  List<Object?> get props => [mosques];
}

/// Explicit permission state: the screen shows request/settings
/// actions (and manual city choice) instead of a blank page.
class MosqueSearchPermissionDenied extends MosqueSearchState {
  final MosquePermissionIssue issue;
  const MosqueSearchPermissionDenied(this.issue);

  bool get permanentlyDenied =>
      issue == MosquePermissionIssue.permanentlyDenied;
  bool get serviceDisabled => issue == MosquePermissionIssue.serviceDisabled;

  @override
  List<Object?> get props => [issue];
}

class MosqueSearchError extends MosqueSearchState {
  final String message;
  final bool canRetry;
  final MosqueErrorType errorType;
  const MosqueSearchError(
    this.message, {
    this.canRetry = true,
    this.errorType = MosqueErrorType.network,
  });

  @override
  List<Object?> get props => [message, canRetry, errorType];
}
