import 'dart:io';
import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/mosque_details/models/mosque_detail_model.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_about_card.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_action_buttons.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_hero_section.dart';
import 'package:mosques_app/features/mosque_details/views/widgets/mosque_info_section.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/views/widgets/mosque_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

const _image = MosqueImage(
  url:
      'https://thumb.wikimedia.org/wikipedia/commons/thumb/c/c8/Al-Azhar_Mosque_%288590203917%29.jpg/960px-Al-Azhar_Mosque_%288590203917%29.jpg',
  attribution: 'David Stanley',
  license: 'CC BY 2.0',
);

const _mosques = [
  MosqueModel(
    id: 'osm:way/1',
    name: 'الجامع الأزهر',
    address: 'شارع الأزهر، القاهرة',
    distanceMeters: 450,
    bearingDegrees: 60,
    lat: 30.0459,
    lng: 31.2627,
    openingHours: '24/7',
    amenities: ['amenity_accessible'],
    image: _image,
  ),
  MosqueModel(
    id: 'osm:node/2',
    name: 'مسجد الحسين',
    address: 'ميدان الحسين، القاهرة',
    distanceMeters: 900,
    bearingDegrees: 45,
    lat: 30.0478,
    lng: 31.2630,
    amenities: ['amenity_parking'],
  ),
  MosqueModel(
    id: 'osm:node/3',
    name: 'مسجد الحي الصغير',
    address: '',
    distanceMeters: 1500,
    bearingDegrees: 180,
    lat: 30.0400,
    lng: 31.2600,
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    HttpOverrides.global = _RealHttpOverrides();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '/tmp',
    );
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final loader = FontLoader('IBMPlexSansArabic')
        ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-$w.ttf'));
      await loader.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.view(
            File(
              '/home/hatch/workspace/tools/flutter/bin/cache/artifacts/'
              'material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytesSync().buffer,
          ),
        ),
      );
    await icons.load();
  });

  Widget wrap(Widget child) {
    return EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('ar')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar'),
      startLocale: const Locale('ar'),
      child: Builder(
        builder: (context) => ScreenUtilInit(
          designSize: const Size(390, 911),
          minTextAdapt: true,
          splitScreenMode: true,
          builder: (context, _) => MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkTheme,
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: child,
          ),
        ),
      ),
    );
  }

  Future<void> capture(
    WidgetTester tester,
    Widget child,
    String golden,
  ) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(child));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 4)),
    );
    await tester.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
  }

  testWidgets('mosque details screenshot with photo', (tester) async {
    const detail = MosqueDetailModel(
      id: 'osm:way/1',
      name: 'الجامع الأزهر',
      address: 'شارع الأزهر، القاهرة',
      distanceKm: 0.45,
      bearingDegrees: 60,
      latitude: 30.0459,
      longitude: 31.2627,
      isFavorite: true,
      image: _image,
      openingHours: '24/7',
      amenities: ['amenity_accessible'],
    );
    await capture(
      tester,
      Scaffold(
        backgroundColor: AppColor.surfaceDim,
        body: CustomScrollView(
          slivers: [
            MosqueHeroSection(mosque: detail, isFavorite: detail.isFavorite, onFavoriteToggle: () {}),
            SliverToBoxAdapter(
              child: Column(
                children: [
              MosqueInfoSection(mosque: detail),
              SizedBox(height: 16),
              const MosqueAboutCard(address: 'شارع الأزهر، القاهرة'),
              SizedBox(height: 16),
                  MosqueActionButtons(mosque: detail),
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
