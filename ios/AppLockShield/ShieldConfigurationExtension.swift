import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Shield configuration extension: customizes the lock screen iOS
/// shows over a chosen app during the prayer window.
///
/// The user picks one of nine lock themes in Masjedy. Every theme
/// is built ONLY from fields Apple's shield can render —
/// background color/blur, one icon, a title, a subtitle, a
/// primary button and a secondary button — so the in-app preview
/// is what iPhone actually shows (no custom layout, illustration,
/// progress ring, or interactive tasbih; the tasbih theme asks
/// for 3 of each dhikr as subtitle text). Android draws a richer
/// version of the same theme in its overlay. The primary button
/// closes the shielded app; the secondary button is the red
/// "Emergency open" on every theme, handled by the shield action
/// extension, which clears the shield for this window.
///
/// Add this as a "Shield Configuration Extension" target in Xcode
/// (see docs/ios-app-locking.md); it needs the Family Controls
/// entitlement and the same App Group as the app, which is how the
/// chosen theme reaches this extension.
class ShieldConfigurationExtension: ShieldConfigurationDataSource {
  private let appGroup = "group.com.example.mosquesApp"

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
    let defaults = UserDefaults(suiteName: appGroup)
    let theme = defaults?.string(forKey: "app_lock_theme_v1") ?? "classic"
    let prayer = defaults?.string(forKey: "app_lock_active_prayer_v1") ?? ""
    let arabic =
      Locale.current.language.languageCode?.identifier == "ar"

    let teal = UIColor(red: 0.04, green: 0.17, blue: 0.20, alpha: 1)
    let mint = UIColor(red: 0.56, green: 0.89, blue: 0.83, alpha: 1)
    let gold = UIColor(red: 0.85, green: 0.64, blue: 0.25, alpha: 1)
    let accent = UIColor(red: 0.08, green: 0.57, blue: 0.48, alpha: 1)

    let prayerNamesAr = [
      "fajr": "الفجر", "dhuhr": "الظهر", "asr": "العصر",
      "maghrib": "المغرب", "isha": "العشاء",
    ]
    let prayerNamesEn = [
      "fajr": "Fajr", "dhuhr": "Dhuhr", "asr": "Asr",
      "maghrib": "Maghrib", "isha": "Isha",
    ]
    let prayerName =
      (arabic ? prayerNamesAr : prayerNamesEn)[prayer]
      ?? (arabic ? "وقت الصلاة" : "Prayer time")

    var remaining = ""
    if let end = defaults?.object(forKey: "app_lock_active_end_v1")
      as? NSNumber
    {
      let seconds = max(0, Int(end.doubleValue - Date().timeIntervalSince1970))
      if seconds > 0 {
        let clock = String(format: "%d:%02d", seconds / 60, seconds % 60)
        remaining =
          arabic ? "\nيُفتح بعد \(clock)" : "\nUnlocks in \(clock)"
      }
    }

    // Short lines only: a long subtitle crowds/truncates against
    // Apple's buttons (Ahmed, 2026-12-26: text was wrong and the
    // button ran over it). Remaining time + at most two short
    // theme lines; the rich design itself is the in-app screen.
    let lockedLine =
      arabic
      ? "مقفول لحد ما تخلص صلاتك. تقبل الله منك."
      : "Locked until you finish your prayer."

    let background: UIColor
    let iconName: String
    let subtitle: String
    // Ahmed 2026-12-26: crescent icon on every theme.
    // SF Symbols has no mosque symbol, so moon.stars.fill
    // (crescent + stars) is the closest native icon.
    switch theme {
    case "lines":
      background = teal
      iconName = "moon.stars.fill"
      subtitle = lockedLine
    case "horizon":
      background = UIColor(red: 0.10, green: 0.32, blue: 0.36, alpha: 1)
      iconName = "moon.stars.fill"
      subtitle = lockedLine
    case "dua":
      background = teal
      iconName = "moon.stars.fill"
      subtitle =
        "اللَّهُمَّ أَصْلِحْ لِي دِينِي الَّذِي هُوَ عِصْمَةُ أَمْرِي\n"
        + (arabic ? "صحيح مسلم" : "Sahih Muslim")
    case "tasbih":
      background = teal
      iconName = "moon.stars.fill"
      subtitle =
        "أَسْتَغْفِرُ الله ×3 · سُبْحَانَ الله ×3\n"
        + "الْحَمْدُ لِلَّه ×3 · اللهُ أَكْبَر ×3"
    case "today":
      background = teal
      iconName = "moon.stars.fill"
      let times =
        defaults?.dictionary(forKey: "app_lock_prayer_times_v1")
        as? [String: String] ?? [:]
      let order = ["fajr", "dhuhr", "asr", "maghrib", "isha"]
      let cells = order.compactMap { name -> String? in
        guard let time = times[name] else { return nil }
        let label = (arabic ? prayerNamesAr : prayerNamesEn)[name] ?? name
        return "\(name == prayer ? "• " : "")\(label) \(time)"
      }
      // Two per line (3 lines max) so Apple's buttons keep
      // clear space below the text.
      let lines = stride(from: 0, to: cells.count, by: 2).map {
        cells[$0..<min($0 + 2, cells.count)].joined(separator: " · ")
      }
      subtitle =
        (lines.isEmpty ? lockedLine : lines.joined(separator: "\n"))
    case "mihrab":
      background = UIColor(red: 0.03, green: 0.09, blue: 0.17, alpha: 1)
      iconName = "moon.stars.fill"
      subtitle =
        "﴿ إِنَّ الصَّلَاةَ كَانَتْ عَلَى الْمُؤْمِنِينَ "
        + "كِتَابًا مَّوْقُوتًا ﴾\n"
        + (arabic ? "النساء · 103" : "An-Nisa · 103")
    case "midnight":
      background = .black
      iconName = "moon.stars.fill"
      subtitle =
        arabic
        ? "اترك الهاتف وصلِّ على مهل\n«أرحنا بها يا بلال»"
        : "Leave the phone and pray in peace"
    case "andalus":
      background = UIColor(red: 0.97, green: 0.94, blue: 0.85, alpha: 1)
      iconName = "moon.stars.fill"
      subtitle =
        "اللَّهُمَّ أَعِنِّي عَلَى ذِكْرِكَ وَشُكْرِكَ\n"
        + "وَحُسْنِ عِبَادَتِكَ"
    default:  // classic
      background = .black
      iconName = "moon.stars.fill"
      subtitle = lockedLine
    }

    return ShieldConfiguration(
      backgroundBlurStyle: .systemMaterialDark,
      backgroundColor: background,
      icon: UIImage(systemName: iconName),
      title: ShieldConfiguration.Label(
        text: arabic
          ? "\(prayerName) — حان وقت الصلاة"
          : "\(prayerName) — It's time to pray",
        color: theme == "andalus"
          ? UIColor(red: 0.07, green: 0.23, blue: 0.29, alpha: 1)
          : theme == "classic" || theme == "mihrab" || theme == "midnight"
          ? gold : mint
      ),
      subtitle: ShieldConfiguration.Label(
        // Time left first, like Ahmed's reference design, then
        // the theme body — both inside Apple's subtitle field.
        text: remaining.isEmpty
            ? subtitle
            : remaining.trimmingCharacters(in: .whitespacesAndNewlines)
                + "\n" + subtitle,
        color: theme == "andalus"
          ? UIColor(red: 0.07, green: 0.23, blue: 0.29, alpha: 1)
          : .white
      ),
      primaryButtonLabel: ShieldConfiguration.Label(
        // Opens Masjedy's rich lock screen on iOS 26.5+
        // (.openParentalControlsApp, the FivePrayer model);
        // on older iOS Apple only lets it close this app.
        text: arabic ? "افتح مسجدي" : "Open Masjedy",
        color: theme == "mihrab" || theme == "midnight"
          ? .black : .white
      ),
      primaryButtonBackgroundColor: theme == "mihrab"
        ? gold
        : theme == "midnight" ? .white : accent,
      // Emergency open on EVERY theme: plain red TEXT, not a
      // button (Ahmed, 2026-12-26) — which is exactly what
      // Apple's secondary label is: text only, no background.
      // The shield action extension clears the shield on press.
      secondaryButtonLabel: ShieldConfiguration.Label(
        text: arabic ? "فتح للطوارئ" : "Emergency open",
        color: UIColor(red: 0.88, green: 0.32, blue: 0.32, alpha: 1)
      )
    )
  }
}
