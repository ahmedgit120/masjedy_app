import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

/// Optional photo enrichment from Wikimedia Commons (free, no key).
///
/// Images are freely licensed; attribution + licence travel with the
/// image. Any failure simply leaves the mosque without a photo —
/// the Overpass list is never blocked.
///
/// Hardening: only https `upload.wikimedia.org` image URLs are ever
/// accepted (API parse and cache read alike), response/page counts
/// and image size/dimensions are capped, lookups run with bounded
/// concurrency, and the image cache is pruned by age, entry count,
/// and encoded size.
typedef JsonFetcher =
    Future<Map<String, dynamic>> Function(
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

  /// Maximum simultaneous Commons lookups.
  final int maxConcurrency;

  static const _cacheKey = 'wikimedia_image_cache_v1';
  static const _userAgent =
      'Masjedy/1.0 (Flutter prayer app; mosque photo enrichment)';

  static const int maxEnrichedMosques = 25;
  static const int maxCandidates = 20;
  static const int maxResponseBytes = 1024 * 1024;
  static const int maxCacheEntries = 100;
  static const int maxCacheBytes = 256 * 1024;

  /// Originals are only used when no thumbnail exists, and then
  /// only within these bounds; thumbnails are requested at 800 px.
  static const int maxOriginalBytes = 5 * 1024 * 1024;
  static const int maxImageDimension = 4000;
  static const int maxThumbDimension = 1600;

  static const _positiveMaxAge = Duration(days: 30);
  static const _negativeMaxAge = Duration(days: 7);

  WikimediaImageService({
    JsonFetcher? fetcher,
    bool useCache = true,
    this.maxConcurrency = 3,
  }) : _fetch = fetcher ?? _dioFetch,
       _useCache = useCache;

  static Future<Map<String, dynamic>> _dioFetch(
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
        headers: headers,
        responseType: ResponseType.plain,
      ),
    );
    final response = body == null
        ? await dio.getUri<String>(uri)
        : await dio.postUri<String>(uri, data: body);
    final text = response.data ?? '';
    if (text.length > maxResponseBytes) {
      throw const FormatException('Wikimedia response too large');
    }
    if (text.isEmpty) return const {};
    final decoded = jsonDecode(text);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  }

  Uri geosearchUri(double lat, double lng) =>
      Uri.https('commons.wikimedia.org', '/w/api.php', {
        'action': 'query',
        'format': 'json',
        'generator': 'geosearch',
        'ggscoord': '$lat|$lng',
        'ggsradius': '500',
        'ggsnamespace': '6',
        'ggslimit': '$maxCandidates',
        'prop': 'imageinfo|coordinates',
        'iiprop': 'url|size|extmetadata',
        'iiurlwidth': '800',
      });

  /// Exact-file lookup for an OSM `wikimedia_commons` tag: the
  /// mapper linked this very photo to this very mosque.
  Uri exactFileUri(String fileName) =>
      Uri.https('commons.wikimedia.org', '/w/api.php', {
        'action': 'query',
        'format': 'json',
        'titles': 'File:$fileName',
        'prop': 'imageinfo',
        'iiprop': 'url|size|extmetadata',
        'iiurlwidth': '800',
      });

  /// Returns [mosques] with images attached where a cautious match
  /// was found. Never throws. Lookups run [maxConcurrency] at a time.
  /// Identity of a photo for de-duplication: the same Commons file
  /// at different thumbnail widths is the same photo, so the
  /// `/thumb/.../<width>px-<file>` tail is normalised away.
  static String photoKey(String url) {
    var u = url.trim().toLowerCase();
    final q = u.indexOf('?');
    if (q >= 0) u = u.substring(0, q);
    final thumb = u.indexOf('/thumb/');
    if (thumb >= 0) {
      final rest = u.substring(thumb + '/thumb/'.length);
      final slash = rest.lastIndexOf('/');
      if (slash > 0) {
        u = '${u.substring(0, thumb)}/$rest'.substring(0, thumb + 1 + slash);
      }
    }
    return u;
  }

  Future<List<MosqueModel>> enrich(List<MosqueModel> mosques) async {
    final result = List<MosqueModel>.of(mosques);
    final cache = _useCache ? await _readCache() : <String, dynamic>{};
    var cacheDirty = false;

    // One photo, one mosque: nearby mosques geosearch the same
    // Commons files, so without a seen set the same photo was
    // attached to several mosques in the list. Seed with photos
    // already present (OSM `image` tag / earlier enrichment),
    // clearing later duplicates; every new assignment claims its
    // photo synchronously before any await, so concurrent
    // workers cannot both take it.
    final seen = <String>{};
    for (var i = 0; i < result.length; i++) {
      final url = result[i].imageUrl;
      if (url == null) continue;
      if (!seen.add(photoKey(url))) {
        result[i] = result[i].copyWith(clearImage: true);
      }
    }
    bool claim(MosqueImage? image) =>
        image != null && seen.add(photoKey(image.url));

    // Enrich the closest mosques only; the rest keep the placeholder.
    final limit = result.length < maxEnrichedMosques
        ? result.length
        : maxEnrichedMosques;
    final pending = <int>[
      for (var i = 0; i < limit; i++)
        if (result[i].image == null) i,
    ];

    Future<void> process(int i) async {
      final mosque = result[i];
      try {
        final cached = cache[mosque.id];
        if (cached is Map && _cacheEntryFresh(cached)) {
          final img = cached['image'];
          if (img is Map) {
            // Whitelist is re-checked on cache read: a poisoned or
            // legacy entry yields no image, never a foreign host.
            final image = MosqueImage.tryFromJson(
              Map<String, dynamic>.from(img),
            );
            if (image != null && claim(image)) {
              result[i] = mosque.copyWith(image: image);
            } else if (image != null) {
              // Cached photo already claimed by another mosque in
              // this list: show none here, and drop the cache entry
              // so a later list (without the other mosque) retries
              // instead of re-showing the duplicate.
              cache.remove(mosque.id);
              cacheDirty = true;
            } else {
              cache.remove(mosque.id);
              cacheDirty = true;
            }
          }
          return;
        }
        MosqueImage? image;
        List<WikimediaCandidate>? candidates;
        if (mosque.commonsFile != null) {
          final exact = await _fetch(
            exactFileUri(mosque.commonsFile!),
            headers: const {'User-Agent': _userAgent},
          );
          image = parseExactFile(exact);
          // Exact file already shown for another mosque: fall
          // through to geosearch for a different photo.
          if (image != null && seen.contains(photoKey(image.url))) {
            image = null;
          }
        }
        if (image == null) {
          final json = await _fetch(
            geosearchUri(mosque.lat, mosque.lng),
            headers: const {'User-Agent': _userAgent},
          );
          try {
            if (jsonEncode(json).length > maxResponseBytes) return;
          } catch (_) {
            return;
          }
          candidates = parseCandidates(json);
          image = matchImage(mosque, candidates, excludedPhotoKeys: seen);
        }
        // Claim synchronously; losing a race to a concurrent
        // worker means re-matching the same candidates without
        // the taken photo (next-best), not showing a duplicate.
        while (image != null && !claim(image)) {
          if (candidates == null) {
            image = null;
            break;
          }
          image = matchImage(mosque, candidates, excludedPhotoKeys: seen);
        }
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

    // Bounded-concurrency worker pool, preserving result order.
    var next = 0;
    Future<void> worker() async {
      while (next < pending.length) {
        final i = pending[next++];
        await process(i);
      }
    }

    final workers = maxConcurrency.clamp(1, 8);
    await Future.wait([
      for (var w = 0; w < workers && w < pending.length; w++) worker(),
    ]);

    if (_useCache && cacheDirty) {
      try {
        await AppPreferences.saveString(
          _cacheKey,
          jsonEncode(pruneCache(cache)),
        );
      } catch (_) {}
    }
    return result;
  }

  bool _cacheEntryFresh(Map cached) {
    final savedAt = (cached['savedAt'] as num?)?.toInt();
    if (savedAt == null) return false;
    final age = DateTime.now().millisecondsSinceEpoch - savedAt;
    final maxAge = cached['image'] == null ? _negativeMaxAge : _positiveMaxAge;
    return age >= 0 && age < maxAge.inMilliseconds;
  }

  Future<Map<String, dynamic>> _readCache() async {
    try {
      final raw = await AppPreferences.getString(_cacheKey);
      if (raw == null) return {};
      if (raw.length > maxCacheBytes * 2) {
        await AppPreferences.remove(_cacheKey);
        return {};
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return pruneCache(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return {};
    }
  }

  /// Cache policy: drop expired entries, entries whose image URL is
  /// not whitelisted, and the oldest entries beyond
  /// [maxCacheEntries] / [maxCacheBytes].
  static Map<String, dynamic> pruneCache(
    Map<String, dynamic> cache, {
    DateTime? now,
  }) {
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final kept = <String, dynamic>{};
    for (final entry in cache.entries) {
      final value = entry.value;
      if (value is! Map) continue;
      final savedAt = (value['savedAt'] as num?)?.toInt();
      if (savedAt == null) continue;
      final image = value['image'];
      final maxAge = image == null ? _negativeMaxAge : _positiveMaxAge;
      final age = nowMs - savedAt;
      if (age < 0 || age >= maxAge.inMilliseconds) continue;
      if (image != null) {
        if (image is! Map) continue;
        if (MosqueImage.tryFromJson(Map<String, dynamic>.from(image)) == null) {
          continue;
        }
      }
      kept[entry.key] = value;
    }
    // Evict oldest first until count and size budgets hold.
    final byAge = kept.entries.toList()
      ..sort(
        (a, b) => ((a.value as Map)['savedAt'] as num).compareTo(
          (b.value as Map)['savedAt'] as num,
        ),
      );
    while (byAge.length > maxCacheEntries) {
      kept.remove(byAge.removeAt(0).key);
    }
    while (byAge.isNotEmpty && jsonEncode(kept).length > maxCacheBytes) {
      kept.remove(byAge.removeAt(0).key);
    }
    return kept;
  }

  /// Parses an exact-file response (no coordinates needed: the
  /// OSM tag already asserts this photo belongs to the mosque).
  static MosqueImage? parseExactFile(Map<String, dynamic> json) {
    final pages = (json['query'] as Map?)?['pages'];
    if (pages is! Map) return null;
    for (final page in pages.values) {
      if (page is! Map) continue;
      final info = (page['imageinfo'] as List?)?.firstOrNull;
      if (info is! Map) continue;
      final thumbUrl = info['thumburl']?.toString();
      final url = thumbUrl ?? info['url']?.toString();
      if (!MosqueImage.isAllowedImageUrl(url)) continue;
      if (!_withinSizeLimits(info, usingThumb: thumbUrl != null)) continue;
      final meta = (info['extmetadata'] as Map?) ?? const {};
      String? metaValue(String key, int max) {
        final v = (meta[key] as Map?)?['value']?.toString();
        if (v == null) return null;
        final clean = stripHtml(v).trim();
        if (clean.isEmpty) return null;
        return clean.length <= max ? clean : clean.substring(0, max);
      }

      return MosqueImage.tryCreate(
        url: url,
        attribution: metaValue('Artist', MosqueImage.maxAttributionLength),
        license: metaValue('LicenseShortName', MosqueImage.maxLicenseLength),
        sourcePageUrl: MosqueImage.sanitizeSourcePageUrl(
          info['descriptionurl']?.toString(),
        ),
      );
    }
    return null;
  }

  static List<WikimediaCandidate> parseCandidates(Map<String, dynamic> json) {
    final pages = (json['query'] as Map?)?['pages'];
    if (pages is! Map) return const [];
    final result = <WikimediaCandidate>[];
    for (final page in pages.values.take(maxCandidates)) {
      if (page is! Map) continue;
      final info = (page['imageinfo'] as List?)?.firstOrNull;
      final coords = (page['coordinates'] as List?)?.firstOrNull;
      if (info is! Map || coords is! Map) continue;
      final thumbUrl = info['thumburl']?.toString();
      final originalUrl = info['url']?.toString();
      final url = thumbUrl ?? originalUrl;
      // Whitelist: https on upload.wikimedia.org, nothing else.
      if (!MosqueImage.isAllowedImageUrl(url)) continue;
      if (!_withinSizeLimits(info, usingThumb: thumbUrl != null)) continue;
      final lat = (coords['lat'] as num?)?.toDouble();
      final lng = (coords['lon'] as num?)?.toDouble();
      if (!MosqueModel.isValidCoordinates(lat, lng)) continue;
      final meta = (info['extmetadata'] as Map?) ?? const {};
      String? metaValue(String key, int max) {
        final v = (meta[key] as Map?)?['value']?.toString();
        if (v == null) return null;
        final clean = stripHtml(v).trim();
        if (clean.isEmpty) return null;
        return clean.length <= max ? clean : clean.substring(0, max);
      }

      final title = page['title']?.toString() ?? '';
      result.add(
        WikimediaCandidate(
          title: title.length <= 200 ? title : title.substring(0, 200),
          imageUrl: url!,
          lat: lat!,
          lng: lng!,
          attribution: metaValue('Artist', MosqueImage.maxAttributionLength),
          license: metaValue('LicenseShortName', MosqueImage.maxLicenseLength),
          sourcePageUrl: MosqueImage.sanitizeSourcePageUrl(
            info['descriptionurl']?.toString(),
          ),
        ),
      );
    }
    return result;
  }

  static bool _withinSizeLimits(Map info, {required bool usingThumb}) {
    int? asInt(Object? v) => v is num ? v.toInt() : null;
    if (usingThumb) {
      final w = asInt(info['thumbwidth']);
      final h = asInt(info['thumbheight']);
      if (w != null && (w <= 0 || w > maxThumbDimension)) return false;
      if (h != null && (h <= 0 || h > maxThumbDimension)) return false;
      return true;
    }
    // No thumbnail: the original itself would be downloaded.
    final size = asInt(info['size']);
    if (size != null && (size <= 0 || size > maxOriginalBytes)) return false;
    final w = asInt(info['width']);
    final h = asInt(info['height']);
    if (w != null && (w <= 0 || w > maxImageDimension)) return false;
    if (h != null && (h <= 0 || h > maxImageDimension)) return false;
    return true;
  }

  /// Cautious match: essentially on top of the mosque (≤40 m), or
  /// nearby (≤300 m) with a shared distinctive name token — photo
  /// coordinates on Commons are often the photographer's spot or
  /// the street in front, not the mosque centroid. A wrong photo
  /// is still worse than no photo, so a token is required beyond
  /// 40 m.
  static MosqueImage? matchImage(
    MosqueModel mosque,
    List<WikimediaCandidate> candidates, {
    Set<String> excludedPhotoKeys = const {},
  }) {
    WikimediaCandidate? best;
    var bestScore = double.negativeInfinity;
    for (final c in candidates) {
      if (!MosqueImage.isAllowedImageUrl(c.imageUrl)) continue;
      if (excludedPhotoKeys.contains(photoKey(c.imageUrl))) continue;
      final distance = MosqueModel.haversineMeters(
        mosque.lat,
        mosque.lng,
        c.lat,
        c.lng,
      );
      if (distance > 300) continue;
      final shared =
          sharedNameTokens(mosque.name, c.title) +
          (mosque.arabicName == null
              ? 0
              : sharedNameTokens(mosque.arabicName!, c.title));
      final acceptable = distance <= 40 || (distance <= 300 && shared >= 1);
      if (!acceptable) continue;
      final score = shared * 1000.0 - distance;
      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
    if (best == null) return null;
    return MosqueImage.tryCreate(
      url: best.imageUrl,
      attribution: best.attribution,
      license: best.license,
      sourcePageUrl: best.sourcePageUrl,
    );
  }

  static bool nameOverlap(String mosqueName, String fileTitle) =>
      sharedNameTokens(mosqueName, fileTitle) > 0;

  static int sharedNameTokens(String mosqueName, String fileTitle) {
    final a = _tokens(mosqueName);
    final b = _tokens(fileTitle);
    if (a.isEmpty || b.isEmpty) return 0;
    return a.intersection(b).length;
  }

  static Set<String> _tokens(String text) {
    const generic = {
      'mosque',
      'masjid',
      'jami',
      'jamia',
      'the',
      'al',
      'file',
      'jpg',
      'jpeg',
      'png',
      'مسجد',
      'جامع',
      'ال',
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
