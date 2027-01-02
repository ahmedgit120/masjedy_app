import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:easy_localization/easy_localization.dart';
import 'core/constants/app_colors.dart';
import 'core/cubit/location_permission_cubit.dart';
import 'core/cubit/time_format_cubit.dart';
import 'core/routing/app_router.dart';
import 'core/routing/routes.dart';
import 'core/theme/app_theme.dart';
import 'features/more/viewmodels/theme_cubit.dart';
import 'features/more/viewmodels/theme_state.dart';
import 'features/app_lock/app_lock_flow_screen.dart';
import 'features/app_lock/app_lock_service.dart';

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
        builder: (context, state) {
          AppColor.isDark = state.isDark;
          return ScreenUtilInit(
            designSize: const Size(390, 911),
            minTextAdapt: true,
            splitScreenMode: true,
            builder: (context, child) {
              return MaterialApp(
                navigatorKey: _AppLockGate.navigatorKey,
                builder: (context, child) =>
                    _AppLockGate(child: child ?? const SizedBox.shrink()),
                debugShowCheckedModeBanner: false,
                onGenerateRoute: appRouter.generateRoute,
                initialRoute: initialRoute,
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: state.themeMode,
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

/// Shows the in-app lock screen when iOS's shield sent the user
/// here ("Open Masjedy" on the shield flags a pending screen in
/// the App Group). Checked on launch and on every resume, so
/// both iOS 26.5+ (shield opens Masjedy directly) and older iOS
/// (user opens Masjedy manually after the shield closes the
/// locked app) land on the same simple screen. Android's
/// native overlay blocks instantly, then flags this so the
/// exact preview widget is what the user sees (2026-12-27). Never blocks app startup: any
/// failure just leaves the app as it was.
class _AppLockGate extends StatefulWidget {
  const _AppLockGate({required this.child});

  final Widget child;
  static final navigatorKey = GlobalKey<NavigatorState>();

  @override
  State<_AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<_AppLockGate>
    with WidgetsBindingObserver {
  bool _showing = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    // Gate (B9): claim synchronously — _showing was only set
    // after the pending await, so two resume callbacks could
    // both enter; and a throwing push left _showing stuck
    // true, disabling the lock screen for the app's lifetime.
    if (_showing || _checking) return;
    _checking = true;
    try {
      await _checkOnce();
    } catch (_) {
      // Never break the app over the lock screen.
    } finally {
      _checking = false;
      _showing = false;
    }
  }

  Future<void> _checkOnce() async {
    // Navigator first: consuming the pending flag with nowhere
    // to show it would silently drop the lock screen.
    final navigator = _AppLockGate.navigatorKey.currentState;
    if (navigator == null) return;
    final pending = await AppLockService().pendingLockScreen();
    if (pending == null || !mounted) return;
    final seconds = pending['remainingSeconds'];
    final total = seconds is num ? seconds.toInt() : 0;
    final remaining =
        '${(total ~/ 60).toString().padLeft(2, '0')}:${(total % 60).toString().padLeft(2, '0')}';
    // Real window instants + today's real prayer times from the
    // App Group (QA-C10); absent on older native builds, in
    // which case the screen shows the static remaining text and
    // '--:--' rather than invented sample times.
    DateTime? epoch(Object? value) => value is num && value > 0
        ? DateTime.fromMillisecondsSinceEpoch((value * 1000).round())
        : null;
    final rawTimes = pending['prayerTimes'];
    final prayerTimes = rawTimes is Map
        ? rawTimes.map((k, v) => MapEntry(k.toString(), v.toString()))
        : const <String, String>{};
    _showing = true;
    await navigator.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => AppLockFlowScreen(
          theme: pending['theme'] is String
              ? pending['theme'] as String
              : 'classic',
          prayer: pending['prayer'] is String
              ? pending['prayer'] as String
              : 'asr',
          remaining: remaining,
          prayerTimes: prayerTimes,
          windowStart: epoch(pending['windowStartEpoch']),
          windowEnd: epoch(pending['windowEndEpoch']),
          onActionDone: (action) async {
            navigator.pop();
            if (action != 'prayed') {
              await AppLockService().returnToPreviousApp();
            }
          },
        ),
      ),
    );
    _showing = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
