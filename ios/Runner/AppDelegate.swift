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
      // QA-C8: background maintenance re-syncs the app lock from
      // its Dart isolate, so the app_lock channel must exist
      // there too — otherwise the sync silently no-ops and the
      // lock horizon dies when the app stays closed.
      if let registrar = registry.registrar(forPlugin: "MasjedyAppLock") {
        AppDelegate.registerAppLockChannel(with: registrar)
      }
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
      AppDelegate.registerAppLockChannel(with: registrar)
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
  /// Registers the app_lock MethodChannel on an engine (main or
  /// Workmanager background). See AppLockManager for the engine.
  static func registerAppLockChannel(with registrar: FlutterPluginRegistrar) {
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
        "lastError": AppLockManager.lastError as Any,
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
      AppLockManager.syncSchedule(
        enabled: enabled,
        windows: windows,
        theme: args["theme"] as? String ?? "classic",
        prayerTimes: args["prayerTimes"] as? [String: String] ?? [:],
        includedPrayers: args["includedPrayers"] as? [String] ?? [],
        durationMinutes:
          (args["durationMinutes"] as? NSNumber)?.intValue ?? 15,
        windowsProvided: args["windowsProvided"] as? Bool ?? true
      )
      result(nil)
    case "startTestLock":
      let args = call.arguments as? [String: Any] ?? [:]
      let minutes = (args["minutes"] as? NSNumber)?.intValue ?? 1
      AppLockManager.startTestLock(minutes: minutes)
      result(nil)
    case "stopLock":
      AppLockManager.clearShield()
      result(nil)
    case "clearAll":
      // Delete-my-data (QA-C2): schedules + shield + every
      // App Group app-lock key including the selection.
      AppLockManager.clearAll()
      result(true)
    case "pendingLockScreen":
      result(AppLockManager.pendingLockScreen())
    case "prayed", "emergencyOpen":
      AppLockManager.liftForWindow()
      result(nil)
    case "remindLater":
      AppLockManager.remindLater()
      result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
