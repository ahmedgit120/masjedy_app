import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/models/osm_links.dart';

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
  final String? phoneNumber;
  final String? website;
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
    this.phoneNumber,
    this.website,
    this.image,
  });

  String? get imageUrl => image?.url;

  bool get isLegacy => id.startsWith('legacy:');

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

  FavoriteModel copyWith({double? distanceMeters, double? bearingDegrees}) {
    return FavoriteModel(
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
      image: image,
    );
  }

  /// Distance/bearing recomputed from the current position, so a
  /// favorite saved in another city never shows a stale distance.
  FavoriteModel withDistanceFrom(double currentLat, double currentLng) {
    if (!MosqueModel.isValidCoordinates(currentLat, currentLng)) return this;
    return copyWith(
      distanceMeters: MosqueModel.haversineMeters(
        currentLat,
        currentLng,
        lat,
        lng,
      ),
      bearingDegrees: MosqueModel.initialBearingDegrees(
        currentLat,
        currentLng,
        lat,
        lng,
      ),
    );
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
      phoneNumber: mosque.phoneNumber,
      website: mosque.website,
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
      phoneNumber: mosque.phoneNumber,
      website: mosque.website,
      image: mosque.image,
    );
  }

  /// Reads current and legacy (Places-era) stored favorites. Legacy
  /// entries keep name/address/coordinates and gain a legacy id, so
  /// no saved mosque is lost in the migration.
  factory FavoriteModel.fromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lng = (json['lng'] as num?)?.toDouble();
    if (!MosqueModel.isValidCoordinates(lat, lng)) {
      throw const FormatException('Favorite has invalid coordinates');
    }
    final name =
        MosqueModel.truncateNullable(json['name'], MosqueModel.maxNameLength) ??
        'Mosque';
    final rawId = json['id'] is String ? json['id'] as String : '';
    final imageJson = json['image'];
    return FavoriteModel(
      id:
          (rawId.startsWith('osm:') || rawId.startsWith('legacy:')) &&
              rawId.length <= 200
          ? rawId
          : MosqueModel.legacyId(name: name, lat: lat!, lng: lng!),
      name: name,
      arabicName: MosqueModel.truncateNullable(
        json['arabicName'],
        MosqueModel.maxNameLength,
      ),
      address:
          MosqueModel.truncateNullable(
            json['address'],
            MosqueModel.maxAddressLength,
          ) ??
          '',
      distanceMeters: MosqueModel.sanitizeDistance(json['distanceMeters']),
      bearingDegrees: MosqueModel.sanitizeBearing(json['bearingDegrees']),
      amenities: MosqueModel.sanitizeAmenities(json['amenities']),
      lat: lat!,
      lng: lng!,
      osmType: MosqueModel.truncateNullable(json['osmType'], 20),
      osmId: (json['osmId'] as num?)?.toInt(),
      openingHours: MosqueModel.truncateNullable(json['openingHours'], 120),
      phoneNumber: OsmLinks.sanitizePhone(
        json['phoneNumber'] is String ? json['phoneNumber'] as String : null,
      ),
      website: OsmLinks.sanitizeWebsite(
        json['website'] is String ? json['website'] as String : null,
      )?.toString(),
      image: imageJson is Map
          ? MosqueImage.tryFromJson(Map<String, dynamic>.from(imageJson))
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
    'phoneNumber': phoneNumber,
    'website': website,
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
      phoneNumber: phoneNumber,
      website: website,
      image: image,
    );
  }

  /// Same physical mosque? Matches by id, or by proximity + name so a
  /// legacy Places favorite is recognised as the OSM mosque.
  bool matches({
    required String otherId,
    double? otherLat,
    double? otherLng,
    String? otherName,
  }) {
    if (id == otherId) return true;
    if (otherLat == null || otherLng == null) return false;
    final distance = MosqueModel.haversineMeters(lat, lng, otherLat, otherLng);
    if (distance > 75) return false;
    if (otherName == null) return distance <= 25;
    return name.trim().toLowerCase() == otherName.trim().toLowerCase() ||
        (arabicName != null &&
            arabicName!.trim().toLowerCase() == otherName.trim().toLowerCase());
  }
}
