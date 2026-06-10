/// Base exception for the application.
abstract class AppException implements Exception {
  final String message;
  final Object? originalError;
  final StackTrace? stackTrace;

  AppException({required this.message, this.originalError, this.stackTrace});

  @override
  String toString() => message;
}

// ── API Exceptions ────────────────────────────────────────────────────────

/// Thrown when Aladhan API call fails.
class ApiException extends AppException {
  final int statusCode;
  final String endpoint;

  ApiException({
    required this.statusCode,
    required this.endpoint,
    super.originalError,
    super.stackTrace,
    required super.message,
  });

  factory ApiException.fromDio(String endpoint, Object error, StackTrace? st) {
    return ApiException(
      message: 'API call failed: ${error.toString()}',
      statusCode: 500,
      endpoint: endpoint,
      originalError: error,
      stackTrace: st,
    );
  }

  /// Timeout: API took too long to respond.
  factory ApiException.timeout(String endpoint) => ApiException(
    message: 'API request timed out',
    statusCode: 408,
    endpoint: endpoint,
  );

  /// Server error: 5xx status codes.
  factory ApiException.serverError(String endpoint, int statusCode) =>
      ApiException(
        message: 'API server error',
        statusCode: statusCode,
        endpoint: endpoint,
      );

  /// Invalid response: response doesn't match expected format.
  factory ApiException.invalidResponse(String endpoint, String detail) =>
      ApiException(
        message: 'Invalid API response: $detail',
        statusCode: 502,
        endpoint: endpoint,
      );

  /// Rate limit: 429 status code.
  factory ApiException.rateLimited(String endpoint) => ApiException(
    message: 'API rate limit exceeded — please try again later',
    statusCode: 429,
    endpoint: endpoint,
  );

  /// No internet: Network unreachable.
  factory ApiException.noInternet(String endpoint) => ApiException(
    message: 'No internet connection',
    statusCode: 0,
    endpoint: endpoint,
  );
}

// ── Location Exceptions ───────────────────────────────────────────────────

/// Thrown when GPS location fetching fails.
class LocationException extends AppException {
  LocationException({
    super.originalError,
    super.stackTrace,
    required super.message,
  });

  /// Permission not granted.
  factory LocationException.permissionDenied() =>
      LocationException(message: 'Location permission not granted');

  /// GPS service disabled.
  factory LocationException.serviceDisabled() =>
      LocationException(message: 'Location service is disabled');

  /// GPS fetch timeout.
  factory LocationException.timeout() =>
      LocationException(message: 'Location fetch timed out');

  /// No location found.
  factory LocationException.notFound() =>
      LocationException(message: 'Could not determine location');
}

// ── Timezone Exceptions ───────────────────────────────────────────────────

/// Thrown when timezone resolution fails.
class TimezoneException extends AppException {
  TimezoneException({
    super.originalError,
    super.stackTrace,
    required super.message,
  });

  /// Timezone database not initialized.
  factory TimezoneException.notInitialized() =>
      TimezoneException(message: 'Timezone database not initialized');

  /// Invalid IANA timezone.
  factory TimezoneException.invalid(String timezone) =>
      TimezoneException(message: 'Invalid IANA timezone: $timezone');
}

// ── Notification Exceptions ──────────────────────────────────────────────

/// Thrown when notification operations fail.
class NotificationException extends AppException {
  NotificationException({
    super.originalError,
    super.stackTrace,
    required super.message,
  });

  /// Not initialized.
  factory NotificationException.notInitialized() =>
      NotificationException(message: 'Notification service not initialized');

  /// Permission not granted.
  factory NotificationException.permissionDenied() =>
      NotificationException(message: 'Notification permission not granted');

  /// Channel creation failed.
  factory NotificationException.channelError(String channelId, String reason) =>
      NotificationException(
        message: 'Failed to create notification channel $channelId: $reason',
      );

  /// Scheduling failed.
  factory NotificationException.schedulingFailed(String reason) =>
      NotificationException(
        message: 'Failed to schedule notification: $reason',
      );
}

// ── Cache Exceptions ──────────────────────────────────────────────────────

/// Thrown when cache operations fail.
class CacheException extends AppException {
  CacheException({
    super.originalError,
    super.stackTrace,
    required super.message,
  });

  /// Cache miss.
  factory CacheException.miss(String key) =>
      CacheException(message: 'Cache miss for key: $key');

  /// Cache invalid (expired or corrupt).
  factory CacheException.invalid(String key, String reason) =>
      CacheException(message: 'Cache invalid for key $key: $reason');

  /// Cache write failed.
  factory CacheException.writeFailed(String key, String reason) =>
      CacheException(message: 'Failed to write cache for key $key: $reason');
}
