import Flutter
import UIKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Background maintenance (roll the prayer-notification horizon
    // forward, react to travel). Identifiers must match the Dart
    // task names in background_reschedule_service.dart and be listed
    // in BGTaskSchedulerPermittedIdentifiers in Info.plist. Without
    // this registration iOS never runs the maintenance task; the
    // pre-scheduled 8-day adhan horizon is the fallback guarantee.
    // iOS decides when (or whether) these run, and they do not run
    // after a user force-quit until the app is opened again.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "prayerNotificationDailySync",
      earliestBeginInSeconds: NSNumber(value: 6 * 60 * 60)
    )
    WorkmanagerPlugin.registerBGProcessingTask(
      withIdentifier: "prayerNotificationReschedule"
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
