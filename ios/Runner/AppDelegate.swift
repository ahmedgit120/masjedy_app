import Flutter
import UIKit
import WidgetKit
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
      frequency: NSNumber(value: 6 * 60 * 60)
    )
    WorkmanagerPlugin.registerBGProcessingTask(
      withIdentifier: "prayerNotificationReschedule"
    )
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Phase 9 widgets: Dart publishes the payload on every prayer
    // schedule/reschedule; mirror it into the App Group suite the
    // WidgetKit extension reads, then reload timelines. In the
    // background isolate this channel is absent, so a maintenance
    // reschedule updates the widget on next foreground publish;
    // timeline entries at each prayer instant cover rollover.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MasjedyHomeWidget") {
      let channel = FlutterMethodChannel(
        name: "com.example.mosques_app/home_widget",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        let defaults = UserDefaults(suiteName: "group.com.example.mosquesApp")
        switch call.method {
        case "update":
          if let args = call.arguments as? [String: Any],
             let payload = args["payload"] as? String {
            defaults?.set(payload, forKey: "widget_payload_v1")
          }
          if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
          }
          result(nil)
        case "clear":
          defaults?.removeObject(forKey: "widget_payload_v1")
          if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
          }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }
}
