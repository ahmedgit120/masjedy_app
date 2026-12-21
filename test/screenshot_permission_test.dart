import 'package:easy_localization/easy_localization.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/constants/app_colors.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/home/view/widgets/permission_denied_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Local screenshot capture only (golden rendering, not a real device).
// Run with: flutter test --update-goldens test/screenshot_capture_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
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
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
  }

  testWidgets('permission denied screenshot', (tester) async {
    await capture(
      tester,
      Scaffold(
        backgroundColor: AppColor.primaryColor,
        body: PermissionDeniedView(
          message:
              'اقبل صلاحية الموقع عشان تشوف مواعيد الصلاة لمكانك الحالي. ولو اخترت «السماح مرة واحدة» هنطلبها منك كل مرة تفتح التطبيق. التطبيق يتحقق من موقعك في الخلفية كل 6 ساعات لتحديث الأذان لو سافرت، ويمكنك بدلًا من ذلك اختيار مدينتك يدويًا دون مشاركة موقعك.',
          onRetry: () {},
          onOpenSettings: () {},
          onPickCity: () {},
        ),
      ),
      'goldens/masjedy-permission-denied.png',
    );
  });
}
