import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

/// Optional photo enrichment from Wikimedia Commons (free, no key).
///
/// Images are freely licensed; attribution + licence travel with the
/// image and are shown in the UI. Any failure simply leaves the
/// mosque without a photo — the Overpass list is never blocked.
typedef JsonFetcher = Future<Map<String, dynamic>> Function(
  Uri uri, {
  Map<String, String> headers,
  String? body,
});

class WikimediaCandidate {
  final String title;
  final String imageUrl;
  final double lat;
  final double lng;
  final String? attribution;
  final String? license;
  final String? sourcePageUrl;

  const WikimediaCandidate({
    required this.title,
    required this.imageUrl,
    required this.lat,
    required this.lng,
    this.attribution,
    this.license,
    this.sourcePageUrl,
  });
}

class WikimediaImageService {
  final JsonFetcher _fetch;
  final bool _useCache;

  static const _cacheKey = 'wikimedia_image_cache_v1';
  static const _userAgent =
      'Masjedy/1.0 (Flutter prayer app; mosque photo enrichment)';

  WikimediaImageService({JsonFetcher? fetcher, bool useCache = true})
      : _fetch = fetcher ?? _dioFetch,
        _useCache = useCache;

  static Future<Map<String, dynamic>> _dioFetch(
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      headers: headers,
    ));
    final response = body == null
        ? await dio.getUri<Map<String, dynamic>>(uri)
        : await dio.postUri<Map<String, dynamic>>(uri, data: body);
    return response.data ?? const {};
  }

  Uri geosearchUri(double lat, double lng) => Uri.https(
        'commons.wikimedia.org',
        '/w/api.php',
        {
          'action': 'query',
          'format': 'json',
          'generator': 'geosearch',
          'ggscoord': '$lat|$lng',
          'ggsradius': '300',
          'ggsnamespace': '6',
          'ggslimit': '20',
          'prop': 'imageinfo|coordinates',
          'iiprop': 'url|extmetadata',
          'iiurlwidth': '800',
        },
      );

  /// Returns [mosques] with images attached where a cautious match
  /// was found. Never throws.
  Future<List<MosqueModel>> enrich(List<MosqueModel> mosques) async {
    final result = List<MosqueModel>.of(mosques);
    final cache = _useCache ? await _readCache() : <String, dynamic>{};
    var cacheDirty = false;

    // Enrich the closest mosques only; the rest keep the placeholder.
    final limit = result.length < 12 ? result.length : 12;
    for (var i = 0; i < limit; i++) {
      final mosque = result[i];
      if (mosque.image != null) continue;
      try {
        final cached = cache[mosque.id];
        if (cached is Map && _cacheEntryFresh(cached)) {
          final img = cached['image'];
          if (img is Map) {
            result[i] = mosque.copyWith(
              image: MosqueImage.fromJson(Map<String, dynamic>.from(img)),
            );
          }
          continue;
        }
        final json = await _fetch(
          geosearchUri(mosque.lat, mosque.lng),
          headers: const {'User-Agent': _userAgent},
        );
        final image = matchImage(mosque, parseCandidates(json));
        if (image != null) result[i] = mosque.copyWith(image: image);
        cache[mosque.id] = {
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'image': image?.toJson(),
        };
        cacheDirty = true;
      } catch (_) {
        // Enrichment is optional: keep the mosque as-is.
      }
    }
    if (_useCache && cacheDirty) {
      try {
        await AppPreferences.saveString(_cacheKey, jsonEncode(cache));
      } catch (_) {}
    }
    return result;
  }

  bool _cacheEntryFresh(Map cached) {
    final savedAt = (cached['savedAt'] as num?)?.toInt();
    if (savedAt == null) return false;
    final age = DateTime.now().millisecondsSinceEpoch - savedAt;
    final maxAge = cached['image'] == null
        ? const Duration(days: 7)
        : const Duration(days: 30);
    return age >= 0 && age < maxAge.inMilliseconds;
  }

  Future<Map<String, dynamic>> _readCache() async {
    try {
      final raw = await AppPreferences.getString(_cacheKey);
      if (raw == null) return {};
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }

  static List<WikimediaCandidate> parseCandidates(
    Map<String, dynamic> json,
  ) {
    final pages = (json['query'] as Map?)?['pages'];
    if (pages is! Map) return const [];
    final result = <WikimediaCandidate>[];
    for (final page in pages.values) {
      if (page is! Map) continue;
      final info = (page['imageinfo'] as List?)?.firstOrNull;
      final coords = (page['coordinates'] as List?)?.firstOrNull;
      if (info is! Map || coords is! Map) continue;
      final url = (info['thumburl'] ?? info['url'])?.toString();
      final lat = (coords['lat'] as num?)?.toDouble();
      final lng = (coords['lon'] as num?)?.toDouble();
      if (url == null || lat == null || lng == null) continue;
      final meta = (info['extmetadata'] as Map?) ?? const {};
      String? metaValue(String key) {
        final v = (meta[key] as Map?)?['value']?.toString();
        if (v == null) return null;
        final clean = stripHtml(v).trim();
        return clean.isEmpty ? null : clean;
      }

      result.add(WikimediaCandidate(
        title: page['title']?.toString() ?? '',
        imageUrl: url,
        lat: lat,
        lng: lng,
        attribution: metaValue('Artist'),
        license: metaValue('LicenseShortName'),
        sourcePageUrl: info['descriptionurl']?.toString(),
      ));
    }
    return result;
  }

  /// Cautious match: very close, or close with a shared name token.
  /// A wrong photo is worse than no photo.
  static MosqueImage? matchImage(
    MosqueModel mosque,
    List<WikimediaCandidate> candidates,
  ) {
    WikimediaCandidate? best;
    var bestScore = -1.0;
    for (final c in candidates) {
      final distance =
          MosqueModel.haversineMeters(mosque.lat, mosque.lng, c.lat, c.lng);
      if (distance > 250) continue;
      final overlap = nameOverlap(mosque.name, c.title) ||
          (mosque.arabicName != null &&
              nameOverlap(mosque.arabicName!, c.title));
      final acceptable =
          distance <= 40 || (distance <= 200 && overlap);
      if (!acceptable) continue;
      final score = (overlap ? 1000.0 : 0.0) - distance;
      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
    if (best == null) return null;
    return MosqueImage(
      url: best.imageUrl,
      attribution: best.attribution,
      license: best.license,
      sourcePageUrl: best.sourcePageUrl,
    );
  }

  static bool nameOverlap(String mosqueName, String fileTitle) {
    final a = _tokens(mosqueName);
    final b = _tokens(fileTitle);
    if (a.isEmpty || b.isEmpty) return false;
    return a.intersection(b).isNotEmpty;
  }

  static Set<String> _tokens(String text) {
    const generic = {
      'mosque', 'masjid', 'jami', 'jamia', 'the', 'al', 'file', 'jpg',
      'jpeg', 'png', 'مسجد', 'جامع', 'ال',
    };
    final normalized = text
        .toLowerCase()
        .replaceAll(RegExp(r'^(file|ملف):'), '')
        .replaceAll(RegExp(r'\.(jpg|jpeg|png|webp)$'), '')
        .replaceAll(RegExp(r'[ً-ٰٟ]'), '')
        .replaceAll('إ', 'ا')
        .replaceAll('أ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
    return normalized
        .split(RegExp(r'[^a-z0-9؀-ۿ]+'))
        .where((t) => t.length > 2 && !generic.contains(t))
        .toSet();
  }

  static String stripHtml(String html) => html
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ');
}
