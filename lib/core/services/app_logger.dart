import 'dart:developer' as dev;
import 'package:flutter/foundation.dart';

/// Centralized logging service — the ONLY logging entry point.
///
/// All output is debug-build only ([kDebugMode]): release builds emit
/// nothing, so no location, timing, payload, or error detail can leak
/// into device logs. Messages are additionally sanitized (see
/// [sanitize]) so even debug logs never carry full URLs with query
/// strings (coordinates/API params), coordinate pairs, or long
/// payloads. Callers must still not pass secrets or precise
/// coordinates; sanitizing is a safety net, not a licence.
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

  /// General-purpose log line for callers without a specific
  /// category. Same guarantees as every other method here:
  /// debug-build only and sanitized (no full URLs/query strings,
  /// coordinate pairs, or long tokens). Prefer a categorized method
  /// when one fits; never pass secrets or precise coordinates.
  static void log(String message) {
    _log(message, tag: 'app');
  }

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

  /// Log notification scheduling. Deliberately takes no timezone
  /// or country: a zone/country in a debug log is location data,
  /// and the count is all scheduling diagnostics need.
  static void notifSchedule(String prayerName, {required int count}) {
    _log(
      '$_notifTag Schedule $count notifications for $prayerName',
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
    if (!kDebugMode) return;
    final safe = sanitize(message);
    debugPrint('[$severity] $safe');
    dev.log(
      safe,
      name: tag,
      level: _severityToLevel(severity),
      stackTrace: stackTrace,
    );
  }

  static final RegExp _urlPattern = RegExp(r'https?://[^\s)\]]+');
  static final RegExp _coordinatePair = RegExp(
    r'-?\d{1,3}\.\d{4,}\s*[,/ ]\s*-?\d{1,3}\.\d{4,}',
  );

  /// Labelled coordinates in any common spelling: `lat: 30.044420`,
  /// `lng=31.235712`, `latitude: ..`, `longitude=..`, `lon: ..`.
  /// The whole label+value is removed (not just the number), so
  /// neither the precise value nor a `lat:`/`lng:` marker with a
  /// recoverable value survives.
  static final RegExp _labelledCoordinate = RegExp(
    r'\b(?:lat|latitude|lng|lon|long|longitude)\s*[:=]\s*-?\d+(?:\.\d+)?',
    caseSensitive: false,
  );

  /// A standalone high-precision decimal (5+ fractional digits) is
  /// treated as a precise coordinate even without a pair/label.
  /// Ordinary log numbers (counts, durations, 1-2 decimal
  /// accuracies, version strings) do not match.
  static final RegExp _preciseDecimal = RegExp(r'-?\d{1,3}\.\d{5,}');

  /// IANA zone names are location data in a log line.
  static final RegExp _ianaZone = RegExp(
    r'\b(?:Africa|America|Antarctica|Arctic|Asia|Atlantic|Australia|'
    r'Europe|Indian|Pacific|Etc)/[A-Za-z][A-Za-z_+\-]*(?:/[A-Za-z][A-Za-z_+\-]*)?',
  );

  /// Labelled zone/country values: `tz=..`, `timezone: ..`,
  /// `ianaTimezone=..`, `countryCode=EG`, `country: Egypt`.
  static final RegExp _labelledZoneOrCountry = RegExp(
    r'\b(?:tz|timezone|iana_?timezone|zone|country_?code|country)'
    r'\s*[:=]\s*[^\s,;)\]]+',
    caseSensitive: false,
  );
  static final RegExp _longToken = RegExp(r'[A-Za-z0-9_\-]{40,}');

  /// Strips anything that must never reach a log line: URL query
  /// strings/fragments (they carry coordinates and API parameters),
  /// precise coordinates (paired, labelled `lat:`/`lng:`-style, or
  /// standalone high-precision decimals), IANA zone names and
  /// labelled zone/country values, and long opaque tokens
  /// (keys/payload blobs). The result is length-capped. Pure and
  /// unit-testable. Callers must still not pass location data in
  /// the first place; this is the safety net, not a licence.
  static String sanitize(String message) {
    var out = message.replaceAllMapped(_urlPattern, (m) {
      final uri = Uri.tryParse(m.group(0)!);
      if (uri == null) return '<url>';
      // Scheme + host + path only: no query, no fragment, no userinfo.
      return '${uri.scheme}://${uri.host}${uri.path}';
    });
    out = out.replaceAll(_labelledCoordinate, '<coords>');
    out = out.replaceAll(_coordinatePair, '<coords>');
    out = out.replaceAll(_preciseDecimal, '<coords>');
    out = out.replaceAll(_labelledZoneOrCountry, '<location>');
    out = out.replaceAll(_ianaZone, '<zone>');
    out = out.replaceAll(_longToken, '<redacted>');
    const maxLength = 300;
    if (out.length > maxLength) out = '${out.substring(0, maxLength)}…';
    return out;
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
