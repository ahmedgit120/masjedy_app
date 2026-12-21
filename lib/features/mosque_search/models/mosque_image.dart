/// A freely-licensed mosque photo (Wikimedia Commons), with the
/// attribution required by its licence.
///
/// Image URLs are whitelist-validated: https on
/// `upload.wikimedia.org` only. That check runs both when parsing an
/// API response and when reading any local cache, so a tampered or
/// stale cache entry can never make the app load an arbitrary host.
class MosqueImage {
  final String url;
  final String? attribution;
  final String? license;
  final String? sourcePageUrl;

  const MosqueImage({
    required this.url,
    this.attribution,
    this.license,
    this.sourcePageUrl,
  });

  static const String allowedHost = 'upload.wikimedia.org';
  static const int maxUrlLength = 1024;
  static const int maxAttributionLength = 200;
  static const int maxLicenseLength = 60;

  /// True only for https URLs on [allowedHost] with no credentials
  /// and no non-standard port.
  static bool isAllowedImageUrl(String? raw) {
    if (raw == null || raw.isEmpty || raw.length > maxUrlLength) {
      return false;
    }
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return false;
    return uri.scheme == 'https' &&
        uri.host.toLowerCase() == allowedHost &&
        uri.userInfo.isEmpty &&
        (!uri.hasPort || uri.port == 443) &&
        uri.path.isNotEmpty &&
        uri.path != '/';
  }

  /// Source (description) pages live on Commons itself.
  static String? sanitizeSourcePageUrl(String? raw) {
    if (raw == null || raw.length > maxUrlLength) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.toLowerCase() != 'commons.wikimedia.org' ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri.toString();
  }

  static String? _truncate(String? value, int max) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length <= max ? trimmed : trimmed.substring(0, max);
  }

  /// Builds an image only if [url] passes the whitelist; text fields
  /// are truncated. Returns null for anything untrusted.
  static MosqueImage? tryCreate({
    required String? url,
    String? attribution,
    String? license,
    String? sourcePageUrl,
  }) {
    if (!isAllowedImageUrl(url)) return null;
    return MosqueImage(
      url: url!.trim(),
      attribution: _truncate(attribution, maxAttributionLength),
      license: _truncate(license, maxLicenseLength),
      sourcePageUrl: sanitizeSourcePageUrl(sourcePageUrl),
    );
  }

  /// Public-domain / CC0 images need no visible credit; every other
  /// licence (CC BY, CC BY-SA, ...) legally requires attribution.
  bool get requiresAttribution {
    final l = (license ?? '').trim().toLowerCase();
    if (l.isEmpty) return attribution != null && attribution!.trim().isNotEmpty;
    return !(l.contains('public domain') || l == 'pd' || l.contains('cc0'));
  }

  String get creditLabel {
    final parts = <String>[
      if (attribution != null && attribution!.trim().isNotEmpty)
        attribution!.trim(),
      if (license != null && license!.trim().isNotEmpty) license!.trim(),
      'Wikimedia Commons',
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
    'url': url,
    'attribution': attribution,
    'license': license,
    'sourcePageUrl': sourcePageUrl,
  };

  /// Cache/API read path: returns null (image dropped, mosque kept)
  /// when the stored URL is not whitelisted.
  static MosqueImage? tryFromJson(Map<String, dynamic> json) {
    return tryCreate(
      url: json['url'] is String ? json['url'] as String : null,
      attribution: json['attribution'] is String
          ? json['attribution'] as String
          : null,
      license: json['license'] is String ? json['license'] as String : null,
      sourcePageUrl: json['sourcePageUrl'] is String
          ? json['sourcePageUrl'] as String
          : null,
    );
  }

  factory MosqueImage.fromJson(Map<String, dynamic> json) {
    final image = tryFromJson(json);
    if (image == null) {
      throw const FormatException('MosqueImage URL is not whitelisted');
    }
    return image;
  }

  @override
  bool operator ==(Object other) =>
      other is MosqueImage &&
      other.url == url &&
      other.attribution == attribution &&
      other.license == license &&
      other.sourcePageUrl == sourcePageUrl;

  @override
  int get hashCode => Object.hash(url, attribution, license, sourcePageUrl);
}
