import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/bottom_nav/views/widgets/glass_nav_bar.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

// More page approval screenshot (Ahmed 2027-01-02, one screen at
// a time): reorganized settings, dedication exact at bottom,
// licenses muted, adhan whole-row toggle with clear state pill,
// single support email.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
  });

  final boundaryKey = GlobalKey();

  Future<void> capture(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '/home/hatch/workspace/your_files/'
        'masjedy-more-approval-2027-01-02/$name.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  test('support is a single email everywhere', () {
    final support = File(
      'lib/features/more/views/support_center_screen.dart',
    ).readAsStringSync();
    expect('ahmedalaa10204@gmail.com'.allMatches(support).length, 2);
    for (final f in [
      'assets/translations/ar.json',
      'assets/translations/en.json',
    ]) {
      final t = File(f).readAsStringSync();
      expect(t, contains('"email_address": "ahmedalaa10204@gmail.com"'));
      expect(t, isNot(contains('support@masjedy.app')));
    }
  });

  testWidgets('more page: screenshot + adhan toggle + dedication',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: wrapScreenshot(
          BlocProvider(
            create: (_) => ThemeCubit(),
            child: Scaffold(
              extendBody: true,
              body: MoreScreen(seasonalNow: DateTime(2027, 1, 2)),
              bottomNavigationBar: GlassNavBar(
                currentIndex: 4,
                onTap: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 200));
      if (i >= 4 && find.text('صوت الأذان').evaluate().isNotEmpty) break;
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('الإعدادات والمزيد'), findsOneWidget);
    expect(find.text('الصلاة والتنبيهات'), findsOneWidget);

    await capture(tester, 'more-ar-390');

    // Adhan: state written out, whole row toggles.
    final beforeOn = find.text('مفعّل').evaluate().isNotEmpty;
    expect(
      find.text(beforeOn ? 'مفعّل' : 'متوقف'),
      findsOneWidget,
    );
    // Toggle direction (Ahmed 2027-01-02): directional like every
    // Material switch — OFF thumb at start, ON at end (RTL:
    // off=right, on=left), never hard-coded left/right.
    AnimatedAlign azanAlign() =>
        tester.widget<AnimatedAlign>(find.byType(AnimatedAlign));
    expect(
      azanAlign().alignment,
      beforeOn
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
    );
    await tester.tap(find.text('صوت الأذان'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      azanAlign().alignment,
      beforeOn
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
    );
    expect(
      find.text(beforeOn ? 'متوقف' : 'مفعّل'),
      findsOneWidget,
      reason: 'tapping the adhan row (not just switch) toggles state',
    );

    // Bottom: licenses muted above exact dedication at the end.
    final state = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    state.position.jumpTo(state.position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('التصاريح'), findsOneWidget);
    expect(
      find.text(
        'من أحمد علاء إلى أمه المغفور لها بإذن الله فاطمة أنور خليل، '
        'رحمها الله وغفر لها وجعل هذا العمل صدقة جارية في ميزان حسناتها.',
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.byKey(const Key('dedication_card'))).dy,
      greaterThan(tester.getTopLeft(find.text('التصاريح')).dy),
    );
    await capture(tester, 'more-ar-390-bottom');
    expect(tester.takeException(), isNull);
  });
}
