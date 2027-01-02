import 'dart:io';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/features/app_lock/app_lock_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_service.dart';
import 'package:mosques_app/features/app_lock/app_lock_shield_screen.dart';
import 'package:mosques_app/features/app_lock/app_lock_state.dart';
import 'package:mosques_app/features/app_lock/app_lock_theme_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screenshot_mosque_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/phase2');
  late Uint8List icon;

  setUpAll(() async {
    await setUpScreenshotHarness();
    SharedPreferences.setMockInitialValues({});
    // Colored stand-in for a real launcher icon (slogo is dark
    // on transparent and invisible on the dark sheet).
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 96, 96),
        const Radius.circular(20),
      ),
      Paint()..color = const Color(0xFF25D366),
    );
    final img = await recorder.endRecording().toImage(96, 96);
    icon = (await img.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'listApps') {
            return [
              for (final (pkg, label) in [
                ('com.instagram.android', 'Instagram'),
                ('com.whatsapp', 'WhatsApp'),
                ('com.google.android.youtube', 'YouTube'),
                ('com.twitter.android', 'X'),
              ])
                {
                  'packageName': pkg,
                  'label': label,
                  'isSystem': false,
                  'icon': icon,
                },
            ];
          }
          return null;
        });
  });

  Future<void> shot(
    WidgetTester tester,
    Widget child,
    String name, {
    Locale locale = const Locale('ar'),
    Size size = const Size(780, 1688),
    Future<void> Function(WidgetTester)? interact,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: wrapScreenshot(
          KeyedSubtree(key: UniqueKey(), child: child),
          locale: locale,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && find.byType(Text).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    final ctx = tester.element(find.byType(MaterialApp));
    if (ctx.locale != locale) {
      await tester.runAsync(() => ctx.setLocale(locale));
      await tester.pumpAndSettle();
      for (var i = 0; i < 20 && find.byType(Text).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    if (interact != null) {
      await interact(tester);
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pump();
    }
    expect(tester.takeException(), isNull, reason: name);
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(
        '/home/hatch/workspace/your_files/masjedy-phase2-2027-01-01',
      );
      await dir.create(recursive: true);
      await File('${dir.path}/$name').writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  Widget screen() => AppLockScreen(
    initialSettings: const AppLockSettings(
      enabled: true,
      selectedPackages: {'com.instagram.android'},
    ),
    initialStatus: const AppLockStatus(
      platform: 'android',
      usageAccess: false,
      overlay: false,
      selectedCount: 1,
    ),
    service: AppLockService(channel: channel),
    onSave: (_) async {},
  );

  // merged below
  Future<void> themesPart(WidgetTester t) async {
    for (final theme in kAppLockThemes) {
      await shot(
        t,
        Scaffold(
          body: AppLockThemePreview(
            theme: theme,
            prayer: 'test',
            remaining: '00:49',
            progress: .2,
            onPrayed: () {},
            onRemindLater: () {},
            onEmergency: () {},
          ),
        ),
        'theme-$theme-ar-390.png',
      );
      expect(find.byType(SingleChildScrollView), findsNothing, reason: theme);
    }
    expect(find.textContaining('Allahumma'), findsNothing);
    await shot(
      t,
      const Scaffold(
        body: AppLockThemePreview(theme: 'dua', remaining: '00:49'),
      ),
      'theme-dua-ar-320.png',
      size: const Size(640, 1136),
    );
    expect(find.textContaining('Allahumma'), findsNothing);
    expect(find.text('صحيح مسلم'), findsOneWidget);
    await shot(
      t,
      const Scaffold(
        body: AppLockThemePreview(theme: 'dua', remaining: '00:49'),
      ),
      'theme-dua-en-390.png',
      locale: const Locale('en'),
    );
    expect(find.textContaining('Allahumma'), findsOneWidget);
  }

  Future<void> shieldPart(WidgetTester t) async {
    await shot(
      t,
      Scaffold(
        body: AppLockShieldScreen(onEnter: () {}, onClose: () {}),
      ),
      'shield-ar-390.png',
    );
    expect(find.text('دخول'), findsOneWidget);
    expect(find.text('إغلاق'), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsNothing);
    await shot(
      t,
      Scaffold(
        body: AppLockShieldScreen(onEnter: () {}, onClose: () {}),
      ),
      'shield-en-320.png',
      locale: const Locale('en'),
      size: const Size(640, 1136),
    );
    expect(find.text('Enter'), findsOneWidget);
    await shot(
      t,
      screen(),
      'permissions-ar-390.png',
      interact: (t) async {
        await t.scrollUntilVisible(
          find.text('الصلاحيات المطلوبة'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
      },
    );
    expect(find.byIcon(Icons.data_usage_rounded), findsOneWidget);
    expect(find.byIcon(Icons.layers_rounded), findsOneWidget);
  }

  // Merged into the first testWidgets: easy_localization asset
  // loading does not complete in later testWidgets zones in
  // this harness (texts=0); repeated shots in one test work.
  Future<void> pickerAggressivePart(WidgetTester t) async {
    await shot(
      t,
      AppLockScreen(
        initialSettings: const AppLockSettings(
          enabled: true,
          // Ghost package (uninstalled) must be pruned on load.
          selectedPackages: {'com.instagram.android', 'com.gone.app'},
        ),
        initialStatus: const AppLockStatus(
          platform: 'android',
          selectedCount: 2,
        ),
        service: AppLockService(channel: channel),
        onSave: (_) async {},
      ),
      'picker-search-selectall-ar-390.png',
      interact: (t) async {
        // Locale may be EN here (saved by an earlier shot in
        // this file): drive by icon/key, not Arabic text, and
        // wait for localization to actually build the screen.
        for (
          var i = 0;
          i < 30 && find.byType(Scrollable).evaluate().isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await t.pump(const Duration(milliseconds: 100));
        }
        await t.scrollUntilVisible(
          find.byIcon(Icons.apps_outlined),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(find.byIcon(Icons.apps_outlined));
        await t.pumpAndSettle();
        // Ghost pruned: count shows 1, not 2.
        expect(find.textContaining('1'), findsWidgets);
        await t.enterText(find.byType(TextField), 'Whats');
        await t.pumpAndSettle();
        expect(find.byType(Checkbox), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('app-lock-select-all')));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), '');
        await t.pumpAndSettle();
        // Select-all under search selected EVERY app.
        final boxes = t.widgetList<Checkbox>(find.byType(Checkbox)).toList();
        expect(boxes.length, 4);
        expect(boxes.every((e) => e.value == true), isTrue);
        // Checkbox tap toggles exactly once (row InkWell must
        // not also fire and toggle it back).
        await t.tap(find.byType(Checkbox).at(1));
        await t.pumpAndSettle();
        expect(
          t.widgetList<Checkbox>(find.byType(Checkbox)).elementAt(1).value,
          isFalse,
        );
      },
    );
  }

  Future<void> landscapePart(WidgetTester t) async {
    var emergency = 0;
    await shot(
      t,
      Scaffold(
        body: AppLockThemePreview(
          theme: 'midnight',
          remaining: '05:07',
          onPrayed: () {},
          onRemindLater: () {},
          onEmergency: () => emergency++,
        ),
      ),
      'theme-midnight-ar-landscape.png',
      size: const Size(1688, 780),
      interact: (t) async {
        for (
          var i = 0;
          i < 30 &&
              find
                  .byKey(const ValueKey('app-lock-emergency-text'))
                  .evaluate()
                  .isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(SingleChildScrollView), findsNothing);
        expect(find.byType(Scrollable), findsNothing);
        await t.tap(find.byKey(const ValueKey('app-lock-emergency-text')));
        await t.pumpAndSettle();
      },
    );
    expect(emergency, 1);
  }

  testWidgets('phase2 picker icons select-all selected state', (t) async {
    await shot(
      t,
      screen(),
      'picker-ar-390.png',
      interact: (t) async {
        await t.scrollUntilVisible(
          find.text('اختيار التطبيقات'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(find.text('اختيار التطبيقات'));
      },
    );
    expect(find.text('تحديد الكل'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
    final tiles = t.widgetList<Checkbox>(find.byType(Checkbox));
    expect(tiles.where((e) => e.value == true).length, 1);
    await t.tap(find.byKey(const ValueKey('app-lock-select-all')));
    await t.pumpAndSettle();
    expect(
      t
          .widgetList<Checkbox>(find.byType(Checkbox))
          .every((e) => e.value == true),
      isTrue,
    );
    expect(find.text('إلغاء تحديد الكل'), findsOneWidget);
    await themesPart(t);
    await shieldPart(t);
    await pickerAggressivePart(t);
    await landscapePart(t);
  });

  test('phase2 native icons and direct permission deep links', () {
    final kt = File(
      'android/app/src/main/kotlin/com/masjedy/app/applock/AppLock.kt',
    ).readAsStringSync();
    final main = File(
      'android/app/src/main/kotlin/com/masjedy/app/MainActivity.kt',
    ).readAsStringSync();
    expect(kt, contains('entry["icon"]'));
    expect(
      main,
      contains(
        'ACTION_USAGE_ACCESS_SETTINGS,\n                                Uri.parse("package:\$packageName")',
      ),
    );
    expect(main, contains('ACTION_MANAGE_OVERLAY_PERMISSION'));
    expect(main, contains('Thread {'));
    // Remind relock: snooze is kind=remind capped at 5 min with
    // ACTION_RELOCK; prayed/emergency cancel relock and bypass
    // to window end; closed-package suppression clears while
    // bypassed so expiry relocks the same foreground app.
    expect(kt, contains('putString(KEY_BYPASS_KIND, "remind")'));
    expect(kt, contains('ACTION_RELOCK'));
    expect(kt, contains('closedPackage = null'));
    expect(kt, contains('cancelAlarm(context, ALARM_RELOCK_ID'));
  });

  test('phase2 aggressive icon parsing and native safety guards', () {
    expect(
      LockableApp.fromChannel({
        'packageName': 'a.b',
        'label': 'B',
        'icon': [1, 2, 3],
      })!.iconBytes,
      [1, 2, 3],
    );
    expect(
      LockableApp.fromChannel({
        'packageName': 'a.b',
        'label': 'B',
        'icon': Uint8List(0),
      })!.iconBytes,
      isNull,
    );
    final kt = File(
      'android/app/src/main/kotlin/com/masjedy/app/applock/AppLock.kt',
    ).readAsStringSync();
    // Select-all must never lock launcher/settings/dialer.
    expect(kt, contains('neverLockPackages'));
    expect(kt, contains('CATEGORY_HOME'));
    expect(kt, contains('ACTION_SETTINGS'));
    // Close suppression is time-boxed (no whole-window bypass).
    expect(kt, contains('closedPackageUntilMs'));
    // Locale must not be shared static state across previews.
    final preview = File(
      'lib/features/app_lock/app_lock_theme_preview.dart',
    ).readAsStringSync();
    expect(preview, isNot(contains('static bool _arabic')));
  });
}
