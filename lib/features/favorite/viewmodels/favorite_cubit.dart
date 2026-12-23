import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/services/shared_location_service.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';

import 'favorite_states.dart';

class FavoriteCubit extends Cubit<FavoriteState> {
  final FavoriteRepo _repo;

  /// Current position when available (never prompts: favorites
  /// must display even without location permission).
  final Future<Position?> Function() _positionLoader;

  StreamSubscription? _favoritesSubscription;
  Position? _currentPosition;
  int _generation = 0;

  FavoriteCubit({
    FavoriteRepo? repo,
    Future<Position?> Function()? positionLoader,
  }) : _repo = repo ?? FavoriteRepo.instance,
       _positionLoader = positionLoader ?? _defaultPosition,
       super(FavoriteInitial());

  static Future<Position?> _defaultPosition() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      // Last-known first (instant); shared service only as a
      // short-bounded fallback so the list never waits on GPS.
      return await Geolocator.getLastKnownPosition() ??
          await SharedLocationService.instance.getCurrentLocation().timeout(
            const Duration(seconds: 3),
          );
    } catch (_) {
      return null;
    }
  }

  void _safeEmit(FavoriteState state) {
    if (!isClosed) emit(state);
  }

  /// Recomputes distance/bearing from the current position (when
  /// known) and sorts nearest-first; otherwise keeps name order
  /// and the stored distance.
  List<FavoriteModel> _withCurrentDistances(List<FavoriteModel> favorites) {
    final pos = _currentPosition;
    if (pos == null) return favorites;
    return favorites
        .map((f) => f.withDistanceFrom(pos.latitude, pos.longitude))
        .toList()
      ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
  }

  Future<void> loadFavorites() async {
    final generation = ++_generation;
    _safeEmit(FavoriteLoading());
    _currentPosition = await _positionLoader();
    if (isClosed || generation != _generation) return;
    await _favoritesSubscription?.cancel();
    if (isClosed) return;
    _favoritesSubscription = _repo.watchFavorites().listen(
      (favorites) =>
          _safeEmit(FavoriteSuccess(_withCurrentDistances(favorites))),
      onError: (Object error, StackTrace stackTrace) {
        _safeEmit(FavoriteError(error.toString()));
      },
    );
  }

  /// Delete-my-data: forget the current position, drop the watch
  /// subscription and show an empty list. In-flight loads are
  /// generation-discarded.
  Future<void> resetForDelete() async {
    _generation++;
    _currentPosition = null;
    await _favoritesSubscription?.cancel();
    _favoritesSubscription = null;
    _safeEmit(FavoriteSuccess(const []));
  }

  /// Serialized inside the repo: concurrent double-taps toggle in
  /// order and end with the correct parity.
  Future<void> toggleFavorite(FavoriteModel favorite) =>
      _repo.toggleFavorite(favorite);

  @override
  Future<void> close() async {
    await _favoritesSubscription?.cancel();
    return super.close();
  }
}
