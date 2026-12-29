import BackgroundTasks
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
      // Background maintenance re-syncs the app lock and publishes
      // the widget payload from its Dart isolate, so BOTH custom
      // channels must exist there too — otherwise the lock sync
      // silently no-ops, the lock horizon dies when the app stays
      // closed, and background widget publish/clear never reaches
      // the App Group (stale or deleted times persist).
      if let registrar = registry.registrar(forPlugin: "MasjedyAppLock") {
        AppDelegate.registerAppLockChannel(with: registrar)
      }
      if let registrar = registry.registrar(forPlugin: "MasjedyHomeWidget") {
        AppDelegate.registerHomeWidgetChannel(with: registrar)
      }
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "prayerNotificationDailySync",
      frequency: NSNumber(value: 6 * 60 * 60)
    )
    WorkmanagerPlugin.registerBGProcessingTask(
      withIdentifier: "prayerNotificationReschedule"
    )
    AppDelegate.submitBackgroundTasks()
    AppDelegate.observeTimeZoneAndClockChanges()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Submits the BGProcessing request if none is pending.
  /// Registering a handler alone never runs anything: without
  /// a submitted BGProcessingTaskRequest the processing task
  /// is dead, and workmanager_apple's processing handler does
  /// NOT re-submit itself (unlike its periodic handler, which
  /// does) and is private, so AppDelegate cannot wrap it.
  ///
  /// Re-submit after execution, Swift-side: a BGProcessing
  /// launch still runs `didFinishLaunching`, where this is
  /// called; the executing task is no longer pending, so the
  /// next request (+6h earliest) is submitted then — the
  /// same submit-during-execution pattern Apple documents
  /// for scheduling the next run from inside a handler. It
  /// is also called on entering the background as a second
  /// chance if a launch submit ever fails. The pending
  /// check means a normal launch never replaces (and pushes
  /// 6h later) a request that is already waiting, and never
  /// resurrects one after delete-my-data cancels it while
  /// onboarding is incomplete (same gate as Dart).
  ///
  /// Definitive belt-and-braces still belongs to Dart: the
  /// background task itself calling
  /// `Workmanager().registerProcessingTask(...)` at the
  /// start of its run re-submits through the plugin. Until
  /// that lands, this launch/background re-submit is the
  /// chain; whether submit-during-execution is accepted for
  /// this identifier needs real-device proof.
  ///
  /// Periodic refresh (`prayerNotificationDailySync`) is
  /// deliberately NOT re-submitted here: the plugin's
  /// periodic handler re-schedules itself and Dart registers
  /// it with a 6h initial delay. The old 20-second delayed
  /// re-submit only pushed its deadline on every launch and
  /// raced delete-my-data cancellation.
  private static func submitBackgroundTasks() {
    guard #available(iOS 13.0, *) else { return }
    guard UserDefaults.standard.bool(
      forKey: "flutter.onboarding_done")
    else { return }
    BGTaskScheduler.shared.getPendingTaskRequests { requests in
      guard !requests.contains(where: {
        $0.identifier == "prayerNotificationReschedule"
      }) else { return }
      let processing = BGProcessingTaskRequest(
        identifier: "prayerNotificationReschedule")
      processing.earliestBeginDate = Date(
        timeIntervalSinceNow: 6 * 60 * 60)
      processing.requiresNetworkConnectivity = false
      processing.requiresExternalPower = false
      // Throws on Simulator / unpermitted identifier; maintenance
      // is best-effort, the pre-scheduled horizon is the guarantee.
      try? BGTaskScheduler.shared.submit(processing)
    }
  }


  /// Time-zone/clock changes make stored absolute lock windows
  /// stale in wall-clock terms. Native code cannot recompute
  /// prayer times for a new zone (Dart re-syncs on resume), but
  /// it re-arms the stored set and flags the change in status
  /// instead of silently keeping dropped schedules.
  private static func observeTimeZoneAndClockChanges() {
    let center = NotificationCenter.default
    center.addObserver(
      forName: NSNotification.Name.NSSystemTimeZoneDidChange,
      object: nil, queue: .main
    ) { _ in
      AppLockManager.handleTimeZoneOrClockChange()
    }
    center.addObserver(
      forName: UIApplication.significantTimeChangeNotification,
      object: nil, queue: .main
    ) { _ in
      AppLockManager.handleTimeZoneOrClockChange()
    }
    // Second chance to keep the BGProcessing chain armed if
    // a launch-time submit failed; no-op when one is pending
    // or onboarding is incomplete. Notification observer
    // instead of a lifecycle override, so FlutterAppDelegate
    // plugin forwarding is untouched.
    center.addObserver(
      forName: UIApplication.didEnterBackgroundNotification,
      object: nil, queue: .main
    ) { _ in
      AppDelegate.submitBackgroundTasks()
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Prayer-time app locking (Screen Time): see AppLockManager.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MasjedyAppLock") {
      AppDelegate.registerAppLockChannel(with: registrar)
    }
    // Phase 9 widgets: Dart publishes the payload on every prayer
    // schedule/reschedule; mirror it into the App Group suite the
    // WidgetKit extension reads, then reload timelines. Registered
    // in BOTH the foreground engine (here) and the Workmanager
    // background engine (plugin registrant callback above).
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MasjedyHomeWidget") {
      AppDelegate.registerHomeWidgetChannel(with: registrar)
    }
  }

  /// Registers the home_widget MethodChannel on an engine (main
  /// or Workmanager background).
  static func registerHomeWidgetChannel(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.example.mosques_app/home_widget",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      let defaults = UserDefaults(suiteName: "group.com.masjedy.app")
      switch call.method {
      case "update":
        guard let args = call.arguments as? [String: Any],
          let payload = args["payload"] as? String
        else {
          result(
            FlutterError(
              code: "invalid_payload",
              message: "home_widget update requires a payload string",
              details: nil))
          return
        }
        defaults?.set(payload, forKey: "widget_payload_v1")
        _ = defaults?.synchronize()
        if #available(iOS 14.0, *) {
          WidgetCenter.shared.reloadAllTimelines()
        }
        result(true)
      case "setDeleteTombstone":
        // Delete-my-data tombstone in the App Group so the
        // monitor/shield extensions refuse stale work even if
        // a background isolate started before the delete.
        let args = call.arguments as? [String: Any] ?? [:]
        if let value = args["payload"] as? String, !value.isEmpty {
          defaults?.set(value, forKey: "delete_my_data_tombstone_v1")
          _ = defaults?.synchronize()
        }
        result(true)
      case "clearDeleteTombstone":
        defaults?.removeObject(forKey: "delete_my_data_tombstone_v1")
        _ = defaults?.synchronize()
        result(true)
      case "clear":
        defaults?.removeObject(forKey: "widget_payload_v1")
        _ = defaults?.synchronize()
        if #available(iOS 14.0, *) {
          WidgetCenter.shared.reloadAllTimelines()
        }
        result(defaults?.object(forKey: "widget_payload_v1") == nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Registers the app_lock MethodChannel on an engine (main or
  /// Workmanager background). See AppLockManager for the engine.
  /// Results are per-call honest values, not blanket success.
  static func registerAppLockChannel(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "com.example.mosques_app/app_lock",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "status":
        // Canonical contract (see AppLockManager.statusPayload):
        // supported:Bool, testLockActive:Bool (+ testActive
        // alias for the current Dart reader), armedUntilEpoch,
        // lastError code "unsupported_ios" on iOS <16.
        result(AppLockManager.statusPayload)
      case "requestScreenTimeAuthorization":
        AppLockManager.requestAuthorization { granted in
          result(granted)
        }
      case "openScreenTimeSettings":
        AppLockManager.openSystemSettings()
        result(true)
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
          // Absent key = keep stored set; explicit [] = none.
          includedPrayers: args["includedPrayers"] as? [String],
          durationMinutes:
            (args["durationMinutes"] as? NSNumber)?.intValue ?? 15,
          windowsProvided: args["windowsProvided"] as? Bool ?? true,
          language: args["language"] as? String
        )
        result(AppLockManager.lastError == nil)
      case "startTestLock":
        let args = call.arguments as? [String: Any] ?? [:]
        let minutes = (args["minutes"] as? NSNumber)?.intValue ?? 1
        // True only when the interval registered and the
        // shield applied; registration failure rolls back.
        result(AppLockManager.startTestLock(minutes: minutes))
      case "stopLock":
        result(AppLockManager.stopLock())
      case "clearAll":
        // Delete-my-data: schedules + shield + every App Group
        // app-lock key including the selection and widget
        // payload. Honest result: true only when verified gone.
        // Screen Time authorization cannot be revoked in code.
        result(AppLockManager.clearAll())
      case "clearAllDetailed":
        let cleared = AppLockManager.clearAll()
        result([
          "cleared": cleared,
          "screenTimeAuthorization": AppLockManager.authorizationState,
          "authorizationRemains": AppLockManager.isAuthorized,
        ])
      case "pendingLockScreen":
        let args = call.arguments as? [String: Any] ?? [:]
        result(
          AppLockManager.pendingLockScreen(
            peek: args["peek"] as? Bool ?? false))
      case "acknowledgePendingLockScreen":
        AppLockManager.acknowledgePendingLockScreen()
        result(true)
      case "prayed":
        result(AppLockManager.liftForWindow(kind: "prayed"))
      case "emergencyOpen":
        result(AppLockManager.liftForWindow(kind: "emergency"))
      case "remindLater":
        result(AppLockManager.remindLater())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
