import 'package:equatable/equatable.dart';
import '../models/mosque_detail_model.dart';

abstract class MosqueDetailsState extends Equatable {
  const MosqueDetailsState();

  @override
  List<Object?> get props => [];
}

class MosqueDetailsInitial extends MosqueDetailsState {
  const MosqueDetailsInitial();
}

class MosqueDetailsLoading extends MosqueDetailsState {
  const MosqueDetailsLoading();
}

class MosqueDetailsSuccess extends MosqueDetailsState {
  final MosqueDetailModel mosque;
  const MosqueDetailsSuccess(this.mosque);

  @override
  List<Object?> get props => [mosque];
}

class MosqueDetailsError extends MosqueDetailsState {
  final String message;
  const MosqueDetailsError(this.message);

  @override
  List<Object?> get props => [message];
}
