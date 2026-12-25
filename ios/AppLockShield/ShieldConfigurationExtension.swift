import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Shield configuration extension: customizes the lock screen iOS
/// shows over a chosen app during the prayer window. The primary
/// button closes the shielded app (Apple does not allow opening
/// Masjedy directly from the shield).
///
/// Add this as a "Shield Configuration Extension" target in Xcode
/// (see docs/ios-app-locking.md); it needs the Family Controls
/// entitlement and the same App Group as the app.
class ShieldConfigurationExtension: ShieldConfigurationDataSource {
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
    return ShieldConfiguration(
      backgroundBlurStyle: .systemMaterialDark,
      backgroundColor: UIColor(red: 0.04, green: 0.11, blue: 0.18, alpha: 1),
      icon: UIImage(systemName: "lock.fill"),
      title: ShieldConfiguration.Label(
        text: arabic ? "وقت الصلاة" : "Prayer time",
        color: UIColor(red: 0.85, green: 0.64, blue: 0.25, alpha: 1)
      ),
      subtitle: ShieldConfiguration.Label(
        text: arabic
          ? "التطبيق ده مقفول لحد ما تخلص صلاتك. تقبل الله منك."
          : "This app is locked until you finish your prayer. "
            + "May Allah accept it from you.",
        color: .white
      ),
      primaryButtonLabel: ShieldConfiguration.Label(
        text: arabic ? "حاضر، هصلي" : "OK, I will pray",
        color: .black
      ),
      primaryButtonBackgroundColor: UIColor(
        red: 0.85, green: 0.64, blue: 0.25, alpha: 1
      )
    )
  }
}
