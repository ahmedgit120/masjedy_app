import 'dart:async';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';

class FavoriteRepo {
  FavoriteRepo._();

  static final FavoriteRepo instance = FavoriteRepo._();
  static const String boxName = 'favoritesBox';

  /// Serializes every mutation so concurrent toggles (double-taps,
  /// list + details at once) can never interleave read/write and
  /// lose or resurrect an entry.
  Future<void> _queue = Future.value();

  Future<T> _serialized<T>(Future<T> Function() op) {
    final result = _queue.then((_) => op());
    // Keep the chain alive even when one operation fails.
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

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
  /// (name + coordinates), dropping photo references, and deletes
  /// corrupt entries (unparseable / invalid coordinates) so they
  /// cannot accumulate or break the list forever. Idempotent.
  Future<void> _migrateLegacyEntries(Box<Map> box) async {
    final legacyKeys = <dynamic>[];
    final corruptKeys = <dynamic>[];
    final migrated = <String, Map<String, dynamic>>{};
    for (final entry in box.toMap().entries) {
      final FavoriteModel favorite;
      final Map<String, dynamic> value;
      try {
        value = Map<String, dynamic>.from(entry.value.cast<dynamic, dynamic>());
        favorite = FavoriteModel.fromJson(value);
      } catch (_) {
        corruptKeys.add(entry.key);
        continue;
      }
      final storedImage = value['image'];
      final needsMigration =
          entry.key != favorite.id ||
          value.containsKey('photoReference') ||
          value.containsKey('isOpen') ||
          // A stored image that no longer passes the whitelist is
          // dropped from storage, not just hidden at read time.
          (storedImage != null && favorite.image == null);
      if (needsMigration) {
        legacyKeys.add(entry.key);
        migrated[favorite.id] = favorite.toJson();
      }
    }
    if (corruptKeys.isNotEmpty) await box.deleteAll(corruptKeys);
    if (legacyKeys.isEmpty) return;
    await box.putAll(migrated);
    await box.deleteAll(legacyKeys.where((k) => !migrated.containsKey(k)));
  }

  /// Atomic toggle: the read-check-write runs inside the mutation
  /// queue, so N concurrent toggles end in the correct parity.
  /// Returns the new favorite state.
  Future<bool> toggleFavorite(FavoriteModel favorite) {
    return _serialized(() async {
      final currently = await _isFavorite(favorite);
      await _setFavorite(favorite, isFavorite: !currently);
      return !currently;
    });
  }

  Future<void> setFavorite(FavoriteModel favorite, {required bool isFavorite}) {
    return _serialized(() => _setFavorite(favorite, isFavorite: isFavorite));
  }

  Future<void> _setFavorite(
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
          Map<String, dynamic>.from(entry.value.cast<dynamic, dynamic>()),
        );
      } catch (_) {
        keysToDelete.add(entry.key); // corrupt: clean it up
        continue;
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

  Future<bool> _isFavorite(FavoriteModel favorite) async {
    final box = await _openBox();
    await _migrateLegacyEntries(box);
    return _readFavorites(box).any(
      (f) => f.matches(
        otherId: favorite.id,
        otherLat: favorite.lat,
        otherLng: favorite.lng,
        otherName: favorite.name,
      ),
    );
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
    final seenIds = <String>{};
    for (final item in box.values) {
      try {
        final favorite = FavoriteModel.fromJson(
          Map<String, dynamic>.from(item.cast<dynamic, dynamic>()),
        );
        if (seenIds.add(favorite.id)) favorites.add(favorite);
      } catch (_) {
        // Skip a corrupt entry instead of losing the whole list;
        // _migrateLegacyEntries deletes it from storage.
      }
    }
    favorites.sort((a, b) => a.name.compareTo(b.name));
    return favorites;
  }
}
