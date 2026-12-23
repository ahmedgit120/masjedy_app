import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'core/cubit/location_permission_cubit.dart';
import 'core/cubit/time_format_cubit.dart';
import 'core/routing/app_router.dart';
import 'core/routing/routes.dart';
import 'core/theme/app_theme.dart';
import 'features/more/viewmodels/theme_cubit.dart';
import 'features/more/viewmodels/theme_state.dart';

class MyApp extends StatelessWidget {
  final AppRouter appRouter;
  final String initialRoute;

  const MyApp({
    super.key,
    required this.appRouter,
    this.initialRoute = Routes.bottomNavScreen,
  });

  @override
  Widget build(BuildContext context) {
    return EasyLocalization(
      supportedLocales: const [Locale('en'), Locale('ar')],
      path: 'assets/translations',
      fallbackLocale: const Locale('en'),
      startLocale: const Locale('en'),
      child: _AppContent(appRouter: appRouter, initialRoute: initialRoute),
    );
  }
}

class _AppContent extends StatelessWidget {
  final AppRouter appRouter;
  final String initialRoute;

  const _AppContent({required this.appRouter, required this.initialRoute});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => LocationPermissionCubit()..checkPermission(),
        ),
        BlocProvider(create: (_) => TimeFormatCubit()..init()),
        BlocProvider(create: (_) => ThemeCubit()),
      ],
      child: BlocBuilder<ThemeCubit, ThemeState>(
        builder: (context, _) {
          return ScreenUtilInit(
            designSize: const Size(390, 911),
            minTextAdapt: true,
            splitScreenMode: true,
            builder: (context, child) {
              return MaterialApp(
                debugShowCheckedModeBanner: false,
                onGenerateRoute: appRouter.generateRoute,
                initialRoute: initialRoute,
                // Dark-only until a real light palette exists (see
                // ThemeCubit): never hand MaterialApp the broken
                // light theme, even if state somehow flips.
                theme: AppTheme.darkTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: ThemeMode.dark,
                locale: context.locale,
                supportedLocales: context.supportedLocales,
                localizationsDelegates: context.localizationDelegates,
              );
            },
          );
        },
      ),
    );
  }
}
