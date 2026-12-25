import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/core/theme/transliteration_font.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RealHttpOverrides extends HttpOverrides {}

const azharImage = MosqueImage(
  url:
      'https://thumb.wikimedia.org/wikipedia/commons/thumb/c/c8/Al-Azhar_Mosque_%288590203917%29.jpg/960px-Al-Azhar_Mosque_%288590203917%29.jpg',
  attribution: 'David Stanley',
  license: 'CC BY 2.0',
);

const screenshotMosques = [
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
    image: azharImage,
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

/// Downloads a real Wikimedia Commons photo so screenshots show the
/// actual result, not the placeholder. Production code loads the
/// same URL from the network via CachedNetworkImage.
Future<ImageProvider?> downloadCommonsImage(String url) async {
  try {
    final client = HttpClient();
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'Masjedy/1.0 (Flutter prayer app; mosque photos)',
    );
    final response = await request.close();
    if (response.statusCode != 200) return null;
    final bytes = await response.fold<BytesBuilder>(
      BytesBuilder(),
      (b, chunk) => b..add(chunk),
    );
    client.close();
    final data = bytes.takeBytes();
    return data.isEmpty ? null : MemoryImage(data);
  } catch (_) {
    return null;
  }
}

/// Real Commons geosearch near a mosque (same API the app uses),
/// returning the first photo found, for screenshot purposes.
Future<ImageProvider?> downloadNearbyCommonsPhoto(
  double lat,
  double lng,
) async {
  try {
    final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'generator': 'geosearch',
      'ggscoord': '$lat|$lng',
      'ggsradius': '300',
      'ggsnamespace': '6',
      'ggslimit': '20',
      'prop': 'imageinfo',
      'iiprop': 'url',
      'iiurlwidth': '800',
    });
    final client = HttpClient();
    final request = await client.getUrl(uri);
    request.headers.set(
      HttpHeaders.userAgentHeader,
      'Masjedy/1.0 (Flutter prayer app; mosque photos)',
    );
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    client.close();
    final pages = (jsonDecode(body)['query'] as Map?)?['pages'];
    if (pages is! Map) return null;
    for (final page in pages.values) {
      final info = (page['imageinfo'] as List?)?.firstOrNull;
      final thumb = (info as Map?)?['thumburl']?.toString();
      if (thumb != null) return downloadCommonsImage(thumb);
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Deterministic fake mosque photo, rendered locally (no network):
/// a fixed gradient + dome/minaret silhouette per [seed]. Pinned
/// for screenshot_mosque_list so the golden cannot flake on
/// Wikimedia availability, throttling, or a changed upstream photo.
/// Used by list, details, and photo-credit screenshots alike.
Future<ImageProvider> pinnedFakePhoto(int seed) async {
  const size = 228.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final palettes = <List<Color>>[
    [const Color(0xFF1E2A4A), const Color(0xFF8B7335)],
    [const Color(0xFF0F1B33), const Color(0xFF2A3A5C)],
  ];
  final colors = palettes[seed % palettes.length];
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, size, size),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(size, size),
        colors,
      ),
  );
  final gold = Paint()..color = const Color(0xFFD4AF52);
  // Dome + finial + minaret silhouette, fixed geometry.
  canvas.drawArc(
    const Rect.fromLTWH(54, 84, 120, 120),
    3.14159,
    3.14159,
    true,
    gold,
  );
  canvas.drawRect(const Rect.fromLTWH(44, 144, 140, 84), gold);
  canvas.drawRect(const Rect.fromLTWH(111, 40, 6, 48), gold);
  canvas.drawCircle(const Offset(114, 36), 8, gold);
  canvas.drawRect(const Rect.fromLTWH(184, 64, 14, 164), gold);
  canvas.drawCircle(const Offset(191, 56), 12, gold);
  final image = await recorder.endRecording().toImage(
    size.toInt(),
    size.toInt(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return MemoryImage(bytes!.buffer.asUint8List());
}

Future<void> setUpScreenshotHarness() async {
  HttpOverrides.global = RealHttpOverrides();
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
  await loadTransliterationFont();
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
}

Widget wrapScreenshot(Widget child, {Locale locale = const Locale('ar')}) {
  // UniqueKey forces a fresh EasyLocalization state per wrap:
  // otherwise startLocale is ignored after the first test in a
  // file and later tests render in the previous test's locale
  // (or blank while translations reload).
  return KeyedSubtree(
    key: UniqueKey(),
    child: EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('ar')],
      path: 'assets/translations',
      fallbackLocale: const Locale('ar'),
      startLocale: locale,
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
    ),
  );
}

Future<void> captureScreenshot(
  WidgetTester tester,
  Widget child,
  String golden,
) async {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(wrapScreenshot(child));
  // Let real image decoding finish, then render several frames.
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
}
