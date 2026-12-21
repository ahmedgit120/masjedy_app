import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/features/mosque_search/views/widgets/mosque_list.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ImageProvider? azharPhoto;
  ImageProvider? husseinPhoto;

  setUpAll(() async {
    await setUpScreenshotHarness();
    azharPhoto = await downloadCommonsImage(azharImage.url);
    husseinPhoto = await downloadNearbyCommonsPhoto(30.0478, 31.2630);
  });

  testWidgets('mosque list screenshot with real photos', (tester) async {
    await captureScreenshot(
      tester,
      Scaffold(
        backgroundColor: AppColor.surfaceDim,
        body: SafeArea(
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
      ),
      'goldens/masjedy-mosque-list.png',
    );
  });
}
