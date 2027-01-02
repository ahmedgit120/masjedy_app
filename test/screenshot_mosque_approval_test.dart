import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_about_card.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_action_buttons.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_hero_section.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_info_section.dart';
import 'package:mosques_app/features/mosque_search/views/widgets/mosque_list.dart';
import 'package:mosques_app/features/mosque_search/views/widgets/mosque_screen_header.dart';
import 'package:mosques_app/features/mosque_search/views/widgets/mosque_search_bar.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02 approval sequence: mosque search + details,
// real Wikimedia photos, name shown once, dark + light.
// Each capture must run in its own invocation (second capture in
// one run renders transparent in this harness).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ImageProvider? azharPhoto;
  ImageProvider? husseinPhoto;

  setUpAll(() async {
    await setUpScreenshotHarness();
    azharPhoto =
        await downloadCommonsImage(azharImage.url) ?? await pinnedFakePhoto(0);
    husseinPhoto =
        await downloadNearbyCommonsPhoto(30.0478, 31.2630) ??
        await pinnedFakePhoto(1);
  });

  Future<void> shot(
    WidgetTester tester, {
    required bool dark,
    required Widget Function() child,
    required String file,
  }) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        child(),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(file));
  }

  Widget searchScreen() => Scaffold(
    backgroundColor: AppColor.surfaceDim,
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 20),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: const MosqueScreenHeader(),
          ),
          SizedBox(height: 16),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: MosqueSearchBar(onChanged: (_) {}),
          ),
          SizedBox(height: 20),
          Expanded(
            child: MosqueList(
              mosques: screenshotMosques,
              onMosqueTap: (_) {},
              onRefresh: () {},
              imageProviderFor: (m) => switch (m.id) {
                'osm:way/1' => azharPhoto,
                'osm:node/2' => husseinPhoto,
                _ => null,
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget detailsScreen() {
    const detail = MosqueDetailModel(
      id: 'osm:way/1',
      name: 'الجامع الأزهر',
      arabicName: 'الجامع الأزهر',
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
    return Scaffold(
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
    );
  }

  testWidgets('mosque search dark approval', (tester) async {
    await shot(
      tester,
      dark: true,
      child: searchScreen,
      file: 'goldens/masjedy-mosque-search-dark.png',
    );
  });
  testWidgets('mosque search light approval', (tester) async {
    await shot(
      tester,
      dark: false,
      child: searchScreen,
      file: 'goldens/masjedy-mosque-search-light.png',
    );
  });
  testWidgets('mosque details dark approval', (tester) async {
    await shot(
      tester,
      dark: true,
      child: detailsScreen,
      file: 'goldens/masjedy-mosque-details-dark.png',
    );
  });
  testWidgets('mosque details light approval', (tester) async {
    await shot(
      tester,
      dark: false,
      child: detailsScreen,
      file: 'goldens/masjedy-mosque-details-light.png',
    );
  });
}
