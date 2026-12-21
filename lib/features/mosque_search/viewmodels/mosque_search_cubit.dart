import 'dart:async';
import 'package:arabic_search/arabic_search.dart';
import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mosques_app/core/constants/app_constants.dart';
import 'package:mosques_app/core/services/location_service.dart';
import 'package:mosques_app/core/services/shared_location_service.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/repo/mosque_search_repo.dart';
import 'mosque_search_states.dart';

class MosqueSearchCubit extends Cubit<MosqueSearchState> {
  final LocationService _locationService;
  final MosqueSearchRepo _repo;

  List<MosqueModel> _all = [];
  Position? _lastFetchPosition;
  StreamSubscription<Position>? _positionSubscription;

  static const _kLocationThresholdMeters =
      AppConstants.locationThresholdMeters;
  int _loadGeneration = 0;
  static const _kStreamDistanceFilter =
      AppConstants.locationStreamDistanceFilterMeters;

  MosqueSearchCubit()
    : _locationService = LocationService(),
      _repo = MosqueSearchRepo(),
      super(MosqueSearchInitial());

  /// Starts continuous location tracking and triggers an immediate initial load.
  ///
  /// Idempotent — calling again while already tracking is a no-op.
  /// On each OS-filtered position update (every [_kStreamDistanceFilter] m),
  /// checks if the user has moved more than [_kLocationThresholdMeters] from
  /// the last fetch point; if so, re-fetches from the API automatically.
  Future<void> startTracking() async {
    if (_positionSubscription != null) return;

    _positionSubscription = _locationService
        .getPositionStream(distanceFilter: _kStreamDistanceFilter)
        .listen(_onPositionUpdate, onError: _onStreamError);

    // Skip reload when valid data is already displayed (e.g. returning to tab).
    // _onPositionUpdate will still trigger a fetch if the user moves past the threshold.
    if (state is! MosqueSearchSuccess) {
      await loadMosques();
    }
  }

  void stopTracking() {
    _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  /// Loads nearby mosques.
  ///
  /// [position] — when called from a stream update the position is already
  /// known and passed directly, avoiding a redundant GPS round-trip.
  /// When called for the initial load [position] is null and the shared
  /// location service fetches it (deduplicating any concurrent requests).
  Future<void> loadMosques({Position? position}) async {
    final generation = ++_loadGeneration;
    var showedCache = false;
    try {
      if (state is! MosqueSearchSuccess) emit(MosqueSearchLocating());
      final pos =
          position ?? await SharedLocationService.instance.getCurrentLocation();
      _lastFetchPosition = pos;

      // Instant cached result for this place, then a silent refresh.
      final cached = await _repo.loadCache(
        lat: pos.latitude,
        lng: pos.longitude,
      );
      if (cached != null && cached.isNotEmpty) {
        showedCache = true;
        _all = cached;
        if (!isClosed && generation == _loadGeneration) {
          emit(MosqueSearchSuccess(_all));
        }
      } else if (state is! MosqueSearchSuccess) {
        emit(MosqueSearchLoading());
      }

      final mosques = await _repo.fetchNearbyMosques(
        lat: pos.latitude,
        lng: pos.longitude,
      );
      if (isClosed || generation != _loadGeneration) return;
      _all = mosques;
      emit(MosqueSearchSuccess(_all));
      await _repo.saveCache(
        lat: pos.latitude,
        lng: pos.longitude,
        mosques: mosques,
      );
      _enrichSilently(generation, pos, mosques);
    } catch (e) {
      // A valid cached list stays on screen if the refresh fails.
      if (showedCache) return;
      final (message, canRetry, errorType) = _parseError(e);
      emit(MosqueSearchError(message, canRetry: canRetry, errorType: errorType));
    }
  }

  /// Wikimedia photo enrichment in the background. Failure or absence
  /// of photos never affects the Overpass list already shown.
  Future<void> _enrichSilently(
    int generation,
    Position pos,
    List<MosqueModel> mosques,
  ) async {
    try {
      final enriched = await _repo.enrichImages(mosques);
      if (isClosed || generation != _loadGeneration) return;
      final changed = enriched.any(
        (m) => m.image != null,
      );
      if (!changed) return;
      _all = enriched;
      emit(MosqueSearchSuccess(_all));
      await _repo.saveCache(
        lat: pos.latitude,
        lng: pos.longitude,
        mosques: enriched,
      );
    } catch (_) {
      // Optional enrichment: ignore.
    }
  }

  (String, bool, MosqueErrorType) _parseError(Object error) {
    if (error is DioException) {
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          ('search_timeout'.tr(), true, MosqueErrorType.network),
        DioExceptionType.connectionError =>
          ('search_no_internet'.tr(), true, MosqueErrorType.network),
        DioExceptionType.badResponse =>
          ('search_server_error'.tr(), false, MosqueErrorType.server),
        _ => ('search_timeout'.tr(), true, MosqueErrorType.network),
      };
    }
    if (error is LocationServiceDisabledException) {
      return ('location_services_disabled'.tr(), true, MosqueErrorType.location);
    }
    if (error is PermissionDeniedException) {
      final permanently = error.message?.contains('permanently') ?? false;
      return (
        permanently
            ? 'location_permission_permanently_denied'.tr()
            : 'location_permission_denied'.tr(),
        !permanently,
        MosqueErrorType.location,
      );
    }
    return ('search_server_error'.tr(), true, MosqueErrorType.network);
  }

  void _onPositionUpdate(Position position) {
    if (state is MosqueSearchLocating || state is MosqueSearchLoading) return;

    if (_lastFetchPosition == null) {
      loadMosques(position: position);
      return;
    }

    final distance = Geolocator.distanceBetween(
      _lastFetchPosition!.latitude,
      _lastFetchPosition!.longitude,
      position.latitude,
      position.longitude,
    );


    if (distance >= _kLocationThresholdMeters) {
      loadMosques(position: position);
    }
  }

  void _onStreamError(Object error) {
    // Location stream errors are non-fatal; the next update retries.
  }

  void search(String query) {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) {
      emit(MosqueSearchSuccess(_all));
      return;
    }

    final filtered = _all
        .where(
          (m) =>
              ArabicText.containsNormalized(m.name, trimmedQuery) ||
              ArabicText.containsNormalized(m.address, trimmedQuery),
        )
        .toList();
    emit(MosqueSearchSuccess(filtered));
  }

  @override
  Future<void> close() {
    _positionSubscription?.cancel();
    return super.close();
  }
}
