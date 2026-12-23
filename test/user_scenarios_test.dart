import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mosques_app/core/theme/app_theme.dart';
import 'package:mosques_app/features/home/view/widgets/error_view.dart';
import 'package:mosques_app/features/home/view/widgets/home_skeleton_view.dart';
import 'package:mosques_app/features/home/view/widgets/permission_denied_view.dart';
import 'package:mosques_app/features/more/viewmodels/azan_cubit.dart';
import 'package:mosques_app/features/more/viewmodels/theme_cubit.dart';
import 'package:mosques_app/features/more/views/about_us_screen.dart';
import 'package:mosques_app/features/more/views/contact_us_screen.dart';
import 'package:mosques_app/features/more/views/localization_screen.dart';
import 'package:mosques_app/features/more/views/more_screen.dart';
import 'package:mosques_app/features/more/views/privacy_policy_screen.dart';
import 'package:mosques_app/features/more/views/support_center_screen.dart';
import 'package:mosques_app/features/more/views/theme_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget wrap(Widget child, {Locale locale = const Locale('ar')}) {
  return EasyLocalization(
    key: UniqueKey(),
    supportedLocales: const [Locale('en'), Locale('ar')],
    path: 'assets/translations',
    fallbackLocale: const Locale('ar'),
    startLocale: locale,
    child: Builder(
      builder: (context) => MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => ThemeCubit()),
          BlocProvider(create: (_) => AzanCubit()),
        ],
        child: ScreenUtilInit(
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    // EasyLocalization persists the chosen locale; reset between tests
    // so an English test cannot leak into the next Arabic one.
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpSmall(
    WidgetTester tester,
    Widget child, {
    Locale locale = const Locale('ar'),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(wrap(child, locale: locale));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('user journey: every static screen renders small, '
      'permission and error actions fire', (tester) async {
    final screens = <String, Widget>{
      'about': const AboutUsScreen(),
      'contact': const ContactUsScreen(),
      'localization': const LocalizationScreen(),
      'privacy': const PrivacyPolicyScreen(),
      'support': const SupportCenterScreen(),
      'theme': const ThemeScreen(),
      'more': const MoreScreen(),
      'home skeleton': const Scaffold(body: HomeSkeletonView()),
    };
    final current = ValueNotifier<Widget>(screens.values.first);
    await pumpSmall(
      tester,
      ValueListenableBuilder<Widget>(
        valueListenable: current,
        builder: (_, child, _) => child,
      ),
    );
    for (final entry in screens.entries) {
      current.value = entry.value;
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: entry.key);
      if (entry.key != 'home skeleton') {
        expect(find.byType(Text), findsWidgets, reason: entry.key);
      }
    }

    var retries = 0;
    var settings = 0;
    current.value = Scaffold(
      body: PermissionDeniedView(
        message: 'اقبل صلاحية الموقع عشان تشوف مواعيد الصلاة',
        onRetry: () => retries++,
        onOpenSettings: () => settings++,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(ElevatedButton).first);
    expect(retries, 1);
    expect(settings, 0);

    current.value = Scaffold(
      body: PermissionDeniedView(
        message: 'اقبل صلاحية الموقع عشان تشوف مواعيد الصلاة',
        permanentlyDenied: true,
        onRetry: () => retries++,
        onOpenSettings: () => settings++,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(ElevatedButton).first);
    expect(settings, 1);
    expect(retries, 1);

    current.value = Scaffold(
      body: ErrorView(
        message: 'حصلت مشكلة في الشبكة',
        statusCode: 0,
        onRetry: () => retries++,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('مشكلة'), findsWidgets);
    await tester.tap(find.byType(ElevatedButton).first);
    expect(retries, 2);
  });
}
