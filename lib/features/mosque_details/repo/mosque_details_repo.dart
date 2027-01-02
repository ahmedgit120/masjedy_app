import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/repo/wikimedia_image_service.dart';

import '../models/mosque_detail_model.dart';

class MosqueDetailsRepo {
  final FavoriteRepo _favoriteRepo = FavoriteRepo.instance;
  final WikimediaImageService _imageService;

  MosqueDetailsRepo({WikimediaImageService? imageService})
    : _imageService = imageService ?? WikimediaImageService();

  /// Photo for a mosque opened without one (e.g. beyond the list's
  /// enrichment window, or from favorites): exact OSM Commons tag
  /// first, then the cautious geosearch match. Never throws.
  Future<MosqueImage?> fetchPhoto(MosqueModel mosque) async {
    if (mosque.image != null) return mosque.image;
    try {
      final enriched = await _imageService.enrich([mosque]);
      return enriched.firstOrNull?.image;
    } catch (_) {
      return null;
    }
  }

  MosqueDetailModel buildPreviewDetails(MosqueModel mosque) {
    return MosqueDetailModel(
      id: mosque.id,
      name: mosque.name,
      arabicName: mosque.arabicName,
      address: mosque.address,
      latitude: mosque.lat,
      longitude: mosque.lng,
      distanceKm: mosque.distanceMeters / 1000,
      bearingDegrees: mosque.bearingDegrees,
      image: mosque.image,
      phoneNumber: mosque.phoneNumber,
      website: mosque.website,
      openingHours: mosque.openingHours,
      isFavorite: _favoriteRepo.isFavoriteSync(
        mosque.id,
        lat: mosque.lat,
        lng: mosque.lng,
        name: mosque.name,
      ),
      amenities: mosque.amenities,
      osmType: mosque.osmType,
      osmId: mosque.osmId,
    );
  }

  Future<bool> isFavorite(MosqueModel mosque) {
    return _favoriteRepo.isFavorite(
      mosque.id,
      lat: mosque.lat,
      lng: mosque.lng,
      name: mosque.name,
    );
  }

  Future<void> toggleFavorite(MosqueDetailModel mosque) async {
    await _favoriteRepo.setFavorite(
      FavoriteModel.fromMosqueDetails(mosque),
      isFavorite: mosque.isFavorite,
    );
  }
}
