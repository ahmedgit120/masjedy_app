/// Sanitizers for untrusted OpenStreetMap tag values (website / phone).
///
/// OSM tags are community-edited, so anything that ends up in a
/// `launchUrl` call must be validated first: websites are https-only
/// and phone numbers are reduced to an optional leading `+` plus
/// digits before they ever reach a `tel:` URI.
class OsmLinks {
  OsmLinks._();

  static const int maxWebsiteLength = 512;
  static const int maxPhoneLength = 32;

  /// Returns a safe https [Uri] for an OSM `website` tag, or null.
  ///
  /// Bare domains (`www.example.com`) and `http://` are upgraded to
  /// https; every other scheme (`javascript:`, `data:`, `tel:`, ...)
  /// is rejected, as are embedded credentials and host-less values.
  static Uri? sanitizeWebsite(String? raw) {
    if (raw == null) return null;
    var value = raw.trim();
    if (value.isEmpty || value.length > maxWebsiteLength) return null;
    // Whitespace/control characters inside a URL are never legitimate.
    if (value.contains(RegExp(r'[\s\x00-\x1f\x7f]'))) return null;

    final schemeMatch = RegExp(
      r'^([a-zA-Z][a-zA-Z0-9+.-]*):',
    ).firstMatch(value);
    if (schemeMatch == null) {
      value = 'https://$value';
    } else {
      final scheme = schemeMatch.group(1)!.toLowerCase();
      if (scheme == 'http') {
        value =
            'https://${value.substring(schemeMatch.end).replaceFirst(RegExp(r'^//'), '')}';
      } else if (scheme != 'https') {
        return null;
      }
    }

    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https') return null;
    if (uri.userInfo.isNotEmpty) return null;
    final host = uri.host.toLowerCase();
    // Require a plausible public host name.
    if (!host.contains('.') ||
        host.startsWith('.') ||
        host.endsWith('.') ||
        !RegExp(r'^[a-z0-9.-]+$').hasMatch(host)) {
      return null;
    }
    if (uri.hasPort && uri.port != 443) return null;
    return uri;
  }

  /// Returns a dialable phone string (`+`? + 5-15 digits), or null.
  ///
  /// OSM sometimes lists several numbers separated by `;` — only the
  /// first is used. Anything containing letters, `*`, `#`, or URI
  /// metacharacters is rejected so the result is safe inside `tel:`.
  static String? sanitizePhone(String? raw) {
    if (raw == null) return null;
    var value = raw.split(';').first.trim();
    if (value.isEmpty || value.length > maxPhoneLength) return null;
    // Common OSM formatting: spaces, dashes, parentheses, dots, slashes.
    value = value.replaceAll(RegExp(r'[\s\-()./]'), '');
    if (!RegExp(r'^\+?\d{5,15}$').hasMatch(value)) return null;
    return value;
  }

  /// Safe `tel:` URI for an OSM `phone` tag, or null.
  static Uri? telUri(String? raw) {
    final phone = sanitizePhone(raw);
    return phone == null ? null : Uri(scheme: 'tel', path: phone);
  }
}
