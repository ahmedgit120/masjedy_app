import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings

/// Monitor extension: iOS wakes this at each prayer window's
/// start/end (scheduled by AppLockManager in the main app), even
/// when Masjedy is closed. It applies the shield to exactly the
/// apps/categories the user chose in the system picker (opaque
/// tokens stored in the shared App Group) and clears it at the
/// end of the window.
///
/// Add this as a "Device Activity Monitor Extension" target in
/// Xcode (see docs/ios-app-locking.md); it needs the Family
/// Controls entitlement and the same App Group as the app.
class DeviceActivityMonitorExtension: DeviceActivityMonitor {
  private let appGroup = "group.com.example.mosquesApp"
  private let selectionKey = "app_lock_selection_v1"
  private let store = ManagedSettingsStore(
    named: ManagedSettingsStore.Name("masjedyAppLock")
  )

  override func intervalDidStart(for activity: DeviceActivityName) {
    super.intervalDidStart(for: activity)
    // Remind-later relock: the 5-minute opening is over, so the
    // shield returns and the same lock screen repeats. Clear
    // the bypass first or applyShield would skip re-shielding.
    if activity.rawValue.hasPrefix("masjedyAppLockRelock.") {
      UserDefaults(suiteName: appGroup)?
        .removeObject(forKey: "app_lock_bypass_until_v1")
      applyShield()
      return
    }
    // Activity names are "masjedyAppLock.<prayer>.<startEpoch>".
    // Record which prayer is locking so the shield extension can
    // title itself and show the remaining time for the theme.
    let parts = activity.rawValue.split(separator: ".")
    let defaults = UserDefaults(suiteName: appGroup)
    if parts.count >= 3 {
      defaults?.set(String(parts[1]), forKey: "app_lock_active_prayer_v1")
      if let start = Double(parts[2]) {
        defaults?.set(start, forKey: "app_lock_active_start_v1")
      }
      if let windows = defaults?.array(forKey: "app_lock_windows_v1")
        as? [[String: Any]],
        let start = Double(parts[2]),
        let window = windows.first(where: {
          abs((($0["start"] as? NSNumber)?.doubleValue ?? 0) - start) < 2
        }),
        let end = (window["end"] as? NSNumber)?.doubleValue
      {
        defaults?.set(end, forKey: "app_lock_active_end_v1")
      }
    }
    applyShield()
  }

  override func intervalDidEnd(for activity: DeviceActivityName) {
    super.intervalDidEnd(for: activity)
    let defaults = UserDefaults(suiteName: appGroup)
    // QA-C14 overlap guard: if another stored window is active
    // right now (overlapping Maghrib/Isha from an older sync, or
    // a <15-minute interval extended by the manager), this
    // interval ending must not clear the shield mid-window.
    // Adopt the active window and keep shielding.
    let now = Date().timeIntervalSince1970
    if let windows = defaults?.array(forKey: "app_lock_windows_v1")
      as? [[String: Any]],
      // Latest-starting active window wins (stored windows are
      // raw/uncapped, so an earlier overlapping window may also
      // contain `now`).
      let current = windows
        .filter {
          let start = ($0["start"] as? NSNumber)?.doubleValue ?? 0
          let end = ($0["end"] as? NSNumber)?.doubleValue ?? 0
          return start <= now && now < end
        }
        .max(by: {
          (($0["start"] as? NSNumber)?.doubleValue ?? 0)
            < (($1["start"] as? NSNumber)?.doubleValue ?? 0)
        }),
      let end = (current["end"] as? NSNumber)?.doubleValue
    {
      defaults?.set(
        current["prayer"] as? String ?? "",
        forKey: "app_lock_active_prayer_v1")
      if let start = (current["start"] as? NSNumber)?.doubleValue {
        defaults?.set(start, forKey: "app_lock_active_start_v1")
      }
      defaults?.set(end, forKey: "app_lock_active_end_v1")
      applyShield()
      return
    }
    defaults?.removeObject(forKey: "app_lock_active_prayer_v1")
    defaults?.removeObject(forKey: "app_lock_active_start_v1")
    defaults?.removeObject(forKey: "app_lock_active_end_v1")
    store.clearAllSettings()
  }

  private func applyShield() {
    // Emergency open sets a bypass until the window ends.
    let defaults = UserDefaults(suiteName: appGroup)
    if let bypass = defaults?.object(forKey: "app_lock_bypass_until_v1")
      as? NSNumber,
      bypass.doubleValue > Date().timeIntervalSince1970
    {
      return
    }
    guard
      let data = UserDefaults(suiteName: appGroup)?
        .data(forKey: selectionKey),
      let selection = try? JSONDecoder().decode(
        FamilyActivitySelection.self,
        from: data
      )
    else { return }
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
}
