import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/bottom_nav/viewmodels/bottom_nav_cubit.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/view/widgets/error_view.dart';
import 'package:mosques_app/features/home/view/widgets/loaded_view.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_image.dart';
import 'package:mosques_app/features/mosque_search/models/mosque_model.dart';
import 'package:mosques_app/features/mosque_search/repo/wikimedia_image_service.dart';
import 'package:mosques_app/features/worship/views/worship_screen.dart';
import 'package:mosques_app/features/worship/worship_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Slice C UI highs (2027-01-02): Home More -> More tab, recorded
// refresh on tab return, worship future guard + today qada ask,
// mosque photo dedupe, switch thumb contrast, no technical error
// details for the user.
double _contrast(Color a, Color b) {
  double lum(Color c) {
    double ch(double v) => v <= 0.03928
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  final hi = math.max(lum(a), lum(b));
  final lo = math.min(lum(a), lum(b));
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });
  tearDown(() => AppColor.isDark = true);

  testWidgets('switch thumb contrasts track in both themes', (tester) async {
    late ThemeData light;
    late ThemeData dark;
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (context, _) {
          light = AppTheme.lightTheme;
          dark = AppTheme.darkTheme;
          return const SizedBox.shrink();
        },
      ),
    );
    for (final theme in [light, dark]) {
      final sw = theme.switchTheme;
      for (final states in [
        <WidgetState>{},
        {WidgetState.selected},
      ]) {
        final thumb = sw.thumbColor!.resolve(states)!;
        final track = sw.trackColor!.resolve(states)!;
        expect(_contrast(thumb, track), greaterThanOrEqualTo(4.5));
      }
    }
  });

  // One sequential widget test: EasyLocalization in this harness
  // only settles reliably for the first pumped tree per file.
  testWidgets('error detail, worship guard, home More + refresh', (
    tester,
  ) async {
    AppColor.isDark = false;
    await tester.pumpWidget(
      wrapScreenshot(
        Scaffold(
          backgroundColor: AppColor.surfaceDim,
          body: ErrorView(
            message: 'DioException [connection timeout]: secret-host',
            statusCode: 503,
            onRetry: () {},
          ),
        ),
        locale: const Locale('en'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('DioException'), findsNothing);
    expect(find.textContaining('503'), findsNothing);
    expect(find.textContaining('secret-host'), findsNothing);
    // Title is onSurface, not white-on-cream.
    final title = tester.widget<Text>(find.text('Failed to Load Prayer Times'));
    expect(title.style!.color, AppColor.onSurface);

    // Worship: future prayer refused, today asks kind.
    SharedPreferences.setMockInitialValues({'locale': 'ar'});
    await (await SharedPreferences.getInstance()).reload();
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      KeyedSubtree(
        key: UniqueKey(),
        child: wrapScreenshot(
          WorshipScreen(
            now: DateTime(2027, 1, 2, 15, 30),
            todayPrayerTimes: const {
              'fajr': '05:17',
              'dhuhr': '11:52',
              'asr': '14:47',
              'maghrib': '17:01',
              'isha': '18:24',
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Isha has not come yet: refused with a message, not ticked.
    await tester.ensureVisible(find.text('العشاء'));
    await tester.tap(find.text('العشاء'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('لسه ما جاش وقت الصلاة دي'), findsOneWidget);
    expect(find.byKey(const ValueKey('worship-kind-qada')), findsNothing);
    // Asr already came today: asks on-time vs qada (today included).
    await tester.ensureVisible(find.text('العصر'));
    await tester.tap(find.text('العصر'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('worship-kind-qada')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('worship-kind-qada')));
    await tester.pumpAndSettle();
    final kinds = await WorshipStore.loadKinds();
    expect(kinds['2027-01-02']?['asr'], PrayerRecordKind.qada);
    expect(kinds['2027-01-02']?['isha'], isNull);

    // Home: More switches tab; recorded refreshes on return.
    await (await SharedPreferences.getInstance()).setString('locale', 'ar');
    final nav = BottomNavCubit();
    final times = AladhanPrayerTimesModel(
      fajr: '05:17',
      sunrise: '06:42',
      dhuhr: '11:52',
      asr: '14:47',
      maghrib: '17:01',
      isha: '18:24',
      latitude: 29.3759,
      longitude: 47.9774,
      date: DateTime(2027, 1, 2),
      countryCode: 'KW',
      methodName: 'Kuwait',
      methodId: 'kuwait',
      settingsKey: '',
      ianaTimezone: 'Asia/Kuwait',
      source: 'local',
    );
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      wrapScreenshot(
        MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => TimeFormatCubit()..init()),
            BlocProvider.value(value: nav),
          ],
          child: Scaffold(
            body: LoadedView(
              prayerTimes: times,
              prayers: times.toHousePrayerModels('العصر'),
              nowOverride: DateTime(2027, 1, 2, 15, 30),
            ),
          ),
        ),
        locale: const Locale('ar'),
      ),
    );
    // LoadedView ticks every second: pumpAndSettle never settles.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('مسجدي').evaluate().isNotEmpty) break;
    }
    expect(find.text('قضاء'), findsNothing);
    // Record elsewhere, leave and return to Home tab: tick appears.
    await WorshipStore.recordPrayer(
      'asr',
      PrayerRecordKind.qada,
      day: DateTime(2027, 1, 2),
    );
    nav.changeTab(2);
    await tester.pump(const Duration(milliseconds: 100));
    nav.changeTab(0);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('قضاء').evaluate().isNotEmpty) break;
    }
    expect(find.text('قضاء'), findsWidgets);
    // Quick-action More switches tab instead of pushing a page.
    await tester.tap(find.text('المزيد'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(nav.currentIndex, 4);
  });

  group('mosque photo dedupe', () {
    MosqueModel mosque(String id, double lat, {MosqueImage? image}) =>
        MosqueModel(
          id: id,
          name: 'Grand Mosque $id',
          address: '',
          distanceMeters: 100,
          lat: lat,
          lng: 47.97,
          image: image,
        );

    Map<String, dynamic> geosearch() => {
      'query': {
        'pages': {
          '1': {
            'title': 'File:Grand Mosque A.jpg',
            'imageinfo': [
              {
                'thumburl':
                    'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Grand.jpg/800px-Grand.jpg',
                'thumbwidth': 800,
                'thumbheight': 600,
              },
            ],
            'coordinates': [
              {'lat': 29.3701, 'lon': 47.97},
            ],
          },
          '2': {
            'title': 'File:Grand Mosque B.jpg',
            'imageinfo': [
              {
                'thumburl':
                    'https://upload.wikimedia.org/wikipedia/commons/thumb/c/cd/Other.jpg/800px-Other.jpg',
                'thumbwidth': 800,
                'thumbheight': 600,
              },
            ],
            'coordinates': [
              {'lat': 29.3702, 'lon': 47.97},
            ],
          },
        },
      },
    };

    test('photoKey normalises thumbnail width', () {
      expect(
        WikimediaImageService.photoKey(
          'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Grand.jpg/800px-Grand.jpg',
        ),
        WikimediaImageService.photoKey(
          'https://upload.wikimedia.org/wikipedia/commons/a/ab/Grand.jpg',
        ),
      );
    });

    test('same candidate never attached to two mosques', () async {
      final service = WikimediaImageService(
        useCache: false,
        fetcher: (uri, {headers = const {}, body}) async => geosearch(),
      );
      final out = await service.enrich([
        mosque('osm:node/1', 29.37),
        mosque('osm:node/2', 29.3701),
      ]);
      final urls = out.map((m) => m.imageUrl).whereType<String>().toList();
      expect(urls.toSet().length, urls.length, reason: 'no duplicate photo');
      expect(urls.length, 2, reason: 'second mosque gets next-best photo');
    });

    test('pre-existing duplicate photo cleared from later mosque', () async {
      const img = MosqueImage(
        url: 'https://upload.wikimedia.org/a/ab/Grand.jpg',
      );
      final service = WikimediaImageService(
        useCache: false,
        fetcher: (uri, {headers = const {}, body}) async => geosearch(),
      );
      final out = await service.enrich([
        mosque('osm:node/1', 29.37, image: img),
        mosque(
          'osm:node/2',
          29.3701,
          image: const MosqueImage(
            url:
                'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Grand.jpg/400px-Grand.jpg',
          ),
        ),
      ]);
      expect(out[0].imageUrl, img.url);
      expect(out[1].imageUrl, isNot(img.url));
      final urls = out.map((m) => m.imageUrl).whereType<String>().toList();
      expect(
        urls.map(WikimediaImageService.photoKey).toSet().length,
        urls.length,
      );
    });
  });

  test('recordPrayer refuses a future day', () async {
    SharedPreferences.setMockInitialValues({});
    final future = DateTime.now().add(const Duration(days: 30));
    await WorshipStore.recordPrayer(
      'fajr',
      PrayerRecordKind.onTime,
      day: future,
    );
    final kinds = await WorshipStore.loadKinds();
    expect(kinds[worshipDayKey(future)], isNull);
  });
}
