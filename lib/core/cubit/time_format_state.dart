import 'package:equatable/equatable.dart';

class TimeFormatState extends Equatable {
  final bool is24Hour;

  const TimeFormatState({required this.is24Hour});

  @override
  List<Object?> get props => [is24Hour];
}
