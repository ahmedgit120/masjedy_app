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
class MosqueSearchRepo {
  final JsonFetcher _fetch;
  final WikimediaImageService _imageService;

  static const List<String> overpassEndpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.nchc.org.tw/api/interpreter',
  ];

  /// Progressive search radii (metres) until enough mosques are found.
  static const List<int> searchRadiiMeters = [1000, 3000, 5000, 10000];
  static const int enoughResults = 10;
  static const _cacheKey = 'overpass_mosques_cache_v1';
  static const _cacheMaxAge = Duration(hours: 24);
  static const _cacheMaxDistanceMeters = 1000.0;
  static const _userAgent =
      'Masjedy/1.0 (Flutter prayer app; nearby mosques via OpenStreetMap)';

  MosqueSearchRepo({
    JsonFetcher? fetcher,
    WikimediaImageService? imageService,
  })  : _fetch = fetcher ?? _dioFetch,
        _imageService = imageService ??
            WikimediaImageService(fetcher: fetcher);

  static Future<Map<String, dynamic>> _dioFetch(
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
      headers: headers,
    ));
    final response = body == null
        ? await dio.getUri<Map<String, dynamic>>(uri)
        : await dio.postUri<Map<String, dynamic>>(
            uri,
            data: body,
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
            ),
          );
    return response.data ?? const {};
  }

  /// Rounds coordinates to ~110 m so the exact position never leaves
  /// the device; distances are still computed from the real position.
  static double roundCoordinate(double value) =>
      (value * 1000).round() / 1000;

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
        'out center tags;';
  }

  Future<List<MosqueModel>> fetchNearbyMosques({
    required double lat,
    required double lng,
  }) async {
    Object? lastError;
    for (final radius in searchRadiiMeters) {
      final query = buildQuery(lat: lat, lng: lng, radiusMeters: radius);
      Map<String, dynamic>? json;
      for (final endpoint in overpassEndpoints) {
        try {
          json = await _fetch(
            Uri.parse(endpoint),
            headers: const {'User-Agent': _userAgent},
            body: 'data=${Uri.encodeQueryComponent(query)}',
          );
          break;
        } catch (e) {
          lastError = e;
        }
      }
      if (json == null) continue;
      final mosques = parseOverpassResponse(
        json,
        userLat: lat,
        userLng: lng,
      );
      if (mosques.length >= enoughResults ||
          radius == searchRadiiMeters.last) {
        return mosques;
      }
      // Too few here: widen the radius and try again. An empty but
      // valid response at the widest radius is a real empty result.
      if (mosques.isNotEmpty && radius >= 5000) return mosques;
    }
    if (lastError != null) throw lastError;
    return const [];
  }

  static List<MosqueModel> parseOverpassResponse(
    Map<String, dynamic> json, {
    required double userLat,
    required double userLng,
  }) {
    final elements = json['elements'];
    if (elements is! List) return const [];
    final byId = <String, MosqueModel>{};
    for (final element in elements) {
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
      final duplicate = result.any(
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

  Future<void> saveCache({
    required double lat,
    required double lng,
    required List<MosqueModel> mosques,
    DateTime? now,
  }) async {
    await AppPreferences.saveString(
      _cacheKey,
      jsonEncode({
        'savedAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
        'lat': lat,
        'lng': lng,
        'mosques': mosques.map((m) => m.toJson()).toList(),
      }),
    );
  }

  /// Last valid result for this place, or null. Valid means saved
  /// within [_cacheMaxAge] and within [_cacheMaxDistanceMeters].
  Future<List<MosqueModel>?> loadCache({
    required double lat,
    required double lng,
    DateTime? now,
  }) async {
    try {
      final raw = await AppPreferences.getString(_cacheKey);
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final savedAt = (decoded['savedAt'] as num?)?.toInt();
      final cachedLat = (decoded['lat'] as num?)?.toDouble();
      final cachedLng = (decoded['lng'] as num?)?.toDouble();
      if (savedAt == null || cachedLat == null || cachedLng == null) {
        return null;
      }
      final age = (now ?? DateTime.now()).millisecondsSinceEpoch - savedAt;
      if (age < 0 || age > _cacheMaxAge.inMilliseconds) return null;
      final moved = MosqueModel.haversineMeters(
        lat,
        lng,
        cachedLat,
        cachedLng,
      );
      if (moved > _cacheMaxDistanceMeters) return null;
      final list = decoded['mosques'];
      if (list is! List) return null;
      // Recompute distance/bearing from the current position.
      return list
          .whereType<Map>()
          .map(
            (e) => MosqueModel.fromCache(
              Map<String, dynamic>.from(e),
            ),
          )
          .map(
            (m) => m.copyWith(
              distanceMeters:
                  MosqueModel.haversineMeters(lat, lng, m.lat, m.lng),
              bearingDegrees:
                  MosqueModel.initialBearingDegrees(lat, lng, m.lat, m.lng),
            ),
          )
          .toList()
        ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    } catch (_) {
      return null;
    }
  }
}
