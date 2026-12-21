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
    azharPhoto = await downloadCommonsImage(azharImage.url);
  });

  testWidgets('mosque details screenshot with real photo', (tester) async {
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
    await captureScreenshot(
      tester,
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
      'goldens/masjedy-mosque-details.png',
    );
  });
}
