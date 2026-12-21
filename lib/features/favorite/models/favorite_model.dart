import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';

/// A saved mosque, identified by its OSM id when available, otherwise
/// by a deterministic legacy id (name + coordinates). Legacy Google
/// Places photo references are dropped on migration, never reused.
class FavoriteModel {
  final String id;
  final String name;
  final String? arabicName;
  final String address;
  final double distanceMeters;
  final double bearingDegrees;
  final List<String> amenities;
  final double lat;
  final double lng;
  final String? osmType;
  final int? osmId;
  final String? openingHours;
  final MosqueImage? image;

  const FavoriteModel({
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
    this.image,
  });

  String? get imageUrl => image?.url;

  bool get isLegacy => id.startsWith('legacy:');

  String get distanceLabel {
    if (distanceMeters < 1000) return '${distanceMeters.round()} m';
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  factory FavoriteModel.fromMosqueDetails(MosqueDetailModel mosque) {
    return FavoriteModel(
      id: mosque.id,
      name: mosque.name,
      arabicName: mosque.arabicName,
      address: mosque.address,
      distanceMeters: mosque.distanceKm * 1000,
      bearingDegrees: mosque.bearingDegrees,
      amenities: mosque.amenities,
      lat: mosque.latitude,
      lng: mosque.longitude,
      osmType: mosque.osmType,
      osmId: mosque.osmId,
      openingHours: mosque.openingHours,
      image: mosque.image,
    );
  }

  factory FavoriteModel.fromMosque(MosqueModel mosque) {
    return FavoriteModel(
      id: mosque.id,
      name: mosque.name,
      arabicName: mosque.arabicName,
      address: mosque.address,
      distanceMeters: mosque.distanceMeters,
      bearingDegrees: mosque.bearingDegrees,
      amenities: mosque.amenities,
      lat: mosque.lat,
      lng: mosque.lng,
      osmType: mosque.osmType,
      osmId: mosque.osmId,
      openingHours: mosque.openingHours,
      image: mosque.image,
    );
  }

  /// Reads current and legacy (Places-era) stored favorites. Legacy
  /// entries keep name/address/coordinates and gain a legacy id, so
  /// no saved mosque is lost in the migration.
  factory FavoriteModel.fromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num).toDouble();
    final lng = (json['lng'] as num).toDouble();
    final name = json['name'] as String? ?? 'Mosque';
    final rawId = json['id'] as String? ?? '';
    final imageJson = json['image'];
    return FavoriteModel(
      id: rawId.startsWith('osm:') || rawId.startsWith('legacy:')
          ? rawId
          : MosqueModel.legacyId(name: name, lat: lat, lng: lng),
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
      image: imageJson is Map
          ? MosqueImage.fromJson(Map<String, dynamic>.from(imageJson))
          : null,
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
        'image': image?.toJson(),
      };

  MosqueModel toMosqueModel() {
    return MosqueModel(
      id: id,
      name: name,
      arabicName: arabicName,
      address: address,
      distanceMeters: distanceMeters,
      bearingDegrees: bearingDegrees,
      amenities: amenities,
      lat: lat,
      lng: lng,
      osmType: osmType,
      osmId: osmId,
      openingHours: openingHours,
      image: image,
    );
  }

  /// Same physical mosque? Matches by id, or by proximity + name so a
  /// legacy Places favorite is recognised as the OSM mosque.
  bool matches({required String otherId, double? otherLat, double? otherLng, String? otherName}) {
    if (id == otherId) return true;
    if (otherLat == null || otherLng == null) return false;
    final distance =
        MosqueModel.haversineMeters(lat, lng, otherLat, otherLng);
    if (distance > 75) return false;
    if (otherName == null) return distance <= 25;
    return name.trim().toLowerCase() == otherName.trim().toLowerCase() ||
        (arabicName != null &&
            arabicName!.trim().toLowerCase() ==
                otherName.trim().toLowerCase());
  }
}
