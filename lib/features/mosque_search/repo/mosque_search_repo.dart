import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:mosques_app/core/utils/app_shared_preferences.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/repo/wikimedia_image_service.dart';

/// Nearby mosques from OpenStreetMap via the free Overpass API.
///
/// No key, no billing, no Google Places. Coordinates are rounded
/// before they leave the device, results are cached locally, and
/// photo enrichment (Wikimedia Commons) is optional and silent.
///
/// Hardening: one overall deadline covers every radius/instance
/// attempt, `remark` timeouts are treated as failures (Overpass can
/// return HTTP 200 with a partial/empty result), response size,
/// element count, and result count are all capped, and the local
/// cache is size-bounded and evicted when stale/corrupt.
class MosqueSearchRepo {
  final JsonFetcher _fetch;
  final WikimediaImageService _imageService;

  /// Total budget for a whole fetch (all radii × all instances).
  final Duration overallDeadline;

  static const List<String> overpassEndpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.nchc.org.tw/api/interpreter',
  ];

  /// Progressive search radii (metres) until enough mosques are found.
  static const List<int> searchRadiiMeters = [1000, 3000, 5000, 10000];
  static const int enoughResults = 10;

  /// Caps against hostile/broken responses.
  static const int maxResults = 50;
  static const int maxElements = 500;
  static const int maxResponseBytes = 2 * 1024 * 1024;
  static const int maxCacheBytes = 512 * 1024;

  static const _cacheKey = 'overpass_mosques_cache_v1';
  static const _cacheMaxAge = Duration(hours: 24);
  static const _cacheMaxDistanceMeters = 1000.0;
  static const _userAgent =
      'Masjedy/1.0 (Flutter prayer app; nearby mosques via OpenStreetMap)';

  MosqueSearchRepo({
    JsonFetcher? fetcher,
    WikimediaImageService? imageService,
    this.overallDeadline = const Duration(seconds: 45),
  }) : _fetch = fetcher ?? _dioFetch,
       _imageService = imageService ?? WikimediaImageService(fetcher: fetcher);

  static Future<Map<String, dynamic>> _dioFetch(
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30),
        headers: headers,
        responseType: ResponseType.plain,
      ),
    );
    final response = body == null
        ? await dio.getUri<String>(uri)
        : await dio.postUri<String>(
            uri,
            data: body,
            options: Options(contentType: Headers.formUrlEncodedContentType),
          );
    final text = response.data ?? '';
    if (text.length > maxResponseBytes) {
      throw const FormatException('Overpass response too large');
    }
    if (text.isEmpty) return const {};
    final decoded = jsonDecode(text);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  }

  /// Rounds coordinates to ~110 m so the exact position never leaves
  /// the device; distances are still computed from the real position.
  static double roundCoordinate(double value) => (value * 1000).round() / 1000;

  static String buildQuery({
    required double lat,
    required double lng,
    required int radiusMeters,
  }) {
    final rLat = roundCoordinate(lat);
    final rLng = roundCoordinate(lng);
    return '[out:json][timeout:25];'
        '('
        'nwr["amenity"="place_of_worship"]["religion"="muslim"]'
        '(around:$radiusMeters,$rLat,$rLng);'
        'nwr["building"="mosque"](around:$radiusMeters,$rLat,$rLng);'
        ');'
        'out center tags $maxElements;';
  }

  /// Overpass reports server-side timeouts/partial results in a
  /// top-level `remark` while still answering HTTP 200. Such a
  /// response must not be shown as "no mosques nearby".
  static String? remarkError(Map<String, dynamic> json) {
    final remark = json['remark'];
    if (remark is! String || remark.isEmpty) return null;
    final lower = remark.toLowerCase();
    if (lower.contains('timed out') ||
        lower.contains('timeout') ||
        lower.contains('error') ||
        lower.contains('partial')) {
      return remark.length <= 200 ? remark : remark.substring(0, 200);
    }
    return null;
  }

  Future<List<MosqueModel>> fetchNearbyMosques({
    required double lat,
    required double lng,
  }) async {
    if (!MosqueModel.isValidCoordinates(lat, lng)) {
      throw ArgumentError('Invalid coordinates');
    }
    final stopwatch = Stopwatch()..start();
    Object? lastError;
    for (final radius in searchRadiiMeters) {
      final query = buildQuery(lat: lat, lng: lng, radiusMeters: radius);
      Map<String, dynamic>? json;
      for (final endpoint in overpassEndpoints) {
        final remaining = overallDeadline - stopwatch.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException(
            'Overpass overall deadline exceeded',
            overallDeadline,
          );
        }
        try {
          final candidate = await _fetch(
            Uri.parse(endpoint),
            headers: const {'User-Agent': _userAgent},
            body: 'data=${Uri.encodeQueryComponent(query)}',
          ).timeout(remaining);
          _checkResponseSize(candidate);
          final remark = remarkError(candidate);
          if (remark != null) {
            // Timed-out/partial instance: try the next one.
            lastError = TimeoutException('Overpass remark: $remark');
            continue;
          }
          json = candidate;
          break;
        } on TimeoutException {
          if (stopwatch.elapsed >= overallDeadline) rethrow;
          lastError = TimeoutException('Overpass attempt timed out');
        } catch (e) {
          lastError = e;
        }
      }
      if (json == null) {
        // Every instance failed at this radius; a wider radius will
        // not fix a dead network, so stop instead of multiplying
        // attempts (the deadline also bounds this).
        break;
      }
      final mosques = parseOverpassResponse(json, userLat: lat, userLng: lng);
      if (mosques.length >= enoughResults || radius == searchRadiiMeters.last) {
        return mosques;
      }
      // Too few here: widen the radius and try again. An empty but
      // valid response at the widest radius is a real empty result.
      if (mosques.isNotEmpty && radius >= 5000) return mosques;
    }
    if (lastError != null) throw lastError;
    return const [];
  }

  static void _checkResponseSize(Map<String, dynamic> json) {
    // Injected fetchers return decoded JSON; re-encoding is a cheap
    // upper-bound proxy for the payload size. Non-encodable values
    // (NaN/Infinity) are left to element-level validation.
    try {
      if (jsonEncode(json).length > maxResponseBytes) {
        throw const FormatException('Overpass response too large');
      }
    } on FormatException {
      rethrow;
    } catch (_) {}
  }

  static List<MosqueModel> parseOverpassResponse(
    Map<String, dynamic> json, {
    required double userLat,
    required double userLng,
  }) {
    final remark = remarkError(json);
    if (remark != null) {
      throw TimeoutException('Overpass remark: $remark');
    }
    _checkResponseSize(json);
    final elements = json['elements'];
    if (elements is! List) return const [];
    final byId = <String, MosqueModel>{};
    for (final element in elements.take(maxElements)) {
      if (element is! Map) continue;
      final mosque = MosqueModel.fromOverpassElement(
        Map<String, dynamic>.from(element),
        userLat: userLat,
        userLng: userLng,
      );
      if (mosque == null) continue;
      byId.putIfAbsent(mosque.id, () => mosque);
    }
    // De-duplicate the same mosque mapped as both a node and a way:
    // same normalized name within 60 m counts once (closest wins).
    final sorted = byId.values.toList()
      ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    final result = <MosqueModel>[];
    for (final mosque in sorted) {
      if (result.length >= maxResults) break;
      // Unnamed mosques all share the placeholder name; merging by
      // that name would wrongly collapse distinct nearby mosques.
      const genericNames = {'mosque', 'masjid', 'مسجد', 'جامع'};
      final named = !genericNames.contains(mosque.name.trim().toLowerCase());
      final duplicate =
          named &&
          result.any(
            (kept) =>
                kept.name.trim().toLowerCase() ==
                    mosque.name.trim().toLowerCase() &&
                MosqueModel.haversineMeters(
                      kept.lat,
                      kept.lng,
                      mosque.lat,
                      mosque.lng,
                    ) <
                    60,
          );
      if (!duplicate) result.add(mosque);
    }
    return result;
  }

  /// Optional Wikimedia photo enrichment; never throws, never blocks.
  Future<List<MosqueModel>> enrichImages(List<MosqueModel> mosques) =>
      _imageService.enrich(mosques);

  // ── Local cache ────────────────────────────────────────────────────
  // Policy: at most [maxResults] mosques / [maxCacheBytes] encoded,
  // valid 24 h within 1 km. Stale, far-away, oversized, or corrupt
  // entries are evicted on read instead of lingering forever.

  Future<void> saveCache({
    required double lat,
    required double lng,
    required List<MosqueModel> mosques,
    DateTime? now,
  }) async {
    var kept = mosques.take(maxResults).toList();
    // The cached place is rounded (~110 m) like the query: the
    // exact position is never persisted either.
    String encode(List<MosqueModel> list) => jsonEncode({
      'savedAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
      'lat': roundCoordinate(lat),
      'lng': roundCoordinate(lng),
      'mosques': list.map((m) => m.toJson()).toList(),
    });
    var encoded = encode(kept);
    // Shrink from the far end until the entry fits the byte budget.
    while (encoded.length > maxCacheBytes && kept.isNotEmpty) {
      kept = kept.sublist(0, kept.length ~/ 2);
      encoded = encode(kept);
    }
    if (kept.isEmpty && mosques.isNotEmpty) {
      await AppPreferences.remove(_cacheKey);
      return;
    }
    await AppPreferences.saveString(_cacheKey, encoded);
  }

  /// Last valid result for this place, or null. Valid means saved
  /// within [_cacheMaxAge] and within [_cacheMaxDistanceMeters].
  /// Invalid entries are evicted; individually corrupt mosques are
  /// dropped without losing the rest.
  Future<List<MosqueModel>?> loadCache({
    required double lat,
    required double lng,
    DateTime? now,
  }) async {
    try {
      final raw = await AppPreferences.getString(_cacheKey);
      if (raw == null) return null;
      if (raw.length > maxCacheBytes) {
        await AppPreferences.remove(_cacheKey);
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        await AppPreferences.remove(_cacheKey);
        return null;
      }
      final savedAt = (decoded['savedAt'] as num?)?.toInt();
      final cachedLat = (decoded['lat'] as num?)?.toDouble();
      final cachedLng = (decoded['lng'] as num?)?.toDouble();
      if (savedAt == null ||
          !MosqueModel.isValidCoordinates(cachedLat, cachedLng)) {
        await AppPreferences.remove(_cacheKey);
        return null;
      }
      final age = (now ?? DateTime.now()).millisecondsSinceEpoch - savedAt;
      if (age < 0 || age > _cacheMaxAge.inMilliseconds) {
        await AppPreferences.remove(_cacheKey);
        return null;
      }
      final moved = MosqueModel.haversineMeters(
        lat,
        lng,
        cachedLat!,
        cachedLng!,
      );
      if (moved > _cacheMaxDistanceMeters) {
        // Keep the entry: the user may return to that place within
        // the freshness window; it is not corrupt, just not here.
        return null;
      }
      final list = decoded['mosques'];
      if (list is! List) {
        await AppPreferences.remove(_cacheKey);
        return null;
      }
      final result = <MosqueModel>[];
      for (final entry in list.take(maxResults)) {
        if (entry is! Map) continue;
        try {
          final mosque = MosqueModel.fromCache(
            Map<String, dynamic>.from(entry),
          );
          result.add(
            mosque.copyWith(
              distanceMeters: MosqueModel.haversineMeters(
                lat,
                lng,
                mosque.lat,
                mosque.lng,
              ),
              bearingDegrees: MosqueModel.initialBearingDegrees(
                lat,
                lng,
                mosque.lat,
                mosque.lng,
              ),
            ),
          );
        } catch (_) {
          // Drop the corrupt entry, keep the rest.
        }
      }
      if (result.isEmpty && list.isNotEmpty) {
        await AppPreferences.remove(_cacheKey);
        return null;
      }
      result.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
      return result;
    } catch (_) {
      try {
        await AppPreferences.remove(_cacheKey);
      } catch (_) {}
      return null;
    }
  }
}
