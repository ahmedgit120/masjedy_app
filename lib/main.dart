import 'dart:developer';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:workmanager/workmanager.dart';
import 'package:easy_localization/easy_localization.dart';
import 'core/services/background_reschedule_service.dart';
import 'core/services/timezone_service.dart';
import 'core/network/dio_helper.dart';
import 'core/routing/app_router.dart';
import 'core/routing/routes.dart';
import 'core/services/notification_service.dart';
import 'core/utils/app_shared_preferences.dart';
import 'core/services/app_logger.dart';
import 'features/onboarding/viewmodels/onboarding_cubit.dart';
import 'app.dart';
import 'app_bloc_observer.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ════════════════════════════════════════════════════════════════════════
  // PHASE 1: Core Initialization (Order matters!)
  // ════════════════════════════════════════════════════════════════════════

  try {
    // Phase 1a: Independent initializations that can run in parallel
    await Future.wait([
      dotenv.load(fileName: '.env'),
      TimezoneService.ensureInitialized(), // MUST run before NotificationService
      EasyLocalization.ensureInitialized(),
      Hive.initFlutter(),
      AppPreferences.init(),
    ]);

    AppLogger.bgTaskComplete('Phase1a-Init', durationMs: 0);
  } catch (e, st) {
    debugPrint('[Main] Phase 1a init failed: $e');
    AppLogger.exception('Phase1a-Init', e, stackTrace: st);
  }

  // Phase 1b: Setup global observer and HTTP client
  Bloc.observer = AppBlocObserver();
  DioHelper.init();

  // ════════════════════════════════════════════════════════════════════════
  // PHASE 2: Service Initialization (SEQUENTIAL to prevent race conditions)
  // ════════════════════════════════════════════════════════════════════════

  try {
    // CRITICAL: Initialize NotificationService BEFORE Workmanager
    // Both create notification channels — must avoid parallel initialization
    AppLogger.notifInit(status: 'Starting');
    await NotificationService.instance.init();
    AppLogger.notifInit(status: 'Complete');

    // NOW initialize Workmanager (channels already exist)
    AppLogger.bgTaskStart('Workmanager-Init');
    await Workmanager().initialize(rescheduleCallbackDispatcher);
    AppLogger.bgTaskComplete('Workmanager-Init', durationMs: 0);

    // Register background tasks
    AppLogger.bgTaskStart('RegisterBackgroundTasks');
    await BackgroundRescheduleService.registerTasks();
    AppLogger.bgTaskComplete('RegisterBackgroundTasks', durationMs: 0);
  } catch (e, st) {
    debugPrint('[Main] Phase 2 services init failed: $e');
    AppLogger.exception('Phase2-Services', e, stackTrace: st);
    // Don't crash — background tasks are not critical for first launch
  }

  // ════════════════════════════════════════════════════════════════════════
  // PHASE 3: Route Determination & App Launch
  // ════════════════════════════════════════════════════════════════════════

  String initialRoute;
  try {
    final onboardingDone = await OnboardingCubit.isOnboardingDone();
    initialRoute = onboardingDone ? Routes.bottomNavScreen : Routes.onboarding;
  } catch (e) {
    debugPrint('[Main] Onboarding check failed: $e');
    initialRoute = Routes.onboarding;
  }

  // Log startup info
  // log("═══════════════════════════════════════════════════════════");
  // log("📱 MOSQUE APP STARTUP");
  // log("═══════════════════════════════════════════════════════════");
  // log("Date time now: ${DateTime.now()}");
  // log("Device timezone: ${TimezoneService.deviceTimezone}");
  // log("UTC offset: ${DateTime.now().timeZoneOffset}");
  // log("Initial route: $initialRoute");
  // log("═══════════════════════════════════════════════════════════");

  // Launch application
  runApp(MyApp(appRouter: AppRouter(), initialRoute: initialRoute));
}
