import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Directions via deep links only — no API, no key, no billing.
/// Google Maps app first (as before), then Google Maps web, then a
/// generic geo: link for the system maps app / browser.
class DirectionsLauncher {
  static Uri googleMapsWebUri({
    required double latitude,
    required double longitude,
    String? name,
  }) {
    final destination = name == null || name.trim().isEmpty
        ? '$latitude,$longitude'
        : '${name.trim()} $latitude,$longitude';
    return Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': destination,
    });
  }

  static Uri nativeGoogleMapsUri({
    required double latitude,
    required double longitude,
    required TargetPlatform platform,
  }) {
    if (platform == TargetPlatform.iOS) {
      return Uri.parse(
        'comgooglemaps://?daddr=$latitude,$longitude&directionsmode=driving',
      );
    }
    return Uri.parse('google.navigation:q=$latitude,$longitude');
  }

  static Uri geoUri({
    required double latitude,
    required double longitude,
    String? name,
  }) {
    final label = name == null || name.trim().isEmpty
        ? '$latitude,$longitude'
        : '$latitude,$longitude(${name.trim()})';
    return Uri.parse('geo:$latitude,$longitude?q=${Uri.encodeComponent(label)}');
  }

  static List<Uri> candidateUris({
    required double latitude,
    required double longitude,
    String? name,
    required TargetPlatform platform,
  }) {
    return [
      nativeGoogleMapsUri(
        latitude: latitude,
        longitude: longitude,
        platform: platform,
      ),
      googleMapsWebUri(
        latitude: latitude,
        longitude: longitude,
        name: name,
      ),
      geoUri(latitude: latitude, longitude: longitude, name: name),
    ];
  }

  static Future<bool> open({
    required double latitude,
    required double longitude,
    String? name,
    required TargetPlatform platform,
    Future<bool> Function(Uri uri)? launcher,
  }) async {
    final launch = launcher ??
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    for (final uri in candidateUris(
      latitude: latitude,
      longitude: longitude,
      name: name,
      platform: platform,
    )) {
      try {
        if (await launch(uri)) return true;
      } catch (_) {
        // Try the next candidate.
      }
    }
    return false;
  }
}
