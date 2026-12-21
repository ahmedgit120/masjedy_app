import 'dart:math' as math;

import 'mosque_image.dart';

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
  });

  String? get imageUrl => image?.url;

  String get distanceLabel {
    if (distanceMeters < 1000) return '${distanceMeters.round()} m';
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  /// Compass point key (translation key) for [bearingDegrees].
  String get bearingLabelKey {
    const keys = [
      'direction_north', 'direction_northeast', 'direction_east',
      'direction_southeast', 'direction_south', 'direction_southwest',
      'direction_west', 'direction_northwest',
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
      };

  /// Reads both the current cache format and legacy Google Places-era
  /// cache entries (photo references are dropped, never reused).
  factory MosqueModel.fromCache(Map<String, dynamic> json) {
    final lat = (json['lat'] as num).toDouble();
    final lng = (json['lng'] as num).toDouble();
    final name = json['name'] as String? ?? 'Mosque';
    final rawId = json['id'] as String? ?? '';
    final imageJson = json['image'];
    return MosqueModel(
      id: rawId.startsWith('osm:') || rawId.startsWith('legacy:')
          ? rawId
          : legacyId(name: name, lat: lat, lng: lng),
      name: name,
      arabicName: json['arabicName'] as String?,
      address: json['address'] as String? ?? '',
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble() ?? 0,
      bearingDegrees: (json['bearingDegrees'] as num?)?.toDouble() ?? 0,
      amenities: List<String>.from(json['amenities'] as List? ?? const []),
      lat: lat,
      lng: lng,
      osmType: json['osmType'] as String?,
      osmId: (json['osmId'] as num?)?.toInt(),
      openingHours: json['openingHours'] as String?,
      phoneNumber: json['phoneNumber'] as String?,
      website: json['website'] as String?,
      image: imageJson is Map
          ? MosqueImage.fromJson(Map<String, dynamic>.from(imageJson))
          : null,
    );
  }

  /// Parses one Overpass element (node with lat/lon, or way/relation
  /// with a `center`). Returns null for elements without coordinates.
  static MosqueModel? fromOverpassElement(
    Map<String, dynamic> element, {
    required double userLat,
    required double userLng,
  }) {
    final center = element['center'] as Map<String, dynamic>?;
    final lat = (element['lat'] as num?)?.toDouble() ??
        (center?['lat'] as num?)?.toDouble();
    final lng = (element['lon'] as num?)?.toDouble() ??
        (center?['lon'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;

    final tags = Map<String, dynamic>.from(
      (element['tags'] as Map?) ?? const {},
    );
    String? tag(String key) {
      final v = tags[key]?.toString().trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    final arabicName = tag('name:ar');
    final name = arabicName ?? tag('name') ?? tag('name:en') ?? 'Mosque';
    final type = element['type'] as String? ?? 'node';
    final osmId = (element['id'] as num?)?.toInt();

    return MosqueModel(
      id: osmId != null
          ? 'osm:$type/$osmId'
          : legacyId(name: name, lat: lat, lng: lng),
      name: name,
      arabicName: arabicName,
      address: _addressFromTags(tag),
      distanceMeters: haversineMeters(userLat, userLng, lat, lng),
      bearingDegrees: initialBearingDegrees(userLat, userLng, lat, lng),
      amenities: _amenitiesFromTags(tag),
      lat: lat,
      lng: lng,
      osmType: type,
      osmId: osmId,
      openingHours: tag('opening_hours'),
      phoneNumber: tag('phone') ?? tag('contact:phone'),
      website: tag('website') ?? tag('contact:website'),
    );
  }

  static String _addressFromTags(String? Function(String) tag) {
    final full = tag('addr:full');
    if (full != null) return full;
    final parts = <String>[
      if (tag('addr:street') != null)
        [tag('addr:street'), tag('addr:housenumber')]
            .whereType<String>()
            .join(' '),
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
    final normalized = name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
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
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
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
    final x = math.cos(_rad(lat1)) * math.sin(_rad(lat2)) -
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
