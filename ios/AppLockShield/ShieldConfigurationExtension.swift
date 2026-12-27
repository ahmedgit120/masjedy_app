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
    let arabic =
      Locale.current.language.languageCode?.identifier == "ar"
    // Midnight palette from the approved mockup.
    let midnight = UIColor(red: 0.02, green: 0.06, blue: 0.11, alpha: 1)
    let muted = UIColor(red: 0.66, green: 0.74, blue: 0.83, alpha: 1)
    let accent = UIColor(red: 0.05, green: 0.58, blue: 0.53, alpha: 1)

    return ShieldConfiguration(
      backgroundBlurStyle: .systemMaterialDark,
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
