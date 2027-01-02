import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/cubit/time_format_cubit.dart';
import 'package:mosques_app/features/home/model/home_model.dart';
import 'package:mosques_app/features/home/view/widgets/loaded_view.dart';
import 'package:mosques_app/features/worship/worship_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

import 'screenshot_mosque_harness.dart';

// Ahmed 2027-01-02: tapping a prayer after its time asks
// on-time or qada; the answer lands in the tracking table.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz_data.initializeTimeZones();
    await setUpScreenshotHarness();
  });

  test('recordPrayer adds to table with kind', () async {
    SharedPreferences.setMockInitialValues({});
    await WorshipStore.recordPrayer(
      'asr',
      PrayerRecordKind.qada,
      day: DateTime(2027, 1, 2),
    );
    final data = await WorshipStore.load();
    final kinds = await WorshipStore.loadKinds();
    // load() prunes relative to real today; check kinds + raw.
    expect(kinds['2027-01-02']?['asr'], PrayerRecordKind.qada);
    expect(data, isA<Map>());
  });

  testWidgets('home: tap past prayer -> ask -> qada recorded', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final boundaryKey = GlobalKey();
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
    await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('locale', 'ar');
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          BlocProvider(
            create: (_) => TimeFormatCubit()..init(),
            child: Scaffold(
              backgroundColor: const Color(0xFF050D1D),
              body: LoadedView(
                prayerTimes: times,
                prayers: times.toHousePrayerModels('العصر'),
                nowOverride: DateTime(2027, 1, 2, 15, 30),
              ),
            ),
          ),
          locale: const Locale('ar'),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump(const Duration(milliseconds: 120));
      if (find.text('مسجدي').evaluate().isNotEmpty) break;
    }
    await tester.tap(find.byKey(const ValueKey('home-prayer-asr')));
    await tester.pumpAndSettle();
    expect(find.text('صلّيت العصر إزاي؟'), findsOneWidget);
    expect(find.text('في وقتها'), findsOneWidget);
    expect(find.text('قضاء'), findsOneWidget);
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/masjedy-prayer-record-2027-01-02/prompt-ar-390.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
    await tester.tap(find.byKey(const ValueKey('prayer-kind-qada')));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('قضاء').evaluate().isNotEmpty) break;
    }
    expect(find.text('قضاء'), findsWidgets);
    final kinds = await WorshipStore.loadKinds();
    expect(kinds['2027-01-02']?['asr'], PrayerRecordKind.qada);
    expect(tester.takeException(), isNull);
  });
}
