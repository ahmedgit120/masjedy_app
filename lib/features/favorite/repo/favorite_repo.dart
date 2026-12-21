import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';

class FavoriteRepo {
  FavoriteRepo._();

  static final FavoriteRepo instance = FavoriteRepo._();
  static const String boxName = 'favoritesBox';

  Future<Box<Map>> _openBox() async {
    if (Hive.isBoxOpen(boxName)) {
      return Hive.box<Map>(boxName);
    }
    return Hive.openBox<Map>(boxName);
  }

  Future<List<FavoriteModel>> getFavorites() async {
    final box = await _openBox();
    await _migrateLegacyEntries(box);
    return _readFavorites(box);
  }

  Stream<List<FavoriteModel>> watchFavorites() async* {
    final box = await _openBox();
    await _migrateLegacyEntries(box);
    yield _readFavorites(box);
    yield* box.watch().map((_) => _readFavorites(box));
  }

  /// Rewrites legacy Places-era entries under their migrated ids
  /// (name + coordinates), dropping photo references. Idempotent.
  Future<void> _migrateLegacyEntries(Box<Map> box) async {
    final legacyKeys = <dynamic>[];
    final migrated = <String, Map<String, dynamic>>{};
    for (final entry in box.toMap().entries) {
      // A corrupt entry must not take down the whole favorites list:
      // skip it here (and in _readFavorites) instead of throwing.
      final FavoriteModel favorite;
      final Map<String, dynamic> value;
      try {
        value = Map<String, dynamic>.from(
          entry.value.cast<dynamic, dynamic>(),
        );
        favorite = FavoriteModel.fromJson(value);
      } catch (_) {
        continue;
      }
      final needsMigration = entry.key != favorite.id ||
          value.containsKey('photoReference') ||
          value.containsKey('isOpen');
      if (needsMigration) {
        legacyKeys.add(entry.key);
        migrated[favorite.id] = favorite.toJson();
      }
    }
    if (legacyKeys.isEmpty) return;
    await box.putAll(migrated);
    await box.deleteAll(
      legacyKeys.where((k) => !migrated.containsKey(k)),
    );
  }

  Future<void> setFavorite(
    FavoriteModel favorite, {
    required bool isFavorite,
  }) async {
    final box = await _openBox();
    await _migrateLegacyEntries(box);
    if (isFavorite) {
      await box.put(favorite.id, favorite.toJson());
      return;
    }
    // Remove this entry and any legacy twin of the same mosque.
    final keysToDelete = <dynamic>[];
    for (final entry in box.toMap().entries) {
      final FavoriteModel stored;
      try {
        stored = FavoriteModel.fromJson(
          Map<String, dynamic>.from(
            entry.value.cast<dynamic, dynamic>(),
          ),
        );
      } catch (_) {
        continue; // corrupt entry: leave it, never block removal
      }
      if (stored.matches(
        otherId: favorite.id,
        otherLat: favorite.lat,
        otherLng: favorite.lng,
        otherName: favorite.name,
      )) {
        keysToDelete.add(entry.key);
      }
    }
    await box.deleteAll(keysToDelete);
  }

  Future<bool> isFavorite(
    String mosqueId, {
    double? lat,
    double? lng,
    String? name,
  }) async {
    final box = await _openBox();
    await _migrateLegacyEntries(box);
    return _readFavorites(box).any(
      (f) => f.matches(
        otherId: mosqueId,
        otherLat: lat,
        otherLng: lng,
        otherName: name,
      ),
    );
  }

  bool isFavoriteSync(
    String mosqueId, {
    double? lat,
    double? lng,
    String? name,
  }) {
    if (!Hive.isBoxOpen(boxName)) return false;
    return _readFavorites(Hive.box<Map>(boxName)).any(
      (f) => f.matches(
        otherId: mosqueId,
        otherLat: lat,
        otherLng: lng,
        otherName: name,
      ),
    );
  }

  List<FavoriteModel> _readFavorites(Box<Map> box) {
    final favorites = <FavoriteModel>[];
    for (final item in box.values) {
      try {
        favorites.add(
          FavoriteModel.fromJson(
            Map<String, dynamic>.from(item.cast<dynamic, dynamic>()),
          ),
        );
      } catch (_) {
        // Skip a corrupt entry instead of losing the whole list.
      }
    }
    favorites.sort((a, b) => a.name.compareTo(b.name));
    return favorites;
  }
}
