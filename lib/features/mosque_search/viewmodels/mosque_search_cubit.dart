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
  final Future<Position> Function() _positionLoader;
  final Future<LocationPermission> Function() _permissionChecker;
  final Future<LocationPermission> Function() _permissionRequester;
  final Future<bool> Function({required bool locationSettings}) _settingsOpener;

  List<MosqueModel> _all = [];

  /// Active search text, re-applied to every success emit (cache,
  /// fetch, enrichment) so a refresh never drops the user's filter.
  String _query = '';
  Position? _lastFetchPosition;
  StreamSubscription<Position>? _positionSubscription;

  /// True while showing a manually picked city: GPS stream updates
  /// must not silently replace the user's choice.
  bool _manualLocation = false;

  static const _kLocationThresholdMeters = AppConstants.locationThresholdMeters;
  int _loadGeneration = 0;
  static const _kStreamDistanceFilter =
      AppConstants.locationStreamDistanceFilterMeters;

  MosqueSearchCubit({
    LocationService? locationService,
    MosqueSearchRepo? repo,
    Future<Position> Function()? positionLoader,
    Future<LocationPermission> Function()? permissionChecker,
    Future<LocationPermission> Function()? permissionRequester,
    Future<bool> Function({required bool locationSettings})? settingsOpener,
  }) : _locationService = locationService ?? LocationService(),
       _repo = repo ?? MosqueSearchRepo(),
       _positionLoader =
           positionLoader ?? SharedLocationService.instance.getCurrentLocation,
       _permissionChecker = permissionChecker ?? Geolocator.checkPermission,
       _permissionRequester =
           permissionRequester ?? Geolocator.requestPermission,
       _settingsOpener =
           settingsOpener ??
           (({required bool locationSettings}) => locationSettings
               ? Geolocator.openLocationSettings()
               : Geolocator.openAppSettings()),
       super(MosqueSearchInitial());

  void _safeEmit(MosqueSearchState state) {
    if (!isClosed) emit(state);
  }

  List<MosqueModel> get _filtered {
    if (_query.isEmpty) return _all;
    return _all
        .where(
          (m) =>
              ArabicText.containsNormalized(m.name, _query) ||
              (m.arabicName != null &&
                  ArabicText.containsNormalized(m.arabicName!, _query)) ||
              ArabicText.containsNormalized(m.address, _query),
        )
        .toList();
  }

  void _emitSuccess() => _safeEmit(MosqueSearchSuccess(_filtered));

  /// Starts continuous location tracking and triggers an immediate initial load.
  ///
  /// Idempotent while data is shown. Returning to the tab in a
  /// permission/error state retries, so granting permission in
  /// system settings recovers without an app restart.
  Future<void> startTracking() async {
    if (_positionSubscription != null) {
      if (state is MosqueSearchPermissionDenied || state is MosqueSearchError) {
        await loadMosques();
      }
      return;
    }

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
  /// Without it, permission is checked first: a denial surfaces as
  /// [MosqueSearchPermissionDenied] (request/settings/manual city),
  /// never as a blank screen or a generic server error.
  Future<void> loadMosques({Position? position}) async {
    _manualLocation = false;
    if (position == null) {
      final issue = await _permissionIssue();
      if (isClosed) return;
      if (issue != null) {
        _safeEmit(MosqueSearchPermissionDenied(issue));
        return;
      }
    }
    final generation = ++_loadGeneration;
    try {
      if (state is! MosqueSearchSuccess) _safeEmit(MosqueSearchLocating());
      final pos = position ?? await _positionLoader();
      if (isClosed || generation != _loadGeneration) return;
      _lastFetchPosition = pos;
      await _loadAt(pos.latitude, pos.longitude, generation);
    } catch (e) {
      await _handleLoadError(e, generation, showedCache: false);
    }
  }

  /// Manual-city fallback when location permission is unavailable:
  /// loads mosques around [lat]/[lng] without touching GPS.
  Future<void> loadMosquesAtCoordinates({
    required double lat,
    required double lng,
  }) async {
    if (!MosqueModel.isValidCoordinates(lat, lng)) return;
    _manualLocation = true;
    _lastFetchPosition = null;
    final generation = ++_loadGeneration;
    try {
      if (state is! MosqueSearchSuccess) _safeEmit(MosqueSearchLocating());
      await _loadAt(lat, lng, generation);
    } catch (e) {
      await _handleLoadError(e, generation, showedCache: false);
    }
  }

  Future<void> _loadAt(double lat, double lng, int generation) async {
    var showedCache = false;
    try {
      // Instant cached result for this place, then a silent refresh.
      final cached = await _repo.loadCache(lat: lat, lng: lng);
      if (isClosed || generation != _loadGeneration) return;
      if (cached != null && cached.isNotEmpty) {
        showedCache = true;
        _all = cached;
        _emitSuccess();
      } else if (state is! MosqueSearchSuccess) {
        _safeEmit(MosqueSearchLoading());
      }

      final mosques = await _repo.fetchNearbyMosques(lat: lat, lng: lng);
      if (isClosed || generation != _loadGeneration) return;
      _all = mosques;
      _emitSuccess();
      // Cache persistence is best-effort and separate: its failure
      // must never turn a successful fetch into an error state.
      try {
        await _repo.saveCache(lat: lat, lng: lng, mosques: mosques);
      } catch (_) {}
      if (isClosed || generation != _loadGeneration) return;
      _enrichSilently(generation, lat, lng, mosques);
    } catch (e) {
      await _handleLoadError(e, generation, showedCache: showedCache);
    }
  }

  Future<void> _handleLoadError(
    Object error,
    int generation, {
    required bool showedCache,
  }) async {
    // A valid cached list stays on screen if the refresh fails.
    if (showedCache || isClosed || generation != _loadGeneration) return;
    final issue = await _issueForError(error);
    if (isClosed || generation != _loadGeneration) return;
    if (issue != null) {
      _safeEmit(MosqueSearchPermissionDenied(issue));
      return;
    }
    final (message, canRetry, errorType) = _parseError(error);
    _safeEmit(
      MosqueSearchError(message, canRetry: canRetry, errorType: errorType),
    );
  }

  /// Current permission issue, or null when granted/undeterminable
  /// (undeterminable falls through to the position loader).
  Future<MosquePermissionIssue?> _permissionIssue() async {
    try {
      return switch (await _permissionChecker()) {
        LocationPermission.denied => MosquePermissionIssue.denied,
        LocationPermission.deniedForever =>
          MosquePermissionIssue.permanentlyDenied,
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  /// Maps location failures — including the plain [Exception]s
  /// [LocationService] throws — to an explicit permission issue.
  Future<MosquePermissionIssue?> _issueForError(Object error) async {
    if (error is LocationServiceDisabledException) {
      return MosquePermissionIssue.serviceDisabled;
    }
    if (error is PermissionDeniedException) {
      final permanently = error.message?.contains('permanently') ?? false;
      if (permanently) return MosquePermissionIssue.permanentlyDenied;
      return await _permissionIssue() ?? MosquePermissionIssue.denied;
    }
    final text = error.toString();
    if (text.contains('Location services are disabled')) {
      return MosquePermissionIssue.serviceDisabled;
    }
    if (text.contains('Location permission is not granted')) {
      return await _permissionIssue() ?? MosquePermissionIssue.denied;
    }
    return null;
  }

  /// "Allow location" action from the permission state.
  Future<void> requestPermissionAndReload() async {
    if (isClosed) return;
    LocationPermission permission;
    try {
      permission = await _permissionRequester();
    } catch (_) {
      _safeEmit(
        const MosqueSearchPermissionDenied(MosquePermissionIssue.denied),
      );
      return;
    }
    if (isClosed) return;
    switch (permission) {
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        await loadMosques();
      case LocationPermission.deniedForever:
        _safeEmit(
          const MosqueSearchPermissionDenied(
            MosquePermissionIssue.permanentlyDenied,
          ),
        );
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        _safeEmit(
          const MosqueSearchPermissionDenied(MosquePermissionIssue.denied),
        );
    }
  }

  /// Opens app settings (permanent denial) or location settings
  /// (GPS off), matching the current permission issue.
  Future<void> openSettings() async {
    final current = state;
    final locationSettings =
        current is MosqueSearchPermissionDenied && current.serviceDisabled;
    try {
      await _settingsOpener(locationSettings: locationSettings);
    } catch (_) {
      // Settings unavailable: the permission screen stays as-is.
    }
  }

  /// Wikimedia photo enrichment in the background. Failure or absence
  /// of photos never affects the Overpass list already shown.
  Future<void> _enrichSilently(
    int generation,
    double lat,
    double lng,
    List<MosqueModel> mosques,
  ) async {
    try {
      final enriched = await _repo.enrichImages(mosques);
      if (isClosed || generation != _loadGeneration) return;
      final changed = enriched.any((m) => m.image != null);
      if (!changed) return;
      _all = enriched;
      _emitSuccess();
      try {
        await _repo.saveCache(lat: lat, lng: lng, mosques: enriched);
      } catch (_) {}
    } catch (_) {
      // Optional enrichment: ignore.
    }
  }

  (String, bool, MosqueErrorType) _parseError(Object error) {
    if (error is TimeoutException) {
      return ('search_timeout'.tr(), true, MosqueErrorType.network);
    }
    if (error is DioException) {
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => (
          'search_timeout'.tr(),
          true,
          MosqueErrorType.network,
        ),
        DioExceptionType.connectionError => (
          'search_no_internet'.tr(),
          true,
          MosqueErrorType.network,
        ),
        DioExceptionType.badResponse => (
          'search_server_error'.tr(),
          false,
          MosqueErrorType.server,
        ),
        _ => ('search_timeout'.tr(), true, MosqueErrorType.network),
      };
    }
    return ('search_server_error'.tr(), true, MosqueErrorType.network);
  }

  void _onPositionUpdate(Position position) {
    if (isClosed || _manualLocation) return;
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
    if (isClosed || state is MosqueSearchSuccess) return;
    // A permission/service failure on the stream is surfaced as the
    // explicit permission state, not swallowed into a blank screen.
    _issueForError(error).then((issue) {
      if (issue != null && !isClosed && state is! MosqueSearchSuccess) {
        _safeEmit(MosqueSearchPermissionDenied(issue));
      }
    });
  }

  /// Delete-my-data: stop GPS stream, forget list/query/position,
  /// and invalidate any in-flight load so its result (and cache
  /// write) cannot resurrect nearby mosques after the wipe.
  void resetForDelete() {
    _loadGeneration++;
    stopTracking();
    _all = [];
    _query = '';
    _lastFetchPosition = null;
    _manualLocation = false;
    _safeEmit(MosqueSearchInitial());
  }

  void search(String query) {
    if (isClosed) return;
    // Ignored outside Success: typing during loading/permission
    // must not fabricate a list or stash a stale filter.
    if (state is! MosqueSearchSuccess) return;
    _query = query.trim();
    _emitSuccess();
  }

  @override
  Future<void> close() {
    _positionSubscription?.cancel();
    return super.close();
  }
}
