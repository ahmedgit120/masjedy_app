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
        initialSelection: loadSelection() ?? FamilyActivitySelection()
      ) { selection in
        saveSelection(selection)
        root.dismiss(animated: true) { completion(selectedCount) }
      }
      let host = UIHostingController(rootView: picker)
      host.modalPresentationStyle = .formSheet
      root.present(host, animated: true)
    }
  }

  @available(iOS 16.0, *)
  static func applyShield() {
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
    scheduleWindows([
      (prayer: "test", start: Date(), end: end)
    ])
  }

  /// (Re)schedules one DeviceActivity monitor per upcoming prayer
  /// window. Prayer times change daily, so schedules are
  /// non-repeating and refreshed whenever Masjedy recomputes
  /// times. The monitor extension applies the shield at
  /// interval start and clears it at interval end.
  static func syncSchedule(
    enabled: Bool,
    windows: [(prayer: String, start: Date, end: Date)]
  ) {
    guard #available(iOS 16.0, *) else { return }
    if !enabled {
      DeviceActivityCenter().stopMonitoring()
      clearShield()
      return
    }
    scheduleWindows(windows)
    // A window already in progress shields immediately.
    let now = Date()
    if windows.contains(where: { $0.start <= now && now < $0.end }) {
      applyShield()
    }
  }

  @available(iOS 16.0, *)
  private static func scheduleWindows(
    _ windows: [(prayer: String, start: Date, end: Date)]
  ) {
    let center = DeviceActivityCenter()
    center.stopMonitoring()
    let calendar = Calendar.current
    for window in windows where window.end > Date() {
      let startComponents = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second],
        from: max(window.start, Date())
      )
      let endComponents = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second],
        from: window.end
      )
      let schedule = DeviceActivitySchedule(
        intervalStart: startComponents,
        intervalEnd: endComponents,
        repeats: false
      )
      let name = DeviceActivityName(
        "masjedyAppLock.\(window.prayer).\(Int(window.start.timeIntervalSince1970))"
      )
      try? center.startMonitoring(name, during: schedule)
    }
  }
}

@available(iOS 16.0, *)
private struct AppLockPickerView: View {
  @State private var selection: FamilyActivitySelection
  let onDone: (FamilyActivitySelection) -> Void

  init(
    initialSelection: FamilyActivitySelection,
    onDone: @escaping (FamilyActivitySelection) -> Void
  ) {
    _selection = State(initialValue: initialSelection)
    self.onDone = onDone
  }

  var body: some View {
    NavigationView {
      FamilyActivityPicker(selection: $selection)
        .navigationTitle(
          Locale.current.language.languageCode?.identifier == "ar"
            ? "اختيار التطبيقات" : "Choose apps"
        )
        .toolbar {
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
