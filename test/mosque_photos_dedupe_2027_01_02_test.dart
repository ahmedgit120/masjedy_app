import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_hero_section.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/repo/wikimedia_image_service.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OSM photo tags', () {
    MosqueModel parse(Map<String, dynamic> tags) =>
        MosqueModel.fromOverpassElement(
          {'type': 'node', 'id': 1, 'lat': 29.37, 'lon': 47.97, 'tags': tags},
          userLat: 29.37,
          userLng: 47.97,
        )!;

    test('wikimedia_commons File tag is kept, category dropped', () {
      expect(
        parse({
          'name': 'مسجد',
          'wikimedia_commons': 'File:Grand Mosque Kuwait.jpg',
        }).commonsFile,
        'Grand Mosque Kuwait.jpg',
      );
      expect(
        parse({
          'name': 'مسجد',
          'wikimedia_commons': 'Category:Mosques in Kuwait',
        }).commonsFile,
        isNull,
      );
    });

    test('image tag only loads whitelisted Wikimedia host', () {
      expect(
        parse({
          'name': 'مسجد',
          'image': 'https://upload.wikimedia.org/a/b.jpg',
        }).imageUrl,
        'https://upload.wikimedia.org/a/b.jpg',
      );
      expect(
        parse({'name': 'مسجد', 'image': 'https://evil.example/x.jpg'}).image,
        isNull,
      );
    });

    test('exact Commons file parses without coordinates', () {
      final image = WikimediaImageService.parseExactFile({
        'query': {
          'pages': {
            '1': {
              'imageinfo': [
                {
                  'thumburl': 'https://upload.wikimedia.org/thumb/x.jpg',
                  'thumbwidth': 800,
                  'thumbheight': 600,
                  'descriptionurl':
                      'https://commons.wikimedia.org/wiki/File:X.jpg',
                  'extmetadata': {
                    'Artist': {'value': 'Someone'},
                    'LicenseShortName': {'value': 'CC BY 4.0'},
                  },
                },
              ],
            },
          },
        },
      });
      expect(image?.url, 'https://upload.wikimedia.org/thumb/x.jpg');
      expect(image?.attribution, 'Someone');
    });
  });

  group('hero name de-duplication', () {
    setUpAll(setUpScreenshotHarness);

    Future<void> pumpHero(WidgetTester tester, MosqueDetailModel m) async {
      tester.view.physicalSize = const Size(780, 1688);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        wrapScreenshot(
          Scaffold(
            key: ValueKey(m.id),
            body: CustomScrollView(
              slivers: [
                MosqueHeroSection(
                  mosque: m,
                  isFavorite: false,
                  onFavoriteToggle: () {},
                ),
              ],
            ),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('identical arabicName is not shown twice', (tester) async {
      await pumpHero(
        tester,
        const MosqueDetailModel(
          id: 'osm:node/1',
          name: 'الجامع الأزهر',
          arabicName: 'الجامع الازهر',
          address: 'الجامع الأزهر',
          latitude: 30.04,
          longitude: 31.26,
        ),
      );
      expect(find.text('الجامع الأزهر'), findsOneWidget);
      expect(find.text('الجامع الازهر'), findsNothing);
    });
  });
}
