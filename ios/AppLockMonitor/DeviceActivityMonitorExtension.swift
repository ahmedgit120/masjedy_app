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
    applyShield()
  }

  override func intervalDidEnd(for activity: DeviceActivityName) {
    super.intervalDidEnd(for: activity)
    store.clearAllSettings()
  }

  private func applyShield() {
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
