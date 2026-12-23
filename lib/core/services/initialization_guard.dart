import 'package:flutter/foundation.dart';
import 'app_logger.dart';

/// Internal state of an initialization guard entry.
enum _InitState { notStarted, inProgress, complete, failed }

/// Guards against multiple initializations of critical services.
///
/// Usage:
/// ```dart
/// if (InitializationGuard.tryInit('MyService')) {
///   await _complexInit();
///   InitializationGuard.markReady('MyService');
/// }
/// ```
class InitializationGuard {
  static final Map<String, _InitState> _states = {};

  /// Attempts to mark a service as "initializing".
  ///
  /// Returns true if initialization can proceed (first call or after failure).
  /// Returns false if already initializing or completed.
  static bool tryInit(String serviceName) {
    final state = _states[serviceName] ?? _InitState.notStarted;

    if (state == _InitState.complete) {
      AppLogger.log('[InitGuard] $serviceName already initialized, skipping');
      return false;
    }

    if (state == _InitState.inProgress) {
      AppLogger.log(
        '[InitGuard] $serviceName initialization in progress, skipping',
      );
      return false;
    }

    _states[serviceName] = _InitState.inProgress;
    AppLogger.bgTaskStart('InitGuard.$serviceName');
    return true;
  }

  /// Marks a service as successfully initialized.
  static void markReady(String serviceName) {
    _states[serviceName] = _InitState.complete;
    AppLogger.bgTaskComplete('InitGuard.$serviceName', durationMs: 0);
  }

  /// Marks a service initialization as failed (allows retry).
  static void markFailed(String serviceName, {required String reason}) {
    _states[serviceName] = _InitState.failed;
    AppLogger.bgTaskFailure('InitGuard.$serviceName', error: reason);
  }

  /// Resets one service (e.g. background tasks after delete-my-data
  /// cancelled them, so onboarding can register them again).
  static void reset(String serviceName) => _states.remove(serviceName);

  /// Resets all initialization states (for testing).
  @visibleForTesting
  static void resetAll() => _states.clear();

  /// Gets the current state of a service.
  @visibleForTesting
  static String getState(String serviceName) {
    return (_states[serviceName] ?? _InitState.notStarted).toString();
  }
}
