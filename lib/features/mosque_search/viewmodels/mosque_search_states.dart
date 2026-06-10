import 'package:equatable/equatable.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

enum MosqueErrorType { network, location, server }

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
