import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:workmanager/workmanager.dart';
import 'package:easy_localization/easy_localization.dart';
import 'core/calendar/share_temp_cleanup.dart';
import 'core/theme/transliteration_font.dart';
import 'core/services/background_reschedule_service.dart';
import 'core/services/timezone_service.dart';
import 'core/network/dio_helper.dart';
import 'core/routing/app_router.dart';
import 'core/routing/routes.dart';
import 'core/services/notification_service.dart';
import 'core/utils/app_shared_preferences.dart';
import 'core/utils/timezone_resolver.dart';
import 'core/services/app_logger.dart';
import 'features/onboarding/viewmodels/onboarding_cubit.dart';
import 'app.dart';
import 'app_bloc_observer.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppLogger.exception(
      'FlutterError',
      details.exception,
      stackTrace: details.stack,
    );
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    AppLogger.exception('PlatformDispatcher', error, stackTrace: stack);
    return true;
  };

  // ════════════════════════════════════════════════════════════════════════
  // PHASE 1: Core Initialization (Order matters!)
  // ════════════════════════════════════════════════════════════════════════

  try {
    // Phase 1a: Independent initializations that can run in parallel
    await Future.wait([
      TimezoneService.ensureInitialized(), // MUST run before NotificationService
      EasyLocalization.ensureInitialized(),
      Hive.initFlutter(),
      AppPreferences.init(),
      loadTransliterationFont(),
    ]);

    AppLogger.bgTaskComplete('Phase1a-Init', durationMs: 0);
  } catch (e, st) {
    AppLogger.log('[Main] Phase 1a init failed: $e');
    AppLogger.exception('Phase1a-Init', e, stackTrace: st);
  }

  // Remove share_plus temp copies left by a previous session's
  // shares. Fire-and-forget: startup must not wait on a temp scan,
  // and a failure here is retried before the next share / by
  // delete-my-data.
  unawaited(ShareTempCleanup.cleanPlatformShareTemp());

  // Phase 1b: Setup global observer and HTTP client
  Bloc.observer = AppBlocObserver();
  DioHelper.init();

  // ════════════════════════════════════════════════════════════════════════
  // PHASE 2: Service Initialization (SEQUENTIAL to prevent race conditions)
  // ════════════════════════════════════════════════════════════════════════

  // Each service gets its own try: a notification-plugin failure must
  // not prevent Workmanager registration (and vice versa).
  try {
    AppLogger.notifInit(status: 'Starting');
    await NotificationService.instance.init();
    AppLogger.notifInit(status: 'Complete');
  } catch (e, st) {
    AppLogger.log('[Main] NotificationService init failed: $e');
    AppLogger.exception('NotificationService-Init', e, stackTrace: st);
  }
  try {
    AppLogger.bgTaskStart('Workmanager-Init');
    await Workmanager().initialize(rescheduleCallbackDispatcher);
    AppLogger.bgTaskComplete('Workmanager-Init', durationMs: 0);
    AppLogger.bgTaskStart('RegisterBackgroundTasks');
    await BackgroundRescheduleService.registerTasks();
    AppLogger.bgTaskComplete('RegisterBackgroundTasks', durationMs: 0);
  } catch (e, st) {
    AppLogger.log('[Main] Workmanager init failed: $e');
    AppLogger.exception('Workmanager-Init', e, stackTrace: st);
  }

  // ════════════════════════════════════════════════════════════════════════
  // PHASE 3: Route Determination & App Launch
  // ════════════════════════════════════════════════════════════════════════

  String initialRoute;
  try {
    final onboardingDone = await OnboardingCubit.isOnboardingDone();
    initialRoute = onboardingDone ? Routes.bottomNavScreen : Routes.onboarding;
  } catch (e) {
    AppLogger.log('[Main] Onboarding check failed: $e');
    initialRoute = Routes.onboarding;
  }

  runApp(MyApp(appRouter: AppRouter(), initialRoute: initialRoute));

  // Warm the timezone_finder boundary index after the first frame
  // so the first real resolve() (home load / onboarding city pick)
  // does not pay the one-time synchronous decode on its own path.
  // Fire-and-forget and never throws; a resolve() that races ahead
  // of it behaves exactly as before. See TimezoneResolver.warmUp.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(TimezoneResolver.warmUp());
  });
}
