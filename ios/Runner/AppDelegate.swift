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
    // Prayer-time app locking (Screen Time): see AppLockManager.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MasjedyAppLock") {
      let channel = FlutterMethodChannel(
        name: "com.example.mosques_app/app_lock",
        binaryMessenger: registrar.messenger()
      )
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "status":
          result([
            "platform": "ios",
            "usageAccess": false,
            "overlay": false,
            "screenTimeAuthorized": AppLockManager.isAuthorized,
            "selectedCount": AppLockManager.selectedCount,
            "lockActive": AppLockManager.lockActive,
          ])
        case "requestScreenTimeAuthorization":
          AppLockManager.requestAuthorization { granted in
            result(granted)
          }
        case "presentAppPicker":
          AppLockManager.presentPicker { count in
            result(count)
          }
        case "syncSchedule":
          let args = call.arguments as? [String: Any] ?? [:]
          let enabled = args["enabled"] as? Bool ?? false
          let rawWindows = args["windows"] as? [[String: Any]] ?? []
          let windows: [(prayer: String, start: Date, end: Date)] =
            rawWindows.compactMap { window in
              guard let startMs = window["startMs"] as? NSNumber,
                    let endMs = window["endMs"] as? NSNumber
              else { return nil }
              return (
                prayer: window["prayer"] as? String ?? "",
                start: Date(
                  timeIntervalSince1970: startMs.doubleValue / 1000
                ),
                end: Date(
                  timeIntervalSince1970: endMs.doubleValue / 1000
                )
              )
            }
          AppLockManager.syncSchedule(enabled: enabled, windows: windows)
          result(nil)
        case "startTestLock":
          let args = call.arguments as? [String: Any] ?? [:]
          let minutes = (args["minutes"] as? NSNumber)?.intValue ?? 1
          AppLockManager.startTestLock(minutes: minutes)
          result(nil)
        case "stopLock":
          AppLockManager.clearShield()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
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
