import 'dart:async';
import 'package:flutter/foundation.dart';
import 'app_logger.dart';
import '../exceptions/app_exceptions.dart';

/// Implements circuit breaker + exponential backoff for API calls.
///
/// Circuit Breaker States:
/// - CLOSED: API calls proceed normally
/// - OPEN: API calls fail immediately (circuit "broken")
/// - HALF_OPEN: One call allowed to test if API recovered
///
/// Exponential Backoff Formula:
/// delay = baseDelay * (2 ^ attempt) + jitter

/// Internal circuit breaker states.
enum _CircuitState { closed, open, halfOpen }

class ApiRetryService {
  /// Configuration for retry strategy.
  final int maxRetries;
  final Duration baseDelay;
  final Duration maxDelay;
  final Duration circuitBreakerTimeout;
  final int failureThresholdForCircuitBreaker;

  // ── Circuit Breaker State ─────────────────────────────────────────────────

  _CircuitState _circuitState = _CircuitState.closed;
  int _failureCount = 0;
  DateTime? _circuitOpenedAt;

  // ── Constructor ───────────────────────────────────────────────────────────

  ApiRetryService({
    this.maxRetries = 3,
    this.baseDelay = const Duration(milliseconds: 500),
    this.maxDelay = const Duration(seconds: 30),
    this.circuitBreakerTimeout = const Duration(minutes: 5),
    this.failureThresholdForCircuitBreaker = 5,
  });

  // ── Public API ────────────────────────────────────────────────────────────

  /// Executes a function with retry + circuit breaker logic.
  ///
  /// Example:
  /// ```dart
  /// final result = await retryCall(
  ///   endpointName: 'fetchPrayerTimes',
  ///   call: () => apiService.fetchPrayerTimes(...),
  /// );
  /// ```
  Future<T> retryCall<T>({
    required String endpointName,
    required Future<T> Function() call,
  }) async {
    // Check circuit breaker state before attempting call
    if (_circuitState == _CircuitState.open) {
      _updateCircuitState();
      if (_circuitState == _CircuitState.open) {
        AppLogger.apiCircuitBreaker(
          endpointName,
          state: 'OPEN — rejecting call',
        );
        throw ApiException(
          message: 'Circuit breaker is open — API temporarily unavailable',
          statusCode: 503,
          endpoint: endpointName,
        );
      }
    }

    // Attempt call with retries
    Object? lastError;
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final result = await call();
        _onSuccess(endpointName);
        return result;
      } catch (error, stackTrace) {
        lastError = error;
        final isLastAttempt = attempt == maxRetries;

        if (isLastAttempt) {
          _onFailure(endpointName);
          AppLogger.apiFailure(
            endpointName,
            error: error.toString(),
            statusCode: _getStatusCode(error),
            durationMs: 0,
            stackTrace: stackTrace,
          );
          rethrow;
        } else {
          // Calculate backoff delay
          final delay = _calculateBackoffDelay(attempt);
          final reason =
              'Attempt ${attempt + 1}/$maxRetries failed with "$error" — '
              'retrying after ${delay.inMilliseconds}ms';
          AppLogger.apiRetry(
            endpointName,
            attempt: attempt + 1,
            reason: reason,
          );
          await Future.delayed(delay);
        }
      }
    }

    throw lastError ??
        ApiException(
          message: 'Unknown error during retry',
          statusCode: 500,
          endpoint: endpointName,
        );
  }

  // ── Circuit Breaker Logic ─────────────────────────────────────────────────

  void _onSuccess(String endpoint) {
    if (_circuitState == _CircuitState.halfOpen) {
      // Recovered! Close the circuit
      _circuitState = _CircuitState.closed;
      _failureCount = 0;
      _circuitOpenedAt = null;
      AppLogger.apiCircuitBreaker(
        endpoint,
        state: 'CLOSED — recovery confirmed',
      );
    } else if (_circuitState == _CircuitState.closed) {
      _failureCount = 0; // Reset failure count on success
    }
  }

  void _onFailure(String endpoint) {
    _failureCount++;

    if (_failureCount >= failureThresholdForCircuitBreaker &&
        _circuitState == _CircuitState.closed) {
      // Too many failures — open the circuit
      _circuitState = _CircuitState.open;
      _circuitOpenedAt = DateTime.now();
      AppLogger.apiCircuitBreaker(
        endpoint,
        state: 'OPEN — failure threshold exceeded ($_failureCount failures)',
      );
    }
  }

  void _updateCircuitState() {
    if (_circuitState == _CircuitState.open && _circuitOpenedAt != null) {
      final elapsed = DateTime.now().difference(_circuitOpenedAt!);
      if (elapsed > circuitBreakerTimeout) {
        // Try to recover
        _circuitState = _CircuitState.halfOpen;
        AppLogger.apiCircuitBreaker(
          'ApiRetry',
          state: 'HALF_OPEN — testing recovery after ${elapsed.inSeconds}s',
        );
      }
    }
  }

  // ── Backoff Calculation ───────────────────────────────────────────────────

  Duration _calculateBackoffDelay(int attempt) {
    // Exponential backoff: baseDelay * (2 ^ attempt)
    final exponentialMs =
        baseDelay.inMilliseconds * (1 << attempt); // 2^attempt
    int delayMs = exponentialMs;
    if (delayMs > maxDelay.inMilliseconds) delayMs = maxDelay.inMilliseconds;

    // Add jitter (±20%) — guard against zero-range
    final jitterRange = delayMs ~/ 5;
    int jitter = 0;
    if (jitterRange > 0) {
      jitter = (identityHashCode(this) % jitterRange) - (jitterRange ~/ 2);
    }

    return Duration(milliseconds: delayMs + jitter);
  }

  // ── Helper Methods ────────────────────────────────────────────────────────

  static int _getStatusCode(Object error) {
    if (error is ApiException) return error.statusCode;
    if (error.toString().contains('timed out')) return 408;
    return 500;
  }

  /// Resets the circuit breaker to CLOSED state (for testing).
  @visibleForTesting
  void reset() {
    _circuitState = _CircuitState.closed;
    _failureCount = 0;
    _circuitOpenedAt = null;
  }

  /// Gets the current circuit state (for testing).
  @visibleForTesting
  String getCircuitState() => _circuitState.toString().split('.').last;

  /// Gets failure count (for testing).
  @visibleForTesting
  int getFailureCount() => _failureCount;
}
