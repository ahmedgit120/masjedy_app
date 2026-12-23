import 'package:mosques_app/core/services/app_logger.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Debug-only bloc lifecycle logging. State and error OBJECTS are
/// never logged: states carry prayer times with coordinates,
/// country and zone, and errors can embed the same. Only bloc and
/// state type names are recorded (AppLogger additionally
/// sanitizes every line as a safety net).
class AppBlocObserver extends BlocObserver {
  @override
  void onCreate(BlocBase bloc) {
    super.onCreate(bloc);
    AppLogger.log('Bloc Created: ${bloc.runtimeType}');
  }

  @override
  void onChange(BlocBase bloc, Change change) {
    super.onChange(bloc, change);
    AppLogger.log(
      'Bloc Change in ${bloc.runtimeType}: '
      '${change.currentState.runtimeType} -> '
      '${change.nextState.runtimeType}',
    );
  }

  @override
  void onError(BlocBase bloc, Object error, StackTrace stackTrace) {
    // Error type only — the error object itself may embed
    // coordinates/zone/country and must not reach a log line.
    AppLogger.log('Bloc Error in ${bloc.runtimeType}: ${error.runtimeType}');
    super.onError(bloc, error, stackTrace);
  }

  @override
  void onClose(BlocBase bloc) {
    AppLogger.log('Bloc Closed: ${bloc.runtimeType}');
    super.onClose(bloc);
  }
}
