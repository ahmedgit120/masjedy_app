import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings
import SwiftUI
import UIKit

/// Prayer-time app locking (iOS engine) via Apple's official
/// Screen Time APIs — the only sanctioned way to shield other
/// apps on iOS:
///
/// - `FamilyControls`: `.individual` authorization + the system
///   `FamilyActivityPicker`, where the user chooses from ALL apps
///   and categories what locks and what stays. Masjedy only ever
///   receives opaque tokens, never app names or bundle IDs.
/// - `ManagedSettings`: applies/removes the shield.
/// - `DeviceActivity`: schedules that wake the monitor extension
///   at each prayer window start/end, even when Masjedy is closed.
///
/// Distribution requires Apple's Family Controls entitlement
/// approval for the app and each extension (see
/// docs/ios-app-locking.md). Until then this compiles and runs in
/// development builds with a provisioned App ID.
enum AppLockManager {
  static let appGroup = "group.com.example.mosquesApp"
  static let selectionKey = "app_lock_selection_v1"
  static let themeKey = "app_lock_theme_v1"
  static let prayerTimesKey = "app_lock_prayer_times_v1"
  static let windowsKey = "app_lock_windows_v1"
  static let activePrayerKey = "app_lock_active_prayer_v1"
  static let activeEndKey = "app_lock_active_end_v1"
  static let bypassUntilKey = "app_lock_bypass_until_v1"
  static let openLockScreenKey = "app_lock_open_lock_screen_v1"
  static let activeStartKey = "app_lock_active_start_v1"
  static let includedKey = "app_lock_included_prayers_v1"
  static let durationKey = "app_lock_duration_v1"
  static let enabledKey = "app_lock_enabled_v1"
  /// Last native scheduling error code (QA-C7), surfaced to Dart
  /// via status instead of being swallowed by `try?`.
  static let lastErrorKey = "app_lock_last_error_v1"

  static var lastError: String? {
    defaults?.string(forKey: lastErrorKey)
  }

  private static func recordError(_ code: String?) {
    if let code {
      defaults?.set(code, forKey: lastErrorKey)
    } else {
      defaults?.removeObject(forKey: lastErrorKey)
    }
  }
  static let storeName = ManagedSettingsStore.Name("masjedyAppLock")

  private static var defaults: UserDefaults? {
    UserDefaults(suiteName: appGroup)
  }

  static var isAuthorized: Bool {
    guard #available(iOS 16.0, *) else { return false }
    return AuthorizationCenter.shared.authorizationStatus == .approved
  }

  static var selectedCount: Int {
    guard #available(iOS 16.0, *), let selection = loadSelection()
    else { return 0 }
    return selection.applicationTokens.count
      + selection.categoryTokens.count
      + selection.webDomainTokens.count
  }

  static var lockActive: Bool {
    guard #available(iOS 16.0, *) else { return false }
    let store = ManagedSettingsStore(named: storeName)
    return store.shield.applications != nil
      || store.shield.applicationCategories != nil
  }

  @available(iOS 16.0, *)
  static func loadSelection() -> FamilyActivitySelection? {
    guard let data = defaults?.data(forKey: selectionKey) else { return nil }
    return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
  }

  @available(iOS 16.0, *)
  static func saveSelection(_ selection: FamilyActivitySelection) {
    if let data = try? JSONEncoder().encode(selection) {
      defaults?.set(data, forKey: selectionKey)
    }
  }

  static func requestAuthorization(
    completion: @escaping (Bool) -> Void
  ) {
    guard #available(iOS 16.0, *) else {
      completion(false)
      return
    }
    Task {
      do {
        try await AuthorizationCenter.shared.requestAuthorization(
          for: .individual
        )
        await MainActor.run { completion(isAuthorized) }
      } catch {
        await MainActor.run { completion(false) }
      }
    }
  }

  /// Presents the system picker over the Flutter UI. The user
  /// chooses any apps/categories; unchecked ones stay usable.
  static func presentPicker(completion: @escaping (Int) -> Void) {
    guard #available(iOS 16.0, *) else {
      completion(0)
      return
    }
    DispatchQueue.main.async {
      guard let root = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows })
        .first(where: { $0.isKeyWindow })?
        .rootViewController
      else {
        completion(selectedCount)
        return
      }
      let picker = AppLockPickerView(
        initialSelection: loadSelection() ?? FamilyActivitySelection(),
        onDone: { selection in
          saveSelection(selection)
          root.dismiss(animated: true) { completion(selectedCount) }
        },
        onCancel: {
          // QA-C16: cancelling must complete the Dart future
          // with the unchanged count. Previously there was no
          // cancel path and a swipe-dismiss hung it forever.
          root.dismiss(animated: true) { completion(selectedCount) }
        }
      )
      let host = UIHostingController(rootView: picker)
      host.modalPresentationStyle = .formSheet
      // Force an explicit Save/Cancel choice so the completion
      // above always runs exactly once.
      host.isModalInPresentation = true
      root.present(host, animated: true)
    }
  }

  @available(iOS 16.0, *)
  static func applyShield() {
    // Emergency open from the shield sets a bypass until the
    // window ends; do not re-shield during it.
    if let bypass = defaults?.object(forKey: bypassUntilKey) as? NSNumber,
      bypass.doubleValue > Date().timeIntervalSince1970
    {
      return
    }
    guard let selection = loadSelection() else { return }
    let store = ManagedSettingsStore(named: storeName)
    store.shield.applications =
      selection.applicationTokens.isEmpty
      ? nil : selection.applicationTokens
    store.shield.applicationCategories =
      selection.categoryTokens.isEmpty
      ? nil : .specific(selection.categoryTokens)
    store.shield.webDomains =
      selection.webDomainTokens.isEmpty
      ? nil : selection.webDomainTokens
  }

  // MARK: - Simplified flow (Ahmed, 2026-12-26)
  //
  // No on-time/late/success steps. Prayed lifts the shield for
  // the rest of the window and the user simply stays in
  // Masjedy, then opens whichever app they want themselves —
  // we never auto-open the app that was locked. Remind later
  // lifts it for 5 minutes, then a DeviceActivity relock
  // interval re-applies the shield and the same screen repeats.

  /// One-shot: the shield's "Open Masjedy" flagged a pending
  /// in-app lock screen. Returns prayer/theme/remaining, or nil
  /// when nothing is pending or the window already ended.
  static func pendingLockScreen() -> [String: Any]? {
    guard defaults?.bool(forKey: openLockScreenKey) == true else {
      return nil
    }
    defaults?.set(false, forKey: openLockScreenKey)
    let end =
      (defaults?.object(forKey: activeEndKey) as? NSNumber)?
      .doubleValue ?? 0
    let remaining = Int(end - Date().timeIntervalSince1970)
    guard remaining > 0 else { return nil }
    return [
      "prayer": defaults?.string(forKey: activePrayerKey) ?? "asr",
      "theme": defaults?.string(forKey: themeKey) ?? "classic",
      "remainingSeconds": remaining,
      // QA-C10: the in-app lock screen shows the REAL prayer
      // times and a live countdown from these instants, never
      // hard-coded sample times.
      "prayerTimes":
        defaults?.dictionary(forKey: prayerTimesKey) as? [String: String]
        ?? [:],
      "windowStartEpoch":
        (defaults?.object(forKey: activeStartKey) as? NSNumber)?
        .doubleValue ?? 0,
      "windowEndEpoch": end,
    ]
  }

  private static var activeEnd: Date {
    let end =
      (defaults?.object(forKey: activeEndKey) as? NSNumber)?
      .doubleValue ?? Date().timeIntervalSince1970
    return Date(timeIntervalSince1970: end)
  }

  /// Prayed (or emergency): shield lifts until the window ends.
  static func liftForWindow() {
    defaults?.set(activeEnd.timeIntervalSince1970, forKey: bypassUntilKey)
    defaults?.set(false, forKey: openLockScreenKey)
    clearShield()
  }

  /// Remind later: shield lifts for 5 minutes (capped at the
  /// window end), then the monitor re-applies it and the same
  /// lock screen repeats. Each remind-later earns 5 more.
  static func remindLater() {
    let relock = min(
      Date().addingTimeInterval(5 * 60), activeEnd)
    defaults?.set(relock.timeIntervalSince1970, forKey: bypassUntilKey)
    defaults?.set(false, forKey: openLockScreenKey)
    clearShield()
    armRelock(at: relock)
  }

  /// (Re)arms the remind-later relock. Also called after a
  /// schedule sync, whose stopMonitoring() would otherwise kill
  /// a pending relock and the shield would never return.
  static func armRelock(at relock: Date) {
    guard relock < activeEnd, #available(iOS 16.0, *) else { return }
    let prayer = defaults?.string(forKey: activePrayerKey) ?? "asr"
    let name = DeviceActivityName(
      "masjedyAppLockRelock.\(prayer).\(Int(relock.timeIntervalSince1970))")
    startMonitoring(name, start: relock, end: activeEnd)
  }

  /// Starts one DeviceActivity interval, surfacing failures
  /// instead of swallowing them (QA-C7). DeviceActivity may
  /// reject intervals shorter than 15 minutes (5/10-minute lock
  /// durations, the 1-minute test, remind-later relock): on
  /// rejection we retry once with the interval end extended to
  /// 15 minutes so the shield still lifts by itself, and record
  /// `interval_too_short` for the UI to warn that iOS may hold
  /// the shield longer than the chosen duration. Whether Apple
  /// actually rejects <15-minute intervals can only be proven
  /// on a real iPhone — this path is defensive, not verified.
  @available(iOS 16.0, *)
  @discardableResult
  private static func startMonitoring(
    _ name: DeviceActivityName, start: Date, end: Date
  ) -> Bool {
    let calendar = Calendar.current
    func schedule(_ end: Date) -> DeviceActivitySchedule {
      DeviceActivitySchedule(
        intervalStart: calendar.dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: start),
        intervalEnd: calendar.dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: end),
        repeats: false
      )
    }
    do {
      try DeviceActivityCenter().startMonitoring(name, during: schedule(end))
      return true
    } catch {
      let extended = start.addingTimeInterval(15 * 60)
      if end < extended {
        do {
          try DeviceActivityCenter().startMonitoring(
            name, during: schedule(extended))
          recordError("interval_too_short")
          return true
        } catch {
          recordError("device_activity_failed")
          return false
        }
      }
      recordError("device_activity_failed")
      return false
    }
  }

  /// Delete-my-data native clear (QA-C2): stop every schedule,
  /// lift the shield, and remove ALL app-lock App Group state
  /// including the user's app selection. Nothing survives.
  static func clearAll() {
    if #available(iOS 16.0, *) {
      DeviceActivityCenter().stopMonitoring()
    }
    clearShield()
    for key in [
      selectionKey, themeKey, prayerTimesKey, windowsKey,
      activePrayerKey, activeEndKey, activeStartKey,
      bypassUntilKey, openLockScreenKey, includedKey,
      durationKey, enabledKey, lastErrorKey,
    ] {
      defaults?.removeObject(forKey: key)
    }
  }

  static func clearShield() {
    guard #available(iOS 16.0, *) else { return }
    ManagedSettingsStore(named: storeName).clearAllSettings()
  }

  /// Immediate test shield for [minutes], lifted by a one-shot
  /// DeviceActivity schedule (and clearable from the app).
  static func startTestLock(minutes: Int) {
    guard #available(iOS 16.0, *) else { return }
    applyShield()
    let end = Date().addingTimeInterval(
      TimeInterval(max(1, min(minutes, 60)) * 60)
    )
    defaults?.set("asr", forKey: activePrayerKey)
    defaults?.set(Date().timeIntervalSince1970, forKey: activeStartKey)
    defaults?.set(end.timeIntervalSince1970, forKey: activeEndKey)
    // Schedule ONLY the test interval: scheduleWindows() calls
    // stopMonitoring() first, which used to disarm every real
    // prayer window until the next sync.
    recordError(nil)
    startMonitoring(
      DeviceActivityName(
        "masjedyAppLock.test.\(Int(Date().timeIntervalSince1970))"),
      start: Date(), end: end)
  }

  /// Sync contract (QA-C4/C6, mirrored on Android):
  /// - `windowsProvided` false = settings-only sync: rebuild the
  ///   stored windows from the new duration/included prayers and
  ///   re-arm. The old code scheduled the empty list, which
  ///   stopped all monitoring and silently disarmed the lock
  ///   when the user changed any setting and closed the app.
  /// - `windowsProvided` true = replace the stored set (empty
  ///   disarms schedules, keeps enabled flag + selection).
  /// - Windows arrive for ALL five prayers; filtering by
  ///   `includedPrayers` happens here so re-including a prayer
  ///   takes effect immediately.
  /// - enabled=false stops monitoring and lifts the shield but
  ///   keeps selection/settings for re-enable.
  /// Scheduling failures are recorded in `lastError` (QA-C7),
  /// never swallowed.
  static func syncSchedule(
    enabled: Bool,
    windows: [(prayer: String, start: Date, end: Date)],
    theme: String = "classic",
    prayerTimes: [String: String] = [:],
    includedPrayers: [String] = [],
    durationMinutes: Int = 15,
    windowsProvided: Bool = true
  ) {
    // The shield extension reads the chosen theme (and, for the
    // "Today's Prayers" theme, today's times) from the App Group.
    // Apple only lets a shield set background, icon, title,
    // subtitle and buttons, so each theme maps onto those fields.
    let knownThemes = [
      "classic", "lines", "horizon", "dua", "tasbih", "today",
      "mihrab", "midnight", "andalus",
    ]
    defaults?.set(
      knownThemes.contains(theme) ? theme : "classic", forKey: themeKey)
    defaults?.set(enabled, forKey: enabledKey)
    defaults?.set(durationMinutes, forKey: durationKey)
    if !includedPrayers.isEmpty {
      defaults?.set(includedPrayers, forKey: includedKey)
    }
    if !prayerTimes.isEmpty {
      defaults?.set(prayerTimes, forKey: prayerTimesKey)
    }
    if windowsProvided {
      defaults?.set(
        windows.map {
          [
            "prayer": $0.prayer,
            "start": $0.start.timeIntervalSince1970,
            "end": $0.end.timeIntervalSince1970,
          ] as [String: Any]
        },
        forKey: windowsKey
      )
    }
    guard #available(iOS 16.0, *) else { return }
    if !enabled {
      DeviceActivityCenter().stopMonitoring()
      clearShield()
      defaults?.removeObject(forKey: bypassUntilKey)
      defaults?.removeObject(forKey: activePrayerKey)
      defaults?.removeObject(forKey: activeStartKey)
      defaults?.removeObject(forKey: activeEndKey)
      recordError(nil)
      return
    }
    let stored = windowsProvided ? windows : storedWindows()
    if !windowsProvided && stored.isEmpty {
      // Settings-only sync before any prayer sync: nothing is
      // stored to rebuild from. Do NOT stopMonitoring — a test
      // lock may be running — and do not claim protection; the
      // next prayer-time sync arms the real windows.
      return
    }
    let effective = effectiveWindows(
      stored,
      includedPrayers: includedPrayers.isEmpty
        ? (defaults?.stringArray(forKey: includedKey)
          ?? ["fajr", "dhuhr", "asr", "maghrib", "isha"])
        : includedPrayers,
      durationMinutes: durationMinutes
    )
    if effective.isEmpty {
      // Enabled but no windows (replace-empty, or every prayer
      // excluded): disarm schedules and lift any shield.
      DeviceActivityCenter().stopMonitoring()
      clearShield()
      return
    }
    recordError(nil)
    scheduleWindows(effective)
    if let bypass = defaults?.object(forKey: bypassUntilKey) as? NSNumber,
      bypass.doubleValue > Date().timeIntervalSince1970
    {
      armRelock(at: Date(timeIntervalSince1970: bypass.doubleValue))
    }
    // A window already in progress shields immediately (unless
    // bypassed — applyShield checks) and records itself active
    // so the shield/flow screen show real prayer + countdown.
    let now = Date()
    if let current = effective.first(where: { $0.start <= now && now < $0.end }) {
      defaults?.set(current.prayer, forKey: activePrayerKey)
      defaults?.set(current.start.timeIntervalSince1970, forKey: activeStartKey)
      defaults?.set(current.end.timeIntervalSince1970, forKey: activeEndKey)
      applyShield()
    } else if lockActive,
      let activeStart =
        (defaults?.object(forKey: activeStartKey) as? NSNumber)?.doubleValue,
      stored.contains(where: {
        abs($0.start.timeIntervalSince1970 - activeStart) < 2
      })
    {
      // The active window was excluded/removed/shrunk past now
      // by this sync: lift the shield instead of leaving it up
      // with no schedule to clear it. Identified by window
      // start so a test lock is untouched.
      clearShield()
      defaults?.removeObject(forKey: activePrayerKey)
      defaults?.removeObject(forKey: activeStartKey)
      defaults?.removeObject(forKey: activeEndKey)
      defaults?.removeObject(forKey: bypassUntilKey)
    }
  }

  private static func storedWindows()
    -> [(prayer: String, start: Date, end: Date)]
  {
    guard
      let raw = defaults?.array(forKey: windowsKey) as? [[String: Any]]
    else { return [] }
    return raw.compactMap { window in
      guard let start = (window["start"] as? NSNumber)?.doubleValue,
        let end = (window["end"] as? NSNumber)?.doubleValue
      else { return nil }
      return (
        prayer: window["prayer"] as? String ?? "",
        start: Date(timeIntervalSince1970: start),
        end: Date(timeIntervalSince1970: end)
      )
    }
  }

  /// Filter to included prayers, recompute ends from duration,
  /// cap overlaps at the next start (QA-C14: a 60-minute
  /// Maghrib window must not run into Isha — the monitor would
  /// clear the shield at Maghrib's interval end mid-Isha).
  private static func effectiveWindows(
    _ windows: [(prayer: String, start: Date, end: Date)],
    includedPrayers: [String],
    durationMinutes: Int
  ) -> [(prayer: String, start: Date, end: Date)] {
    let included = Set(includedPrayers)
    let duration = TimeInterval(max(1, min(durationMinutes, 120)) * 60)
    let sorted = windows
      .filter { included.contains($0.prayer) }
      .sorted { $0.start < $1.start }
    var result: [(prayer: String, start: Date, end: Date)] = []
    for (index, window) in sorted.enumerated() {
      var end = window.start.addingTimeInterval(duration)
      if index + 1 < sorted.count, end > sorted[index + 1].start {
        end = sorted[index + 1].start
      }
      if end <= window.start { continue }
      result.append((prayer: window.prayer, start: window.start, end: end))
    }
    return result
  }

  @available(iOS 16.0, *)
  private static func scheduleWindows(
    _ windows: [(prayer: String, start: Date, end: Date)]
  ) {
    let center = DeviceActivityCenter()
    center.stopMonitoring()
    // Apple caps DeviceActivity at 20 concurrent schedules;
    // Dart sends an 8-day horizon, so schedule the soonest 20
    // future windows and let the next sync/maintenance roll it.
    let upcoming = windows
      .filter { $0.end > Date() }
      .sorted { $0.start < $1.start }
      .prefix(20)
    for window in upcoming {
      let name = DeviceActivityName(
        "masjedyAppLock.\(window.prayer).\(Int(window.start.timeIntervalSince1970))"
      )
      startMonitoring(
        name, start: max(window.start, Date()), end: window.end)
    }
  }
}

@available(iOS 16.0, *)
private struct AppLockPickerView: View {
  @State private var selection: FamilyActivitySelection
  let onDone: (FamilyActivitySelection) -> Void
  let onCancel: () -> Void

  init(
    initialSelection: FamilyActivitySelection,
    onDone: @escaping (FamilyActivitySelection) -> Void,
    onCancel: @escaping () -> Void
  ) {
    _selection = State(initialValue: initialSelection)
    self.onDone = onDone
    self.onCancel = onCancel
  }

  var body: some View {
    NavigationView {
      FamilyActivityPicker(selection: $selection)
        .navigationTitle(
          Locale.current.language.languageCode?.identifier == "ar"
            ? "اختيار التطبيقات" : "Choose apps"
        )
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(
              Locale.current.language.languageCode?.identifier == "ar"
                ? "إلغاء" : "Cancel"
            ) {
              onCancel()
            }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(
              Locale.current.language.languageCode?.identifier == "ar"
                ? "حفظ" : "Save"
            ) {
              onDone(selection)
            }
          }
        }
    }
  }
}
