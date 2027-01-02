import 'dart:math' as math;

import 'mosque_image.dart';
import 'osm_links.dart';

/// Provider-neutral mosque model. Data comes from OpenStreetMap via
/// Overpass; photos (when present) are freely licensed Wikimedia
/// Commons images matched cautiously by distance/name.
class MosqueModel {
  /// Stable id: `osm:node/123`, `osm:way/456`, `osm:relation/789`,
  /// or a legacy id derived from name+coordinates for migrated data.
  final String id;
  final String name;
  final String? arabicName;
  final String address;
  final double distanceMeters;

  /// Initial bearing from the user to the mosque, degrees 0..360.
  final double bearingDegrees;
  final List<String> amenities;
  final double lat;
  final double lng;
  final String? osmType;
  final int? osmId;
  final String? openingHours;
  final String? phoneNumber;
  final String? website;
  final MosqueImage? image;

  /// Exact Wikimedia Commons file from the OSM `wikimedia_commons`
  /// tag (e.g. `Al-Azhar Mosque.jpg`), when the mapper linked one.
  /// This is the most reliable photo source: no distance/name
  /// guessing. Resolved to a URL by the enrichment service.
  final String? commonsFile;

  const MosqueModel({
    required this.id,
    required this.name,
    this.arabicName,
    required this.address,
    required this.distanceMeters,
    this.bearingDegrees = 0,
    this.amenities = const [],
    required this.lat,
    required this.lng,
    this.osmType,
    this.osmId,
    this.openingHours,
    this.phoneNumber,
    this.website,
    this.image,
    this.commonsFile,
  });

  static const int maxNameLength = 120;
  static const int maxAddressLength = 240;
  static const int maxTagLength = 200;
  static const int maxAmenities = 10;

  /// Coordinates must be finite and inside the valid WGS84 range;
  /// anything else from Overpass/cache is corrupt or hostile.
  static bool isValidCoordinates(double? lat, double? lng) =>
      lat != null &&
      lng != null &&
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180;

  static String truncateText(String value, int max) {
    final trimmed = value.trim();
    return trimmed.length <= max ? trimmed : trimmed.substring(0, max);
  }

  static String? truncateNullable(Object? value, int max) {
    if (value is! String) return null;
    final trimmed = truncateText(value, max);
    return trimmed.isEmpty ? null : trimmed;
  }

  static List<String> sanitizeAmenities(Object? value) {
    if (value is! List) return const [];
    return value
        .whereType<String>()
        .map((e) => truncateText(e, 60))
        .where((e) => e.isNotEmpty)
        .take(maxAmenities)
        .toList();
  }

  static double sanitizeDistance(Object? value) {
    final d = value is num ? value.toDouble() : 0.0;
    return (d.isFinite && d >= 0) ? d : 0;
  }

  static double sanitizeBearing(Object? value) {
    final b = value is num ? value.toDouble() : 0.0;
    return b.isFinite ? b % 360 : 0;
  }

  String? get imageUrl => image?.url;

  String get distanceLabel => distanceLabelFor(arabic: false);

  /// Distance with a localized unit. Arabic uses م/كم and the
  /// whole fragment is bidi-isolated (U+2066..U+2069) so in an
  /// RTL line the number and unit never reorder ("كم 1.5") or
  /// detach from a following direction label.
  String distanceLabelFor({required bool arabic}) {
    if (!arabic) {
      if (distanceMeters < 1000) return '${distanceMeters.round()} m';
      return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
    }
    if (distanceMeters < 1000) {
      return '\u2066${distanceMeters.round()} م\u2069';
    }
    return '\u2066${(distanceMeters / 1000).toStringAsFixed(1)} كم\u2069';
  }

  /// Compass point key (translation key) for [bearingDegrees].
  String get bearingLabelKey {
    const keys = [
      'direction_north',
      'direction_northeast',
      'direction_east',
      'direction_southeast',
      'direction_south',
      'direction_southwest',
      'direction_west',
      'direction_northwest',
    ];
    final index = ((bearingDegrees % 360) / 45).round() % 8;
    return keys[index];
  }

  MosqueModel copyWith({
    double? distanceMeters,
    double? bearingDegrees,
    MosqueImage? image,
    bool clearImage = false,
  }) {
    return MosqueModel(
      id: id,
      name: name,
      arabicName: arabicName,
      address: address,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      bearingDegrees: bearingDegrees ?? this.bearingDegrees,
      amenities: amenities,
      lat: lat,
      lng: lng,
      osmType: osmType,
      osmId: osmId,
      openingHours: openingHours,
      phoneNumber: phoneNumber,
      website: website,
      image: clearImage ? null : (image ?? this.image),
      commonsFile: commonsFile,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'arabicName': arabicName,
    'address': address,
    'distanceMeters': distanceMeters,
    'bearingDegrees': bearingDegrees,
    'amenities': amenities,
    'lat': lat,
    'lng': lng,
    'osmType': osmType,
    'osmId': osmId,
    'openingHours': openingHours,
    'phoneNumber': phoneNumber,
    'website': website,
    'image': image?.toJson(),
    'commonsFile': commonsFile,
  };

  /// Reads both the current cache format and legacy Google Places-era
  /// cache entries (photo references are dropped, never reused).
  factory MosqueModel.fromCache(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lng = (json['lng'] as num?)?.toDouble();
    if (!isValidCoordinates(lat, lng)) {
      throw const FormatException('Cached mosque has invalid coordinates');
    }
    final name = truncateNullable(json['name'], maxNameLength) ?? 'Mosque';
    final rawId = json['id'] is String ? json['id'] as String : '';
    final imageJson = json['image'];
    return MosqueModel(
      id:
          (rawId.startsWith('osm:') || rawId.startsWith('legacy:')) &&
              rawId.length <= 200
          ? rawId
          : legacyId(name: name, lat: lat!, lng: lng!),
      name: name,
      arabicName: truncateNullable(json['arabicName'], maxNameLength),
      address: truncateNullable(json['address'], maxAddressLength) ?? '',
      distanceMeters: sanitizeDistance(json['distanceMeters']),
      bearingDegrees: sanitizeBearing(json['bearingDegrees']),
      amenities: sanitizeAmenities(json['amenities']),
      lat: lat!,
      lng: lng!,
      osmType: truncateNullable(json['osmType'], 20),
      osmId: (json['osmId'] as num?)?.toInt(),
      openingHours: truncateNullable(json['openingHours'], 120),
      phoneNumber: OsmLinks.sanitizePhone(
        json['phoneNumber'] is String ? json['phoneNumber'] as String : null,
      ),
      website: OsmLinks.sanitizeWebsite(
        json['website'] is String ? json['website'] as String : null,
      )?.toString(),
      image: imageJson is Map
          ? MosqueImage.tryFromJson(Map<String, dynamic>.from(imageJson))
          : null,
      commonsFile: sanitizeCommonsFile(json['commonsFile']),
    );
  }

  /// Validates an OSM `wikimedia_commons` value: only a plain
  /// `File:<name>.<ext>` reference is kept (categories and paths
  /// are dropped), so enrichment can fetch that exact file.
  static String? sanitizeCommonsFile(Object? value) {
    if (value is! String) return null;
    var v = value.trim();
    if (v.length > 255) return null;
    final lower = v.toLowerCase();
    if (lower.startsWith('file:')) {
      v = v.substring(5).trim();
    } else if (lower.startsWith('category:') || v.contains(':')) {
      return null;
    }
    if (v.isEmpty ||
        v.contains('/') ||
        v.contains('\\') ||
        v.contains('[') ||
        v.contains(']') ||
        v.contains('|')) {
      return null;
    }
    final ext = v.toLowerCase();
    if (!ext.endsWith('.jpg') &&
        !ext.endsWith('.jpeg') &&
        !ext.endsWith('.png') &&
        !ext.endsWith('.webp')) {
      return null;
    }
    return v;
  }

  /// Parses one Overpass element (node with lat/lon, or way/relation
  /// with a `center`). Returns null for elements without coordinates.
  static MosqueModel? fromOverpassElement(
    Map<String, dynamic> element, {
    required double userLat,
    required double userLng,
  }) {
    final center = element['center'] as Map<String, dynamic>?;
    final lat =
        (element['lat'] as num?)?.toDouble() ??
        (center?['lat'] as num?)?.toDouble();
    final lng =
        (element['lon'] as num?)?.toDouble() ??
        (center?['lon'] as num?)?.toDouble();
    if (!isValidCoordinates(lat, lng)) return null;
    final mLat = lat!;
    final mLng = lng!;

    final tags = Map<String, dynamic>.from(
      (element['tags'] as Map?) ?? const {},
    );
    String? tag(String key, [int max = maxTagLength]) {
      final raw = tags[key];
      if (raw is! String && raw is! num) return null;
      final v = truncateText(raw.toString(), max);
      return v.isEmpty ? null : v;
    }

    final arabicName = tag('name:ar', maxNameLength);
    final name =
        arabicName ??
        tag('name', maxNameLength) ??
        tag('name:en', maxNameLength) ??
        'Mosque';
    final rawType = element['type'] as String? ?? 'node';
    final type = const {'node', 'way', 'relation'}.contains(rawType)
        ? rawType
        : 'node';
    final osmId = (element['id'] as num?)?.toInt();

    return MosqueModel(
      id: osmId != null
          ? 'osm:$type/$osmId'
          : legacyId(name: name, lat: mLat, lng: mLng),
      name: name,
      arabicName: arabicName,
      address: truncateText(_addressFromTags(tag), maxAddressLength),
      distanceMeters: haversineMeters(userLat, userLng, mLat, mLng),
      bearingDegrees: initialBearingDegrees(userLat, userLng, mLat, mLng),
      amenities: _amenitiesFromTags(tag),
      lat: mLat,
      lng: mLng,
      osmType: type,
      osmId: osmId,
      openingHours: tag('opening_hours', 120),
      phoneNumber: OsmLinks.sanitizePhone(
        tag('phone', OsmLinks.maxPhoneLength) ??
            tag('contact:phone', OsmLinks.maxPhoneLength),
      ),
      website: OsmLinks.sanitizeWebsite(
        tag('website', OsmLinks.maxWebsiteLength) ??
            tag('contact:website', OsmLinks.maxWebsiteLength),
      )?.toString(),
      // A photo the mapper linked directly in OSM. Only the
      // whitelisted Wikimedia host is ever loaded; anything else
      // in the untrusted `image` tag is dropped.
      image: MosqueImage.tryCreate(url: tag('image', 1024)),
      commonsFile: sanitizeCommonsFile(tag('wikimedia_commons', 255)),
    );
  }

  static String _addressFromTags(String? Function(String) tag) {
    final full = tag('addr:full');
    if (full != null) return full;
    final parts = <String>[
      if (tag('addr:street') != null)
        [
          tag('addr:street'),
          tag('addr:housenumber'),
        ].whereType<String>().join(' '),
      if (tag('addr:neighbourhood') != null) tag('addr:neighbourhood')!,
      if (tag('addr:district') != null) tag('addr:district')!,
      if (tag('addr:suburb') != null) tag('addr:suburb')!,
      if (tag('addr:city') != null) tag('addr:city')!,
      if (tag('addr:state') != null) tag('addr:state')!,
    ];
    // De-duplicate repeated area names some mappers add twice.
    final seen = <String>{};
    return parts.where((e) => seen.add(e.toLowerCase())).join(', ');
  }

  static List<String> _amenitiesFromTags(String? Function(String) tag) {
    final result = <String>[];
    if (tag('wheelchair') == 'yes') result.add('amenity_accessible');
    if (tag('parking') != null) result.add('amenity_parking');
    return result;
  }

  /// Deterministic id for migrated legacy entries: name + coordinates,
  /// so the same mosque keeps the same identity without a provider id.
  static String legacyId({
    required String name,
    required double lat,
    required double lng,
  }) {
    final normalized = name.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    return 'legacy:${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}:$normalized';
  }

  static double haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadius = 6371000.0;
    final dLat = _rad(lat2 - lat1);
    final dLng = _rad(lng2 - lng1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) *
            math.cos(_rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double initialBearingDegrees(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final dLng = _rad(lng2 - lng1);
    final y = math.sin(dLng) * math.cos(_rad(lat2));
    final x =
        math.cos(_rad(lat1)) * math.sin(_rad(lat2)) -
        math.sin(_rad(lat1)) * math.cos(_rad(lat2)) * math.cos(dLng);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }

  static double _rad(double degrees) => degrees * math.pi / 180;

  @override
  bool operator ==(Object other) =>
      other is MosqueModel &&
      other.id == id &&
      other.name == name &&
      other.distanceMeters == distanceMeters &&
      other.image == image;

  @override
  int get hashCode => Object.hash(id, name, distanceMeters, image);
}
