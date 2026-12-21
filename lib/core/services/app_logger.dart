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
  static const String _errorTag = '[ERROR]';

  // ── API Logging ───────────────────────────────────────────────────────────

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

  // ── Timezone Logging ──────────────────────────────────────────────────────

  // ── Performance Logging ───────────────────────────────────────────────────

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
    // Debug builds only: release builds emit no logs at all, so no
    // location, timing, or error details leak into device logs.
    if (!kDebugMode) return;
    debugPrint('[$severity] $message');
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
