import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_about_card.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_action_buttons.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_hero_section.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_info_section.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ImageProvider? azharPhoto;

  setUpAll(() async {
    await setUpScreenshotHarness();
    azharPhoto = await pinnedFakePhoto(0);
  });

  testWidgets('photo credit is hidden with 98% transparent icon', (
    tester,
  ) async {
    const detail = MosqueDetailModel(
      id: 'osm:way/1',
      name: 'الجامع الأزهر',
      address: 'شارع الأزهر، القاهرة',
      distanceKm: 0.45,
      bearingDegrees: 60,
      latitude: 30.0459,
      longitude: 31.2627,
      isFavorite: true,
      image: azharImage,
      openingHours: '24/7',
      amenities: ['amenity_accessible'],
    );
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        Scaffold(
          backgroundColor: AppColor.surfaceDim,
          body: CustomScrollView(
            slivers: [
              MosqueHeroSection(
                mosque: detail,
                isFavorite: detail.isFavorite,
                onFavoriteToggle: () {},
                imageProvider: azharPhoto,
              ),
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    MosqueInfoSection(mosque: detail),
                    const SizedBox(height: 20),
                    MosqueActionButtons(mosque: detail),
                    const SizedBox(height: 16),
                    MosqueAboutCard(address: detail.locationLabel),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('David Stanley'), findsNothing);
    expect(find.textContaining('CC BY 2.0'), findsNothing);
    expect(find.textContaining('Wikimedia Commons'), findsNothing);
    final opacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.byIcon(Icons.info_outline_rounded),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, 0.02);
    expect(
      find.ancestor(
        of: find.byIcon(Icons.info_outline_rounded),
        matching: find.byType(IgnorePointer),
      ),
      findsWidgets,
    );
  });
}
