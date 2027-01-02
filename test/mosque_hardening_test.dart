import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/favorite/repo/favorite_repo.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_cubit.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_states.dart';
import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_details/repo/mosque_details_repo.dart';
import 'package:mosques_app/features/mosque_details/viewmodels/mosque_details_cubit.dart';
import 'package:mosques_app/features/mosque_details/viewmodels/mosque_details_state.dart';
import 'package:mosques_app/features/mosque_details/views/mosque_details_screen.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/models/osm_links.dart';
import 'package:mosques_app/features/mosque_search/repo/mosque_search_repo.dart';
import 'package:mosques_app/features/mosque_search/repo/wikimedia_image_service.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_cubit.dart';
import 'package:mosques_app/features/mosque_search/viewmodels/mosque_search_states.dart';
import 'package:mosques_app/features/mosque_search/views/mosque_search_screen.dart';
import 'package:mosques_app/features/mosque_search/views/widgets/mosque_permission_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

Position pos(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime.now(),
  accuracy: 10,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

const azhar = MosqueModel(
  id: 'osm:way/1',
  name: 'Al-Azhar Mosque',
  arabicName: 'الجامع الأزهر',
  address: 'Cairo',
  distanceMeters: 450,
  lat: 30.0459,
  lng: 31.2627,
  phoneNumber: '+20 100 123 4567',
  website: 'https://example.org',
);
const hussein = MosqueModel(
  id: 'osm:node/2',
  name: 'مسجد الحسين',
  address: 'Cairo',
  distanceMeters: 900,
  lat: 30.0478,
  lng: 31.2630,
);

class FakeMosqueRepo extends MosqueSearchRepo {
  FakeMosqueRepo({this.saveThrows = false});
  final bool saveThrows;
  int fetchCalls = 0;

  @override
  Future<List<MosqueModel>?> loadCache({
    required double lat,
    required double lng,
    DateTime? now,
  }) async => null;

  @override
  Future<List<MosqueModel>> fetchNearbyMosques({
    required double lat,
    required double lng,
  }) async {
    fetchCalls++;
    return [azhar, hussein];
  }

  @override
  Future<void> saveCache({
    required double lat,
    required double lng,
    required List<MosqueModel> mosques,
    DateTime? now,
  }) async {
    if (saveThrows) throw Exception('disk full');
  }

  @override
  Future<List<MosqueModel>> enrichImages(List<MosqueModel> mosques) async =>
      mosques;
}

Map<String, dynamic> el(
  int id,
  double lat,
  double lng,
  Map<String, dynamic> tags,
) => {'type': 'node', 'id': id, 'lat': lat, 'lon': lng, 'tags': tags};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await setUpScreenshotHarness();
    final dir = await Directory.systemTemp.createTemp('masjedy_hardening');
    Hive.init(dir.path);
  });

  group('mosque permission state', () {
    test('denied permission is explicit, GPS never attempted', () async {
      var loaderCalls = 0;
      final cubit = MosqueSearchCubit(
        repo: FakeMosqueRepo(),
        permissionChecker: () async => LocationPermission.denied,
        positionLoader: () async {
          loaderCalls++;
          return pos(30.0444, 31.2357);
        },
      );
      await cubit.loadMosques();
      expect(cubit.state, isA<MosqueSearchPermissionDenied>());
      expect(
        (cubit.state as MosqueSearchPermissionDenied).issue,
        MosquePermissionIssue.denied,
      );
      expect(loaderCalls, 0);
      await cubit.close();
    });

    test('permanent denial and settings action', () async {
      bool? openedLocationSettings;
      final cubit = MosqueSearchCubit(
        repo: FakeMosqueRepo(),
        permissionChecker: () async => LocationPermission.deniedForever,
        settingsOpener: ({required bool locationSettings}) async {
          openedLocationSettings = locationSettings;
          return true;
        },
      );
      await cubit.loadMosques();
      expect(
        (cubit.state as MosqueSearchPermissionDenied).permanentlyDenied,
        isTrue,
      );
      await cubit.openSettings();
      expect(openedLocationSettings, isFalse); // app settings
      await cubit.close();
    });

    test('request permission then reload succeeds', () async {
      var granted = false;
      final cubit = MosqueSearchCubit(
        repo: FakeMosqueRepo(),
        permissionChecker: () async =>
            granted ? LocationPermission.whileInUse : LocationPermission.denied,
        permissionRequester: () async {
          granted = true;
          return LocationPermission.whileInUse;
        },
        positionLoader: () async => pos(30.0444, 31.2357),
      );
      await cubit.loadMosques();
      expect(cubit.state, isA<MosqueSearchPermissionDenied>());
      await cubit.requestPermissionAndReload();
      expect(cubit.state, isA<MosqueSearchSuccess>());
      await cubit.close();
    });

    test('generic LocationService exception maps to permission', () async {
      final cubit = MosqueSearchCubit(
        repo: FakeMosqueRepo(),
        permissionChecker: () async => LocationPermission.whileInUse,
        positionLoader: () async => throw Exception(
          'Location services are disabled. Please enable GPS.',
        ),
      );
      await cubit.loadMosques();
      expect(
        (cubit.state as MosqueSearchPermissionDenied).issue,
        MosquePermissionIssue.serviceDisabled,
      );
      await cubit.close();
    });

    test('manual city loads without any permission', () async {
      final cubit = MosqueSearchCubit(
        repo: FakeMosqueRepo(),
        permissionChecker: () async => LocationPermission.deniedForever,
      );
      await cubit.loadMosquesAtCoordinates(lat: 30.0444, lng: 31.2357);
      expect(cubit.state, isA<MosqueSearchSuccess>());
      await cubit.close();
    });
  });

  group('search filter persistence', () {
    test('arabicName is searchable; filter survives refresh', () async {
      final repo = FakeMosqueRepo();
      final cubit = MosqueSearchCubit(repo: repo);
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      cubit.search('الأزهر'); // only in arabicName
      var state = cubit.state as MosqueSearchSuccess;
      expect(state.mosques.map((m) => m.id), ['osm:way/1']);
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      state = cubit.state as MosqueSearchSuccess;
      expect(
        state.mosques.map((m) => m.id),
        ['osm:way/1'],
        reason: 'refresh re-applies the active query',
      );
      cubit.search('');
      expect((cubit.state as MosqueSearchSuccess).mosques, hasLength(2));
      await cubit.close();
    });

    test('search outside Success is ignored', () async {
      final cubit = MosqueSearchCubit(repo: FakeMosqueRepo());
      cubit.search('الأزهر');
      expect(cubit.state, isA<MosqueSearchInitial>());
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      expect((cubit.state as MosqueSearchSuccess).mosques, hasLength(2));
      await cubit.close();
    });

    test('saveCache failure never turns success into error', () async {
      final cubit = MosqueSearchCubit(repo: FakeMosqueRepo(saveThrows: true));
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      expect(cubit.state, isA<MosqueSearchSuccess>());
      await cubit.close();
    });

    test('closed cubit ignores search and load emits', () async {
      final cubit = MosqueSearchCubit(repo: FakeMosqueRepo());
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      await cubit.close();
      cubit.search('الأزهر'); // must not throw
      await cubit.loadMosques(position: pos(30.0444, 31.2357));
      expect(cubit.isClosed, isTrue);
    });
  });

  group('overpass hardening', () {
    test('overall deadline bounds all instances', () async {
      var calls = 0;
      final repo = MosqueSearchRepo(
        overallDeadline: const Duration(milliseconds: 60),
        fetcher: (uri, {headers = const {}, body}) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 900));
          return {'elements': []};
        },
        imageService: WikimediaImageService(
          fetcher: (uri, {headers = const {}, body}) async => const {},
          useCache: false,
        ),
      );
      await expectLater(
        repo.fetchNearbyMosques(lat: 30.0444, lng: 31.2357),
        throwsA(isA<TimeoutException>()),
      );
      expect(calls, 1);
    });

    test('remark timeout falls through to next instance', () async {
      final hosts = <String>[];
      final repo = MosqueSearchRepo(
        fetcher: (uri, {headers = const {}, body}) async {
          hosts.add(uri.host);
          if (hosts.length == 1) {
            return {
              'remark': 'runtime error: Query timed out in "query"',
              'elements': [],
            };
          }
          return {
            'elements': [
              for (var i = 0; i < 12; i++)
                el(100 + i, 30.0445 + i * 0.001, 31.2358, {
                  'name:ar': 'مسجد $i',
                }),
            ],
          };
        },
        imageService: WikimediaImageService(
          fetcher: (uri, {headers = const {}, body}) async => const {},
          useCache: false,
        ),
      );
      final mosques = await repo.fetchNearbyMosques(lat: 30.0444, lng: 31.2357);
      expect(hosts, hasLength(2));
      expect(mosques, hasLength(12));
      expect(
        () => MosqueSearchRepo.parseOverpassResponse(
          {'remark': 'Query timed out', 'elements': []},
          userLat: 0,
          userLng: 0,
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('caps, coordinate range, truncation, unnamed dedupe', () {
      final many = MosqueSearchRepo.parseOverpassResponse(
        {
          'elements': [
            for (var i = 0; i < 600; i++)
              el(i, 30.0 + i * 0.001, 31.0, {'name': 'Mosque $i'}),
          ],
        },
        userLat: 30.0,
        userLng: 31.0,
      );
      expect(many.length, lessThanOrEqualTo(MosqueSearchRepo.maxResults));

      final parsed = MosqueSearchRepo.parseOverpassResponse(
        {
          'elements': [
            el(1, 91, 31, {'name': 'Bad lat'}),
            el(2, 30, 181, {'name': 'Bad lng'}),
            el(3, double.nan, 31, {'name': 'NaN'}),
            // Two distinct unnamed mosques 30 m apart: both kept.
            el(4, 30.04450, 31.23580, {'building': 'mosque'}),
            el(5, 30.04477, 31.23580, {'building': 'mosque'}),
            el(6, 30.05, 31.24, {'name': 'x' * 500}),
          ],
        },
        userLat: 30.0444,
        userLng: 31.2357,
      );
      expect(
        parsed.map((m) => m.id),
        containsAll(['osm:node/4', 'osm:node/5', 'osm:node/6']),
      );
      expect(parsed.length, 3);
      expect(parsed.last.name.length, MosqueModel.maxNameLength);
    });

    test('cache: corrupt element dropped, rest kept; place rounded', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = MosqueSearchRepo(
        fetcher: (uri, {headers = const {}, body}) async => const {},
        imageService: WikimediaImageService(
          fetcher: (uri, {headers = const {}, body}) async => const {},
          useCache: false,
        ),
      );
      final now = DateTime(2026, 12, 21, 12);
      await repo.saveCache(
        lat: 30.044419,
        lng: 31.235712,
        now: now,
        mosques: [azhar],
      );
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('overpass_mosques_cache_v1')!;
      expect(raw, contains('"lat":30.044'));
      expect(raw, isNot(contains('30.044419')));

      // Inject a corrupt element next to the valid one.
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      (decoded['mosques'] as List).add({'name': 'Broken', 'lat': 'x'});
      await prefs.setString('overpass_mosques_cache_v1', jsonEncode(decoded));
      final hit = await repo.loadCache(lat: 30.0444, lng: 31.2357, now: now);
      expect(hit!.map((m) => m.id), ['osm:way/1']);

      // Expired cache is evicted, not left behind.
      final expired = await repo.loadCache(
        lat: 30.0444,
        lng: 31.2357,
        now: now.add(const Duration(days: 2)),
      );
      expect(expired, isNull);
      expect(prefs.getString('overpass_mosques_cache_v1'), isNull);
    });
  });

  group('osm links', () {
    test('website https only', () {
      expect(
        OsmLinks.sanitizeWebsite('https://example.org/x')?.host,
        'example.org',
      );
      expect(OsmLinks.sanitizeWebsite('http://example.org')?.scheme, 'https');
      expect(OsmLinks.sanitizeWebsite('www.example.org')?.scheme, 'https');
      expect(OsmLinks.sanitizeWebsite('javascript:alert(1)'), isNull);
      expect(OsmLinks.sanitizeWebsite('data:text/html;base64,x'), isNull);
      expect(OsmLinks.sanitizeWebsite('https://user:pass@example.org'), isNull);
      expect(OsmLinks.sanitizeWebsite('https://localhost'), isNull);
      expect(OsmLinks.sanitizeWebsite('tel:+20100'), isNull);
    });

    test('phone sanitized before tel:', () {
      expect(OsmLinks.sanitizePhone('+20 (100) 123-4567'), '+201001234567');
      expect(
        OsmLinks.sanitizePhone('+201001234567;+201112223334'),
        '+201001234567',
      );
      expect(OsmLinks.sanitizePhone('0100#123'), isNull);
      expect(OsmLinks.sanitizePhone('call-me'), isNull);
      expect(OsmLinks.sanitizePhone('123'), isNull);
      expect(
        OsmLinks.telUri('+20 100 123 4567').toString(),
        'tel:+201001234567',
      );
    });

    test('overpass tags are sanitized at parse', () {
      final m = MosqueModel.fromOverpassElement(
        el(1, 30, 31, {
          'name': 'M',
          'website': 'javascript:alert(1)',
          'phone': '+20 100;ext=9',
        }),
        userLat: 30,
        userLng: 31,
      );
      expect(m!.website, isNull);
      expect(m.phoneNumber, '+20100');
    });
  });

  group('wikimedia hardening', () {
    Map<String, dynamic> page(
      String url, {
      int? thumbW,
      int? size,
      bool thumb = true,
    }) => {
      'title': 'File:Azhar.jpg',
      'coordinates': [
        {'lat': 30.0459, 'lon': 31.2627},
      ],
      'imageinfo': [
        {
          if (thumb) 'thumburl': url,
          'url': url,
          'thumbwidth': ?thumbW,
          'size': ?size,
          'descriptionurl': 'https://evil.example/File:X',
        },
      ],
    };

    test('whitelist at parse: https upload.wikimedia.org only', () {
      final json = {
        'query': {
          'pages': {
            '1': page('https://upload.wikimedia.org/a.jpg', thumbW: 800),
            '2': page('http://upload.wikimedia.org/b.jpg'),
            '3': page('https://thumb.wikimedia.org/c.jpg'),
            '4': page('https://evil.example/d.jpg'),
            '5': page('https://upload.wikimedia.org@evil.example/e.jpg'),
            '6': page('https://upload.wikimedia.org/big.jpg', thumbW: 4000),
            '7': page(
              'https://upload.wikimedia.org/huge.jpg',
              thumb: false,
              size: 50 * 1024 * 1024,
            ),
          },
        },
      };
      final candidates = WikimediaImageService.parseCandidates(json);
      expect(candidates.map((c) => c.imageUrl), [
        'https://upload.wikimedia.org/a.jpg',
      ]);
      expect(candidates.single.sourcePageUrl, isNull);
    });

    test('stricter matching by name and distance', () {
      WikimediaCandidate at(double latOffset, String title) =>
          WikimediaCandidate(
            title: title,
            imageUrl: 'https://upload.wikimedia.org/x.jpg',
            lat: azhar.lat + latOffset,
            lng: azhar.lng,
          );
      // ~110 m, no shared token: rejected.
      expect(
        WikimediaImageService.matchImage(azhar, [at(0.001, 'File:Street.jpg')]),
        isNull,
      );
      // ~11 m, no token: accepted (essentially on site).
      expect(
        WikimediaImageService.matchImage(azhar, [
          at(0.0001, 'File:Street.jpg'),
        ]),
        isNotNull,
      );
      // ~200 m with a shared token: accepted (Commons photo
      // coordinates are often the street in front of the mosque).
      expect(
        WikimediaImageService.matchImage(azhar, [
          at(0.0018, 'File:الجامع الأزهر.jpg'),
        ]),
        isNotNull,
      );
      // ~390 m even with a token: rejected.
      expect(
        WikimediaImageService.matchImage(azhar, [
          at(0.0035, 'File:الجامع الأزهر.jpg'),
        ]),
        isNull,
      );
    });

    test('poisoned cache image is dropped and evicted', () async {
      SharedPreferences.setMockInitialValues({
        'wikimedia_image_cache_v1': jsonEncode({
          azhar.id: {
            'savedAt': DateTime.now().millisecondsSinceEpoch,
            'image': {'url': 'https://evil.example/x.jpg'},
          },
        }),
      });
      var fetchCalls = 0;
      final service = WikimediaImageService(
        fetcher: (uri, {headers = const {}, body}) async {
          fetchCalls++;
          return const {};
        },
      );
      final result = await service.enrich([azhar]);
      expect(result.single.image, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('wikimedia_image_cache_v1'),
        isNot(contains('evil.example')),
      );
      expect(
        fetchCalls,
        1,
        reason: 'poisoned entry pruned on read, then refetched',
      );
    });

    test('pruneCache enforces age, whitelist, and count', () {
      final now = DateTime(2026, 12, 21);
      final cache = <String, dynamic>{
        'expired': {
          'savedAt': now
              .subtract(const Duration(days: 40))
              .millisecondsSinceEpoch,
          'image': {'url': 'https://upload.wikimedia.org/a.jpg'},
        },
        'evil': {
          'savedAt': now.millisecondsSinceEpoch,
          'image': {'url': 'https://evil.example/a.jpg'},
        },
        for (var i = 0; i < 150; i++)
          'm$i': {
            'savedAt': now.millisecondsSinceEpoch - i,
            'image': {'url': 'https://upload.wikimedia.org/$i.jpg'},
          },
      };
      final pruned = WikimediaImageService.pruneCache(cache, now: now);
      expect(pruned.containsKey('expired'), isFalse);
      expect(pruned.containsKey('evil'), isFalse);
      expect(
        pruned.length,
        lessThanOrEqualTo(WikimediaImageService.maxCacheEntries),
      );
    });

    test('bounded concurrency', () async {
      var inFlight = 0;
      var maxInFlight = 0;
      final service = WikimediaImageService(
        useCache: false,
        fetcher: (uri, {headers = const {}, body}) async {
          inFlight++;
          maxInFlight = maxInFlight < inFlight ? inFlight : maxInFlight;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          inFlight--;
          return const {};
        },
      );
      await service.enrich([
        for (var i = 0; i < 12; i++)
          MosqueModel(
            id: 'osm:node/$i',
            name: 'M$i',
            address: '',
            distanceMeters: i * 10,
            lat: 30 + i * 0.001,
            lng: 31,
          ),
      ]);
      expect(maxInFlight, lessThanOrEqualTo(3));
      expect(maxInFlight, greaterThan(1));
    });

    test('image model whitelist on cache read', () {
      expect(
        MosqueImage.tryFromJson({'url': 'https://evil.example/x.jpg'}),
        isNull,
      );
      expect(
        MosqueImage.tryFromJson({'url': 'https://upload.wikimedia.org/x.jpg'}),
        isNotNull,
      );
    });
  });

  group('favorites', () {
    setUp(() async {
      if (Hive.isBoxOpen(FavoriteRepo.boxName)) {
        await Hive.box<Map>(FavoriteRepo.boxName).clear();
      }
    });

    test('phone/website carried through favorite round-trip', () {
      final fav = FavoriteModel.fromMosque(azhar);
      expect(fav.phoneNumber, azhar.phoneNumber);
      expect(fav.website, azhar.website);
      final restored = FavoriteModel.fromJson(fav.toJson());
      expect(restored.phoneNumber, '+201001234567'); // sanitized
      expect(restored.toMosqueModel().website, azhar.website);
      final fromDetails = FavoriteModel.fromJson({
        ...fav.toJson(),
        'website': 'javascript:alert(1)',
        'phoneNumber': '0100#evil',
      });
      expect(fromDetails.website, isNull);
      expect(fromDetails.phoneNumber, isNull);
    });

    test('distance recomputed from current position, nearest first', () async {
      final repo = FavoriteRepo.instance;
      await repo.setFavorite(FavoriteModel.fromMosque(azhar), isFavorite: true);
      await repo.setFavorite(
        FavoriteModel.fromMosque(hussein),
        isFavorite: true,
      );
      final cubit = FavoriteCubit(
        positionLoader: () async => pos(hussein.lat, hussein.lng),
      );
      await cubit.loadFavorites();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final favorites = (cubit.state as FavoriteSuccess).favorites;
      expect(favorites.first.id, hussein.id);
      expect(favorites.first.distanceMeters, lessThan(5));
      expect(favorites.last.distanceMeters, greaterThan(100));
      await cubit.close();
    });

    test('concurrent toggles are serialized (parity)', () async {
      final cubit = FavoriteCubit(positionLoader: () async => null);
      final fav = FavoriteModel.fromMosque(azhar);
      await Future.wait([
        for (var i = 0; i < 10; i++) cubit.toggleFavorite(fav),
      ]);
      expect(await FavoriteRepo.instance.isFavorite(fav.id), isFalse);
      await Future.wait([
        for (var i = 0; i < 3; i++) cubit.toggleFavorite(fav),
      ]);
      expect(await FavoriteRepo.instance.isFavorite(fav.id), isTrue);
      await cubit.close();
    });

    test('corrupt entries are cleaned from storage', () async {
      final box = await Hive.openBox<Map>(FavoriteRepo.boxName);
      await box.put('corrupt', {'name': 42, 'lat': 'x', 'lng': null});
      await box.put('bad-coords', {'name': 'M', 'lat': 999, 'lng': 0});
      await box.put(azhar.id, FavoriteModel.fromMosque(azhar).toJson());
      final favorites = await FavoriteRepo.instance.getFavorites();
      expect(favorites.map((f) => f.id), [azhar.id]);
      expect(box.containsKey('corrupt'), isFalse);
      expect(box.containsKey('bad-coords'), isFalse);
    });
  });

  group('mosque details', () {
    setUp(() async {
      if (Hive.isBoxOpen(FavoriteRepo.boxName)) {
        await Hive.box<Map>(FavoriteRepo.boxName).clear();
      }
    });
    test('preview id mismatch never shows the wrong mosque', () async {
      final cubit = MosqueDetailsCubit(MosqueDetailsRepo());
      await cubit.loadMosqueDetails(hussein.id, preview: azhar);
      expect(cubit.state, isA<MosqueDetailsError>());
      await cubit.loadMosqueDetails(azhar.id, preview: azhar);
      expect(cubit.state, isA<MosqueDetailsSuccess>());
      expect(cubit.mosque!.id, azhar.id);
      await cubit.close();
    });

    test('favorite write failure rolls back optimistic state', () async {
      final cubit = MosqueDetailsCubit(_FailingDetailsRepo());
      await cubit.loadMosqueDetails(azhar.id, preview: azhar);
      expect(cubit.mosque!.isFavorite, isFalse);
      await expectLater(cubit.toggleFavorite(), throwsException);
      expect(
        cubit.mosque!.isFavorite,
        isFalse,
        reason: 'rolled back after failed write',
      );
      await cubit.close();
    });

    testWidgets('widgets: provider ownership, permission actions, list keys', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrapScreenshot(MosqueDetailsScreen(mosqueId: azhar.id, preview: azhar)),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 900)),
      );
      await tester.pump();
      final cubit = tester
          .element(
            find.byType(BlocBuilder<MosqueDetailsCubit, MosqueDetailsState>),
          )
          .read<MosqueDetailsCubit>();
      expect(find.byType(MosqueDetailsScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(cubit.isClosed, isTrue);

      // Permission view actions + manual city.
      var requested = false;
      ManualCity? picked;
      await tester.pumpWidget(
        wrapScreenshot(
          Scaffold(
            body: MosquePermissionView(
              issue: MosquePermissionIssue.denied,
              onRequestPermission: () => requested = true,
              onOpenSettings: () {},
              onCityPicked: (city) => picked = city,
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 900)),
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.my_location_rounded));
      expect(requested, isTrue);
      await tester.tap(find.byIcon(Icons.location_city_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('القاهرة'));
      await tester.pumpAndSettle();
      expect(picked?.nameEn, 'Cairo');

      // List items carry ValueKey(id).
      final searchCubit = MosqueSearchCubit(repo: FakeMosqueRepo());
      await searchCubit.loadMosques(position: pos(30.0444, 31.2357));
      await tester.pumpWidget(
        wrapScreenshot(
          BlocProvider.value(
            value: searchCubit,
            child: const MosqueSearchScreen(),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 900)),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('osm:way/1')), findsOneWidget);
      expect(find.byKey(const ValueKey('osm:node/2')), findsOneWidget);
      await searchCubit.close();
    });
  });
}

class _FailingDetailsRepo extends MosqueDetailsRepo {
  @override
  Future<void> toggleFavorite(MosqueDetailModel mosque) async =>
      throw Exception('hive write failed');
}
