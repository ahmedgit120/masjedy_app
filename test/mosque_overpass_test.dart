import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/utils/directions_launcher.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/repo/mosque_search_repo.dart';
import 'package:mosques_app/features/mosque_search/repo/wikimedia_image_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> element({
  required String type,
  required int id,
  double? lat,
  double? lng,
  Map<String, dynamic>? center,
  required Map<String, dynamic> tags,
}) => {
  'type': type,
  'id': id,
  'lat': ?lat,
  'lon': ?lng,
  'center': ?center,
  'tags': tags,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Overpass parsing', () {
    test('parses node/way/relation, prefers Arabic name, sorts nearest', () {
      final mosques = MosqueSearchRepo.parseOverpassResponse(
        {
          'elements': [
            element(
              type: 'way',
              id: 2,
              center: {'lat': 30.0500, 'lon': 31.2400},
              tags: {
                'name': 'Far Mosque',
                'name:ar': 'مسجد بعيد',
                'building': 'mosque',
                'addr:city': 'Cairo',
                'wheelchair': 'yes',
              },
            ),
            element(
              type: 'node',
              id: 1,
              lat: 30.0445,
              lng: 31.2358,
              tags: {
                'name': 'Near Mosque',
                'amenity': 'place_of_worship',
                'religion': 'muslim',
                'opening_hours': '24/7',
              },
            ),
            element(
              type: 'relation',
              id: 3,
              center: {'lat': 30.0460, 'lon': 31.2370},
              tags: {'name:en': 'Relation Mosque'},
            ),
            // No coordinates: skipped, never crashes.
            element(type: 'node', id: 4, tags: {'name': 'Broken'}),
          ],
        },
        userLat: 30.0444,
        userLng: 31.2357,
      );
      expect(mosques.length, 3);
      expect(mosques.first.id, 'osm:node/1');
      expect(mosques[1].id, 'osm:relation/3');
      expect(mosques.last.name, 'مسجد بعيد');
      expect(mosques.last.address, contains('Cairo'));
      expect(mosques.last.amenities, contains('amenity_accessible'));
      expect(mosques.first.openingHours, '24/7');
      expect(mosques.first.bearingDegrees, inInclusiveRange(0, 360));
    });

    test('de-duplicates same mosque mapped as node and way', () {
      final mosques = MosqueSearchRepo.parseOverpassResponse(
        {
          'elements': [
            element(
              type: 'node',
              id: 1,
              lat: 30.04450,
              lng: 31.23580,
              tags: {'name:ar': 'مسجد النور'},
            ),
            element(
              type: 'way',
              id: 2,
              center: {'lat': 30.04455, 'lon': 31.23585},
              tags: {'name:ar': 'مسجد النور'},
            ),
            element(
              type: 'node',
              id: 3,
              lat: 30.04550,
              lng: 31.23680,
              tags: {'name:ar': 'مسجد آخر'},
            ),
          ],
        },
        userLat: 30.0444,
        userLng: 31.2357,
      );
      expect(mosques.length, 2);
    });

    test('empty and malformed responses are safe', () {
      expect(
        MosqueSearchRepo.parseOverpassResponse(
          const {},
          userLat: 0,
          userLng: 0,
        ),
        isEmpty,
      );
      expect(
        MosqueSearchRepo.parseOverpassResponse(
          const {'elements': []},
          userLat: 0,
          userLng: 0,
        ),
        isEmpty,
      );
    });

    test('query rounds coordinates and covers worship + buildings', () {
      final q = MosqueSearchRepo.buildQuery(
        lat: 30.044419,
        lng: 31.235712,
        radiusMeters: 3000,
      );
      expect(q, contains('around:3000,30.044,31.236'));
      expect(q, isNot(contains('30.044419')));
      expect(q, contains('"amenity"="place_of_worship"'));
      expect(q, contains('"religion"="muslim"'));
      expect(q, contains('"building"="mosque"'));
      expect(q, contains('out center tags'));
    });
  });

  group('Overpass fetching', () {
    test('widens radius until enough results', () async {
      final radii = <int>[];
      final repo = MosqueSearchRepo(
        fetcher: (uri, {headers = const {}, body}) async {
          final decoded = Uri.decodeQueryComponent(body ?? '');
          final radius = int.parse(
            RegExp(r'around:(\d+)').firstMatch(decoded)![1]!,
          );
          radii.add(radius);
          expect(headers['User-Agent'], contains('Masjedy'));
          if (radius < 5000) {
            return {
              'elements': [
                element(
                  type: 'node',
                  id: 1,
                  lat: 30.0445,
                  lng: 31.2358,
                  tags: {'name:ar': 'مسجد واحد'},
                ),
              ],
            };
          }
          return {
            'elements': [
              for (var i = 0; i < 12; i++)
                element(
                  type: 'node',
                  id: 100 + i,
                  lat: 30.0445 + i * 0.001,
                  lng: 31.2358,
                  tags: {'name:ar': 'مسجد $i'},
                ),
            ],
          };
        },
        imageService: WikimediaImageService(
          fetcher: (uri, {headers = const {}, body}) async => const {},
          useCache: false,
        ),
      );
      final mosques = await repo.fetchNearbyMosques(lat: 30.0444, lng: 31.2357);
      expect(radii, [1000, 3000, 5000]);
      expect(mosques.length, 12);
    });

    test('falls back to the next Overpass instance on failure', () async {
      final hosts = <String>[];
      final repo = MosqueSearchRepo(
        fetcher: (uri, {headers = const {}, body}) async {
          hosts.add(uri.host);
          if (hosts.length == 1) throw Exception('instance down');
          return {
            'elements': [
              for (var i = 0; i < 12; i++)
                element(
                  type: 'node',
                  id: 200 + i,
                  lat: 30.0445 + i * 0.001,
                  lng: 31.2358,
                  tags: {'name:ar': 'مسجد $i'},
                ),
            ],
          };
        },
        imageService: WikimediaImageService(
          fetcher: (uri, {headers = const {}, body}) async => const {},
          useCache: false,
        ),
      );
      final mosques = await repo.fetchNearbyMosques(lat: 30.0444, lng: 31.2357);
      expect(hosts.length, 2);
      expect(mosques.length, 12);
    });

    test('all instances failing throws (caller keeps cache)', () async {
      final repo = MosqueSearchRepo(
        fetcher: (uri, {headers = const {}, body}) async =>
            throw Exception('offline'),
        imageService: WikimediaImageService(
          fetcher: (uri, {headers = const {}, body}) async => const {},
          useCache: false,
        ),
      );
      expect(
        () => repo.fetchNearbyMosques(lat: 30.0444, lng: 31.2357),
        throwsException,
      );
    });
  });

  group('cache', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test(
      'valid for same place and day, invalid after travel or expiry',
      () async {
        final repo = MosqueSearchRepo(
          fetcher: (uri, {headers = const {}, body}) async => const {},
          imageService: WikimediaImageService(
            fetcher: (uri, {headers = const {}, body}) async => const {},
            useCache: false,
          ),
        );
        final now = DateTime(2026, 12, 21, 12);
        await repo.saveCache(
          lat: 30.0444,
          lng: 31.2357,
          now: now,
          mosques: const [
            MosqueModel(
              id: 'osm:node/1',
              name: 'مسجد النور',
              address: 'Cairo',
              distanceMeters: 10,
              lat: 30.0445,
              lng: 31.2358,
            ),
          ],
        );
        final hit = await repo.loadCache(
          lat: 30.0450,
          lng: 31.2360,
          now: now.add(const Duration(hours: 2)),
        );
        expect(hit, isNotNull);
        expect(hit!.single.name, 'مسجد النور');
        expect(
          await repo.loadCache(lat: 25.2048, lng: 55.2708, now: now),
          isNull,
          reason: 'travelled to Dubai: cache must not apply',
        );
        expect(
          await repo.loadCache(
            lat: 30.0444,
            lng: 31.2357,
            now: now.add(const Duration(days: 2)),
          ),
          isNull,
          reason: 'expired cache',
        );
      },
    );
  });

  group('Wikimedia enrichment', () {
    const mosque = MosqueModel(
      id: 'osm:node/1',
      name: 'مسجد النور',
      arabicName: 'مسجد النور',
      address: 'Cairo',
      distanceMeters: 10,
      lat: 30.0445,
      lng: 31.2358,
    );

    Map<String, dynamic> commonsJson({
      required String title,
      required double lat,
      required double lng,
    }) => {
      'query': {
        'pages': {
          '1': {
            'title': title,
            'coordinates': [
              {'lat': lat, 'lon': lng},
            ],
            'imageinfo': [
              {
                'thumburl': 'https://upload.wikimedia.org/thumb.jpg',
                'url': 'https://upload.wikimedia.org/full.jpg',
                'descriptionurl':
                    'https://commons.wikimedia.org/wiki/File:X.jpg',
                'extmetadata': {
                  'Artist': {'value': '<a href="#">Jane Doe</a>'},
                  'LicenseShortName': {'value': 'CC BY-SA 4.0'},
                },
              },
            ],
          },
        },
      },
    };

    test('matches by name + distance and carries attribution', () async {
      final service = WikimediaImageService(
        useCache: false,
        fetcher: (uri, {headers = const {}, body}) async => commonsJson(
          title: 'File:مسجد النور القاهرة.jpg',
          lat: 30.0455,
          lng: 31.2368,
        ),
      );
      final enriched = await service.enrich([mosque]);
      expect(enriched.single.image, isNotNull);
      expect(enriched.single.image!.attribution, 'Jane Doe');
      expect(enriched.single.image!.license, 'CC BY-SA 4.0');
      expect(enriched.single.image!.creditLabel, contains('Wikimedia'));
    });

    test('no match and fetch failure keep the mosque untouched', () async {
      final noMatch = WikimediaImageService(
        useCache: false,
        fetcher: (uri, {headers = const {}, body}) async => commonsJson(
          title: 'File:Random street.jpg',
          lat: 30.0465,
          lng: 31.2378,
        ),
      );
      expect((await noMatch.enrich([mosque])).single.image, isNull);

      final failing = WikimediaImageService(
        useCache: false,
        fetcher: (uri, {headers = const {}, body}) async =>
            throw Exception('commons down'),
      );
      final result = await failing.enrich([mosque]);
      expect(result.single.id, mosque.id);
      expect(result.single.image, isNull);
    });
  });

  group('favorites migration', () {
    test('legacy Places favorite keeps name/coords, drops photo ref', () {
      final favorite = FavoriteModel.fromJson({
        'id': 'ChIJlegacyPlaceId',
        'name': 'مسجد النور',
        'address': 'Cairo',
        'distanceMeters': 120.0,
        'isOpen': true,
        'statusLabel': 'open',
        'amenities': ['amenity_parking'],
        'lat': 30.0445,
        'lng': 31.2358,
        'photoReference': 'SECRET_REFERENCE',
      });
      expect(favorite.id, startsWith('legacy:'));
      expect(favorite.name, 'مسجد النور');
      expect(favorite.image, isNull);
      expect(favorite.toJson().containsKey('photoReference'), isFalse);
      // Recognised as the same physical mosque from OSM.
      expect(
        favorite.matches(
          otherId: 'osm:node/99',
          otherLat: 30.04455,
          otherLng: 31.23585,
          otherName: 'مسجد النور',
        ),
        isTrue,
      );
    });
  });

  group('directions deep links', () {
    test('Google Maps web link uses coordinates, no key', () {
      final uri = DirectionsLauncher.googleMapsWebUri(
        latitude: 30.0445,
        longitude: 31.2358,
        name: 'مسجد النور',
      );
      expect(uri.host, 'www.google.com');
      expect(uri.queryParameters['api'], '1');
      expect(uri.queryParameters['destination'], contains('30.0445,31.2358'));
      expect(uri.toString(), isNot(contains('key=')));
    });

    test('falls back native -> web -> geo', () async {
      final tried = <String>[];
      final ok = await DirectionsLauncher.open(
        latitude: 30.0445,
        longitude: 31.2358,
        name: 'Mosque',
        platform: TargetPlatform.android,
        launcher: (uri) async {
          tried.add(uri.scheme);
          return uri.scheme == 'geo';
        },
      );
      expect(ok, isTrue);
      expect(tried, ['google.navigation', 'https', 'geo']);
    });
  });

  test('image credit label includes licence', () {
    const image = MosqueImage(
      url: 'https://example.org/x.jpg',
      attribution: 'Jane',
      license: 'CC BY 4.0',
    );
    expect(image.creditLabel, 'Jane · CC BY 4.0 · Wikimedia Commons');
  });

  group('photo credit visibility', () {
    test('CC BY requires attribution, PD/CC0 do not', () {
      expect(
        const MosqueImage(
          url: 'u',
          attribution: 'A',
          license: 'CC BY 2.0',
        ).requiresAttribution,
        isTrue,
      );
      expect(
        const MosqueImage(
          url: 'u',
          license: 'CC BY-SA 4.0',
        ).requiresAttribution,
        isTrue,
      );
      expect(
        const MosqueImage(
          url: 'u',
          license: 'Public domain',
        ).requiresAttribution,
        isFalse,
      );
      expect(
        const MosqueImage(url: 'u', license: 'CC0').requiresAttribution,
        isFalse,
      );
    });
  });

  group('unified details data', () {
    test('address completed from addr tags', () {
      final m = MosqueModel.fromOverpassElement(
        element(
          type: 'node',
          id: 9,
          lat: 30.0,
          lng: 31.0,
          tags: {
            'name': 'مسجد',
            'addr:street': 'شارع التحرير',
            'addr:housenumber': '12',
            'addr:district': 'الدقي',
            'addr:city': 'الجيزة',
          },
        ),
        userLat: 30.0,
        userLng: 31.0,
      );
      expect(m!.address, 'شارع التحرير 12, الدقي, الجيزة');
    });

    test('location label never exposes raw coordinates', () {
      const d = MosqueDetailModel(
        id: 'x',
        name: 'مسجد',
        address: '',
        latitude: 30.04,
        longitude: 31.26,
      );
      // Empty label: the UI shows a readable "location on the map"
      // fallback instead of lat/long.
      expect(d.locationLabel, isEmpty);
      expect(d.locationLabel, isNot(contains('30.04')));
      expect(d.locationLabel, isNot(contains('31.26')));
    });
  });
}
