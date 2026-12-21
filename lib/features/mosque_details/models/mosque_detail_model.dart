import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';

/// Mosque details from OpenStreetMap data (+ optional Wikimedia
/// photo). No ratings/reviews: OSM does not provide them.
class MosqueDetailModel {
  final String id;
  final String name;
  final String? arabicName;
  final String address;
  final double latitude;
  final double longitude;
  final double distanceKm;
  final double bearingDegrees;
  final MosqueImage? image;
  final String? phoneNumber;
  final String? website;
  final String? openingHours;
  final bool isFavorite;
  final List<String> amenities;
  final String? osmType;
  final int? osmId;

  const MosqueDetailModel({
    required this.id,
    required this.name,
    this.arabicName,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.distanceKm = 0.0,
    this.bearingDegrees = 0,
    this.image,
    this.phoneNumber,
    this.website,
    this.openingHours,
    this.isFavorite = false,
    this.amenities = const [],
    this.osmType,
    this.osmId,
  });

  String? get imageUrl => image?.url;

  /// Location line for the details card: the address when OSM has
  /// one (street/area/city from addr tags), otherwise empty and the
  /// UI shows a readable "location on the map" fallback. Raw
  /// coordinates are never shown to the user; they stay internal
  /// for the directions button.
  String get locationLabel => address.trim();

  MosqueDetailModel copyWith({bool? isFavorite, MosqueImage? image}) {
    return MosqueDetailModel(
      id: id,
      name: name,
      arabicName: arabicName,
      address: address,
      latitude: latitude,
      longitude: longitude,
      distanceKm: distanceKm,
      bearingDegrees: bearingDegrees,
      image: image ?? this.image,
      phoneNumber: phoneNumber,
      website: website,
      openingHours: openingHours,
      isFavorite: isFavorite ?? this.isFavorite,
      amenities: amenities,
      osmType: osmType,
      osmId: osmId,
    );
  }
}
