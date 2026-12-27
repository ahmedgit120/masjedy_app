import Foundation
import ManagedSettings

/// Shield action extension: handles the two shield buttons.
///
/// - Primary ("دخول / Enter"): with an iOS 26.5 SDK build (see
///   below) returns `.openParentalControlsApp` on iOS 26.5+ so
///   the system opens Masjedy on its rich lock screen (the
///   preview design, like FivePrayer); on older iOS Apple only
///   allows closing the shielded app, and the shield label says
///   "Close" there instead of overpromising.
/// - Secondary ("إغلاق / Close"): closes the shielded app
///   only; the shield stays armed and no bypass is recorded.
///   Emergency open lives on the rich screen inside Masjedy.
///
/// SDK gate: `.openParentalControlsApp` only exists in the
/// iOS 26.5 SDK; a runtime `#available` check does not make it
/// compile on older Xcode. Swift has no SDK-version condition,
/// so the symbol is behind the `MASJEDY_IOS_26_5_SDK` compilation
/// condition, OFF by default: the target compiles on older Xcode
/// with the `.close` fallback. On a Mac whose Xcode ships the
/// iOS 26.5 SDK, add `MASJEDY_IOS_26_5_SDK` to this target's
/// SWIFT_ACTIVE_COMPILATION_CONDITIONS (ios/SIGNING.md) to enable
/// opening Masjedy from the shield. Not yet verified on a real
/// iPhone (needs Mac/Xcode + Apple's Family Controls approval
/// for TestFlight).
class ShieldActionExtension: ShieldActionDelegate {
  private let appGroup = "group.com.masjedy.app"
  private let store = ManagedSettingsStore(
    named: ManagedSettingsStore.Name("masjedyAppLock")
  )

  private func handle(
    _ action: ShieldAction,
    completionHandler: @escaping (ShieldActionResponse) -> Void
  ) {
    let defaults = UserDefaults(suiteName: appGroup)
    switch action {
    case .secondaryButtonPressed:
      // «إغلاق / Close» (Ahmed, 2026-12-27): just close the
      // shielded app. The shield stays armed, no bypass is
      // recorded, and emergency lives on Masjedy's rich screen.
      defaults?.set(false, forKey: "app_lock_open_lock_screen_v1")
      _ = defaults?.synchronize()
      completionHandler(.close)
    case .primaryButtonPressed:
      // Flag for the app to present the rich lock screen, only
      // while the window is actually fresh.
      let now = Date().timeIntervalSince1970
      let start =
        (defaults?.object(forKey: "app_lock_active_start_v1")
          as? NSNumber)?.doubleValue ?? 0
      let end =
        (defaults?.object(forKey: "app_lock_active_end_v1")
          as? NSNumber)?.doubleValue ?? 0
      if start <= now && now < end {
        defaults?.set(true, forKey: "app_lock_open_lock_screen_v1")
        _ = defaults?.synchronize()
      }
      #if MASJEDY_IOS_26_5_SDK
        if #available(iOS 26.5, *) {
          completionHandler(.openParentalControlsApp)
        } else {
          completionHandler(.close)
        }
      #else
        completionHandler(.close)
      #endif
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
