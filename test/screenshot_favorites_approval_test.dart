import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/favorite/models/favorite_model.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_cubit.dart';
import 'package:mosques_app/features/favorite/viewmodels/favorite_states.dart';
import 'package:mosques_app/features/favorite/views/favorite_screen.dart';

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02 approval sequence: Favorites, dark + light,
// real Wikimedia photos where available. Each capture must run
// in its own invocation (second capture in one run renders
// transparent in this harness).
class _FakeFavoriteCubit extends FavoriteCubit {
  _FakeFavoriteCubit(List<FavoriteModel> favorites)
    : super(positionLoader: () async => null) {
    emit(FavoriteSuccess(favorites));
  }
}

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

  Future<void> shot(WidgetTester tester, {required bool dark}) async {
    AppColor.isDark = dark;
    addTearDown(() => AppColor.isDark = true);
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final favorites = screenshotMosques.map(FavoriteModel.fromMosque).toList();
    await tester.pumpWidget(
      wrapScreenshot(
        BlocProvider<FavoriteCubit>(
          create: (_) => _FakeFavoriteCubit(favorites),
          child: FavoriteScreen(
            imageProviderFor: (f) => switch (f.id) {
              'osm:way/1' => azharPhoto,
              'osm:node/2' => husseinPhoto,
              _ => null,
            },
          ),
        ),
        themeBuilder: () => dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('المفضلة'), findsOneWidget);
    expect(find.text('الجامع الأزهر'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(
        dark
            ? 'goldens/masjedy-favorites-dark.png'
            : 'goldens/masjedy-favorites-light.png',
      ),
    );
  }

  testWidgets('favorites dark approval', (tester) async {
    await shot(tester, dark: true);
  });
  testWidgets('favorites light approval', (tester) async {
    await shot(tester, dark: false);
  });
}
