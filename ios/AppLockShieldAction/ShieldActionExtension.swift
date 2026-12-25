import Foundation
import ManagedSettings

/// Shield action extension: handles the two shield buttons.
///
/// - Primary ("Open Masjedy"): on iOS 26.5+ returns
///   .openParentalControlsApp so the system opens Masjedy on its
///   rich lock screen (the preview design, like FivePrayer);
///   on older iOS Apple only allows closing the shielded app.
/// - Secondary ("Emergency open", red TEXT, on every theme):
///   clears
///   the shield for the rest of this window and records a bypass
///   in the App Group so the app/monitor do not re-apply it
///   before the window ends.
///
/// Add this as a "Shield Action Extension" target in Xcode (see
/// docs/ios-app-locking.md); it needs the Family Controls
/// entitlement and the same App Group as the app. Not yet
/// verified on a real iPhone (needs Mac/Xcode + Apple's Family
/// Controls approval for TestFlight).
class ShieldActionExtension: ShieldActionDelegate {
  private let appGroup = "group.com.example.mosquesApp"
  private let store = ManagedSettingsStore(
    named: ManagedSettingsStore.Name("masjedyAppLock")
  )

  private func handle(
    _ action: ShieldAction,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    switch action {
    case .secondaryButtonPressed:
      // Emergency open: lift the shield until this window ends.
      let defaults = UserDefaults(suiteName: appGroup)
      let end =
        (defaults?.object(forKey: "app_lock_active_end_v1") as? NSNumber)?
        .doubleValue ?? Date().timeIntervalSince1970
      defaults?.set(end, forKey: "app_lock_bypass_until_v1")
      store.clearAllSettings()
      completionHandler(.close)
    case .primaryButtonPressed:
      // Flag for the app to present the rich lock screen.
      UserDefaults(suiteName: appGroup)?
        .set(true, forKey: "app_lock_open_lock_screen_v1")
      if #available(iOS 26.5, *) {
        completionHandler(.openParentalControlsApp)
      } else {
        completionHandler(.close)
      }
    default:
      completionHandler(.close)
    }
  }

  override func handle(
    action: ShieldAction,
    for application: ApplicationToken,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    handle(action, completionHandler: completionHandler)
  }

  override func handle(
    action: ShieldAction,
    for webDomain: WebDomainToken,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    handle(action, completionHandler: completionHandler)
  }

  override func handle(
    action: ShieldAction,
    for category: ActivityCategoryToken,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    handle(action, completionHandler: completionHandler)
  }
}
