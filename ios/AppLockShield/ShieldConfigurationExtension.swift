import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Shield configuration extension: the Midnight shield Ahmed
/// approved (option 1, 2026-12-27), shown over a chosen app
/// during the prayer window.
///
/// App logo (not a crescent), midnight-navy background,
/// «التطبيق مقفول من قبل تطبيق مسجدي / روح صلي وتعال»
/// ("Locked by Masjedy / Go pray, then come back"), no prayer
/// name and no unlock countdown, on every theme. The primary
/// button «دخول / Enter» opens Masjedy's rich themed lock
/// screen (the preview design; iOS 26.5+ with the 26.5 SDK via
/// `.openParentalControlsApp`, older iOS closes this app and
/// Masjedy presents the rich screen when opened). The
/// secondary button «إغلاق / Close» just closes the shielded
/// app; the lock stays armed. Prayed / remind-later /
/// emergency live on the rich screen inside Masjedy, exactly
/// like the Android shield overlay.
///
/// Unavoidable Apple-template differences vs the Android /
/// Flutter shield (verified 2026-12-29, nothing to fix in
/// code): solid colour instead of the gradient, no rounded
/// logo box, no accent divider, no mosque skyline, Apple
/// fonts/sizes/spacing, primary button shape is Apple's, and
/// Close is plain text with no filled background. The shield
/// is the same Midnight design for all 9 themes; the chosen
/// theme appears on the rich screen after Enter.
class ShieldConfigurationExtension: ShieldConfigurationDataSource {
  // Shared App Group identity (com.masjedy.app family).
  private let appGroup = "group.com.masjedy.app"
  override func configuration(
    shielding application: Application
  ) -> ShieldConfiguration {
    makeConfiguration()
  }

  override func configuration(
    shielding application: Application,
    in category: ActivityCategory
  ) -> ShieldConfiguration {
    makeConfiguration()
  }

  override func configuration(
    shielding webDomain: WebDomain
  ) -> ShieldConfiguration {
    makeConfiguration()
  }

  override func configuration(
    shielding webDomain: WebDomain,
    in category: ActivityCategory
  ) -> ShieldConfiguration {
    makeConfiguration()
  }

  private func makeConfiguration() -> ShieldConfiguration {
    // Masjedy's chosen language, synced into the App Group by
    // Dart — NOT the system locale, or shield and rich screen
    // disagree AR/EN (parity fix 2026-12-29). System language
    // only before the first sync.
    let defaults = UserDefaults(suiteName: appGroup)
    let arabic: Bool
    if let language = defaults?.string(forKey: "app_lock_language_v1") {
      arabic = language == "ar"
    } else {
      arabic =
        Locale.current.language.languageCode?.identifier == "ar"
    }
    // Midnight palette, exact hex from the Flutter shield
    // reference (app_lock_shield_screen.dart): gradient top
    // #071426 (Apple allows one solid colour, no gradient),
    // muted #A9BDD3, accent #0E9488.
    let midnight = UIColor(
      red: CGFloat(0x07) / 255, green: CGFloat(0x14) / 255, blue: CGFloat(0x26) / 255, alpha: 1)
    let muted = UIColor(
      red: CGFloat(0xA9) / 255, green: CGFloat(0xBD) / 255, blue: CGFloat(0xD3) / 255, alpha: 1)
    let accent = UIColor(
      red: CGFloat(0x0E) / 255, green: CGFloat(0x94) / 255, blue: CGFloat(0x88) / 255, alpha: 1)

    return ShieldConfiguration(
      // No blur: .systemMaterialDark tinted the midnight
      // colour toward grey; the approved mockup is solid.
      backgroundBlurStyle: nil,
      backgroundColor: midnight,
      // The Masjedy app logo from this extension's asset
      // catalog, not an SF Symbol crescent (Ahmed, 2026-12-27).
      icon: UIImage(named: "MasjedyLogo"),
      title: ShieldConfiguration.Label(
        text: arabic
          ? "التطبيق مقفول من قبل تطبيق مسجدي"
          : "Locked by Masjedy",
        color: .white
      ),
      subtitle: ShieldConfiguration.Label(
        text: arabic ? "روح صلي وتعال" : "Go pray, then come back",
        color: muted
      ),
      primaryButtonLabel: ShieldConfiguration.Label(
        text: arabic ? "دخول" : "Enter",
        color: .white
      ),
      primaryButtonBackgroundColor: accent,
      secondaryButtonLabel: ShieldConfiguration.Label(
        text: arabic ? "إغلاق" : "Close",
        color: muted
      )
    )
  }
}
