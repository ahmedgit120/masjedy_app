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

  setUpAll(setUpScreenshotHarness);

  testWidgets('mosque details screenshot without photo', (tester) async {
    const detail = MosqueDetailModel(
      id: 'osm:node/3',
      name: 'مسجد الحي الصغير',
      address: '',
      distanceKm: 1.5,
      bearingDegrees: 180,
      latitude: 30.0400,
      longitude: 31.2600,
      isFavorite: false,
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
      'goldens/masjedy-mosque-details-no-photo.png',
    );
  });
}
