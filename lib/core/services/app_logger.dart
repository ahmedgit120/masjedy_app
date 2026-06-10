import 'dart:developer' as dev;
import 'package:flutter/foundation.dart';

/// Production-grade centralized logging service.
///
/// Categorizes logs by type for filtering and analysis:
/// - API: Aladhan API calls, retries, fallbacks
/// - Cubit: State transitions, emits
/// - Background: Workmanager tasks
/// - Notification: Scheduling, channels
/// - Location: GPS, permissions, caching
/// - Timezone: Initialization, resolution
/// - Performance: Timing, resource usage
/// - Error: Exceptions, failures
class AppLogger {
  AppLogger._();

  static const String _apiTag = '[API]';
  static const String _cubitTag = '[Cubit]';
  static const String _bgTag = '[BG]';
  static const String _notifTag = '[Notif]';
  static const String _locationTag = '[Location]';
  static const String _tzTag = '[TZ]';
  static const String _perfTag = '[Perf]';
  static const String _errorTag = '[ERROR]';

  // ── API Logging ───────────────────────────────────────────────────────────

  /// Log API call initiation with parameters.
  ///
  /// Example:
  /// ```dart
  /// AppLogger.apiCall('fetchPrayerTimes', {
  ///   'latitude': 24.7136,
  ///   'longitude': 46.6753,
  ///   'method': 2,
  /// });
  /// ```
  static void apiCall(String endpoint, Map<String, dynamic> params) {
    final paramStr = params.entries
        .map((e) => '${e.key}=${e.value}')
        .join(', ');
    _log('$_apiTag $endpoint($paramStr)', tag: 'api_call');
  }

  /// Log successful API response.
  static void apiSuccess(
    String endpoint, {
    required int statusCode,
    required int durationMs,
  }) {
    _log(
      '$_apiTag $endpoint SUCCESS (${durationMs}ms, code=$statusCode)',
      tag: 'api_success',
      severity: 'success',
    );
  }

  /// Log API failure with error details.
  static void apiFailure(
    String endpoint, {
    required String error,
    required int statusCode,
    required int durationMs,
    StackTrace? stackTrace,
  }) {
    _log(
      '$_apiTag $endpoint FAILED (${durationMs}ms, code=$statusCode): $error',
      tag: 'api_failure',
      severity: 'error',
      stackTrace: stackTrace,
    );
  }

  /// Log API retry attempt.
  static void apiRetry(
    String endpoint, {
    required int attempt,
    required String reason,
  }) {
    _log('$_apiTag $endpoint RETRY #$attempt: $reason', tag: 'api_retry');
  }

  /// Log fallback to cache or local calculation.
  static void apiFallback(
    String endpoint, {
    required String reason,
    required String fallbackSource,
  }) {
    _log(
      '$_apiTag $endpoint FALLBACK to $fallbackSource: $reason',
      tag: 'api_fallback',
      severity: 'warning',
    );
  }

  /// Log API circuit breaker state.
  static void apiCircuitBreaker(String endpoint, {required String state}) {
    _log(
      '$_apiTag $endpoint CIRCUIT_BREAKER: $state',
      tag: 'api_circuit_breaker',
    );
  }

  // ── Cubit Logging ─────────────────────────────────────────────────────────

  /// Log state emission.
  static void cubitEmit(String cubename, String stateName, {String? details}) {
    final msg = details != null ? '$stateName ($details)' : stateName;
    _log('$_cubitTag $cubename emit($msg)', tag: 'cubit_emit');
  }

  /// Log event received by cubit.
  static void cubitEvent(String cubname, String eventName) {
    _log('$_cubitTag $cubname event($eventName)', tag: 'cubit_event');
  }

  /// Log cubit error.
  static void cubitError(
    String cubname,
    String error, {
    StackTrace? stackTrace,
  }) {
    _log(
      '$_cubitTag $cubname ERROR: $error',
      tag: 'cubit_error',
      severity: 'error',
      stackTrace: stackTrace,
    );
  }

  // ── Background Task Logging ───────────────────────────────────────────────

  /// Log background task start.
  static void bgTaskStart(String taskName, {String? details}) {
    final msg = details != null ? 'START: $details' : 'START';
    _log('$_bgTag $taskName $msg', tag: 'bg_task_start');
  }

  /// Log background task completion.
  static void bgTaskComplete(String taskName, {required int durationMs}) {
    _log(
      '$_bgTag $taskName COMPLETE (${durationMs}ms)',
      tag: 'bg_task_complete',
      severity: 'success',
    );
  }

  /// Log background task failure.
  static void bgTaskFailure(
    String taskName, {
    required String error,
    StackTrace? stackTrace,
  }) {
    _log(
      '$_bgTag $taskName FAILED: $error',
      tag: 'bg_task_failure',
      severity: 'error',
      stackTrace: stackTrace,
    );
  }

  // ── Notification Logging ──────────────────────────────────────────────────

  /// Log notification scheduling.
  static void notifSchedule(
    String prayerName, {
    required int count,
    required String timezone,
  }) {
    _log(
      '$_notifTag Schedule $count notifications for $prayerName (tz=$timezone)',
      tag: 'notif_schedule',
    );
  }

  /// Log notification channel creation.
  static void notifChannel(String channelId, String channelName) {
    _log(
      '$_notifTag Create channel: $channelId ($channelName)',
      tag: 'notif_channel',
    );
  }

  /// Log notification init.
  static void notifInit({required String status}) {
    _log('$_notifTag Init: $status', tag: 'notif_init');
  }

  // ── Location Logging ──────────────────────────────────────────────────────

  /// Log GPS fetch.
  static void locationFetch({required int durationMs, String? status}) {
    final msg = status != null ? '($status)' : '';
    _log('$_locationTag GPS fetch ${durationMs}ms $msg', tag: 'location_fetch');
  }

  /// Log location cache hit/miss.
  static void locationCache({required bool hit, required int ageSecs}) {
    final msg = hit ? 'HIT' : 'MISS';
    _log('$_locationTag Cache $msg (age=${ageSecs}s)', tag: 'location_cache');
  }

  // ── Timezone Logging ──────────────────────────────────────────────────────

  /// Log timezone resolution.
  static void tzResolve({required String result, required String source}) {
    _log('$_tzTag Resolved to $result from $source', tag: 'tz_resolve');
  }

  /// Log timezone initialization.
  static void tzInit({required String status}) {
    _log('$_tzTag Init: $status', tag: 'tz_init');
  }

  // ── Performance Logging ───────────────────────────────────────────────────

  /// Log performance metric.
  static void perfMeasure(
    String operation, {
    required int durationMs,
    String? details,
  }) {
    final msg = details != null ? '$operation: $details' : operation;
    _log('$_perfTag $msg (${durationMs}ms)', tag: 'perf_measure');
  }

  // ── Error Logging ─────────────────────────────────────────────────────────

  /// Log an exception.
  static void exception(
    String context,
    Object error, {
    StackTrace? stackTrace,
  }) {
    _log(
      '$_errorTag $context: $error',
      tag: 'exception',
      severity: 'error',
      stackTrace: stackTrace,
    );
  }

  // ── Internal Helper ───────────────────────────────────────────────────────

  static void _log(
    String message, {
    required String tag,
    String severity = 'info',
    StackTrace? stackTrace,
  }) {
    // In debug mode, print to console
    if (kDebugMode) {
      debugPrint('[$severity] $message');
    }

    // Always log via dev.log for structured logging
    dev.log(
      message,
      name: tag,
      level: _severityToLevel(severity),
      stackTrace: stackTrace,
    );
  }

  static int _severityToLevel(String severity) {
    return switch (severity) {
      'success' => 200,
      'warning' => 800,
      'error' => 1000,
      _ => 500,
    };
  }
}
