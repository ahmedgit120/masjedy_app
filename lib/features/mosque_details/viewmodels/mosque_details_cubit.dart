import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import '../models/mosque_detail_model.dart';
import '../repo/mosque_details_repo.dart';
import 'mosque_details_state.dart';

class MosqueDetailsCubit extends Cubit<MosqueDetailsState> {
  final MosqueDetailsRepo _repo;
  String _lastMosqueId = '';
  MosqueModel? _preview;

  /// Guards async completions: a slow load for mosque A must never
  /// overwrite the screen after mosque B was requested.
  int _loadGeneration = 0;

  /// Serializes favorite toggles so double-taps apply in order.
  Future<void> _toggleQueue = Future.value();

  MosqueDetailsCubit(this._repo) : super(MosqueDetailsInitial());

  void _safeEmit(MosqueDetailsState state) {
    if (!isClosed) emit(state);
  }

  Future<void> loadMosqueDetails(
    String mosqueId, {
    MosqueModel? preview,
  }) async {
    final current = state;
    if (current is MosqueDetailsSuccess && current.mosque.id == mosqueId) {
      return;
    }

    final generation = ++_loadGeneration;
    _lastMosqueId = mosqueId;
    // A preview for a different mosque is stale/wrong: never show
    // one mosque's details under another's id.
    _preview = (preview != null && preview.id == mosqueId) ? preview : null;

    if (_preview != null) {
      final previewDetails = _repo.buildPreviewDetails(_preview!);
      final isFavorite = await _repo.isFavorite(_preview!);
      if (isClosed || generation != _loadGeneration) return;
      _safeEmit(
        MosqueDetailsSuccess(previewDetails.copyWith(isFavorite: isFavorite)),
      );
      // Opened without a photo: try to fetch one in the background
      // and swap it into the hero when it arrives.
      if (_preview!.image == null) {
        final preview = _preview!;
        _repo.fetchPhoto(preview).then((image) {
          if (image == null ||
              isClosed ||
              generation != _loadGeneration ||
              state is! MosqueDetailsSuccess) {
            return;
          }
          final current = (state as MosqueDetailsSuccess).mosque;
          if (current.id != preview.id || current.image != null) return;
          _safeEmit(MosqueDetailsSuccess(current.copyWith(image: image)));
        });
      }
      return;
    }

    _safeEmit(
      MosqueDetailsError(
        'Mosque details are unavailable until nearby mosques are loaded.',
      ),
    );
  }

  Future<void> retry() => loadMosqueDetails(_lastMosqueId, preview: _preview);

  Future<void> toggleFavorite() {
    final result = _toggleQueue.then((_) => _toggleFavoriteOnce());
    _toggleQueue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _toggleFavoriteOnce() async {
    final current = state;
    if (current is! MosqueDetailsSuccess || isClosed) return;

    final updated = current.mosque.copyWith(
      isFavorite: !current.mosque.isFavorite,
    );
    _safeEmit(MosqueDetailsSuccess(updated));

    try {
      await _repo.toggleFavorite(updated);
    } catch (_) {
      // Write failed: roll the optimistic heart back so the UI
      // never claims a favorite that was not persisted.
      if (!isClosed && state is MosqueDetailsSuccess) {
        final now = (state as MosqueDetailsSuccess).mosque;
        if (now.id == updated.id && now.isFavorite == updated.isFavorite) {
          _safeEmit(MosqueDetailsSuccess(current.mosque));
        }
      }
      rethrow;
    }
  }

  MosqueDetailModel? get mosque => state is MosqueDetailsSuccess
      ? (state as MosqueDetailsSuccess).mosque
      : null;
}
