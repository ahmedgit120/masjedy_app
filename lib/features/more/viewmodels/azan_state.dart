import 'package:equatable/equatable.dart';

class AzanState extends Equatable {
  final bool isAzanEnabled;

  const AzanState({this.isAzanEnabled = false});

  AzanState copyWith({bool? isAzanEnabled}) =>
      AzanState(isAzanEnabled: isAzanEnabled ?? this.isAzanEnabled);

  @override
  List<Object?> get props => [isAzanEnabled];
}
