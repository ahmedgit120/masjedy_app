import DeviceActivity
import FamilyControls
import Foundation
import ManagedSettings
import SwiftUI
import UIKit
import WidgetKit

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
/// approval for the app and each extension (see ios/SIGNING.md).
/// Until then this compiles and runs in development builds with a
/// provisioned App ID. Nothing here is verified on a real iPhone
/// yet; DeviceActivity delivery semantics (past starts, the
/// 15-minute minimum, the 20-activity cap) need device proof.
///
/// State model (2026-12-26 pre-build audit fixes):
/// - `windowsKey` stores EFFECTIVE windows only (included prayers,
///   duration applied, overlaps capped). It is the single source
///   the monitor extension and shield read; raw all-prayer windows
///   live under `rawWindowsKey` solely so a settings-only sync can
///   rebuild effective windows without a prayer-time reload.
/// - An explicitly empty included-prayer set means "lock nothing"
///   and is persisted as empty, never treated as "absent".
/// - At most 18 prayer activities are scheduled; one slot is
///   reserved for the remind-later relock and one for the test
///   lock, so Apple's 20-activity cap cannot starve either. The
///   monitor tops up prayer activities from the stored effective
///   horizon as intervals end (chaining past the first 18).
/// - A bypass is tagged with its kind (prayed/emergency/remind)
///   and the window it belongs to, so extending the duration
///   extends a prayed/emergency bypass to the new window end and
///   a stale action can never clear a later window.
/// - The test lock snapshots and restores the real active/bypass
///   state and uses a neutral "test" label, never a prayer name.
enum AppLockManager {
  static let appGroup = "group.com.masjedy.app"
  static let selectionKey = "app_lock_selection_v1"
  static let themeKey = "app_lock_theme_v1"
  /// Masjedy's chosen language ("ar"/"en") for the shield:
  /// the extension cannot read the app's standard defaults,
  /// so Dart syncs it into the App Group (parity 2026-12-29).
  static let languageKey = "app_lock_language_v1"
  static let prayerTimesKey = "app_lock_prayer_times_v1"
  static let prayerTimesDateKey = "app_lock_prayer_times_date_v1"
  /// EFFECTIVE windows (single source for monitor/shield).
  static let windowsKey = "app_lock_windows_v1"
  /// Raw all-prayer windows as sent by Dart (rebuild source).
  static let rawWindowsKey = "app_lock_raw_windows_v1"
  /// True once Dart has ever provided windows (including an
  /// explicit empty set). Distinguishes "user deselected every
  /// prayer / no windows" (disarm silently) from "enabled before
  /// any prayer sync reached native" (`windows_not_synced`).
  /// Legacy installs have no flag; a present raw-windows key
  /// (even an empty array) also counts as synced.
  static let windowsSyncedKey = "app_lock_windows_synced_v1"
  static let activePrayerKey = "app_lock_active_prayer_v1"
  static let activeEndKey = "app_lock_active_end_v1"
  static let activeStartKey = "app_lock_active_start_v1"
  static let bypassUntilKey = "app_lock_bypass_until_v1"
  static let bypassKindKey = "app_lock_bypass_kind_v1"
  static let bypassWindowStartKey = "app_lock_bypass_window_start_v1"
  static let bypassWindowEndKey = "app_lock_bypass_window_end_v1"
  static let openLockScreenKey = "app_lock_open_lock_screen_v1"
  static let includedKey = "app_lock_included_prayers_v1"
  static let durationKey = "app_lock_duration_v1"
  static let enabledKey = "app_lock_enabled_v1"
  static let armedUntilKey = "app_lock_armed_until_v1"
  static let testActiveKey = "app_lock_test_active_v1"
  static let testEndKey = "app_lock_test_end_v1"
  static let testSnapshotPrefix = "app_lock_test_snapshot_"
  static let timeZoneChangedKey = "app_lock_tz_changed_v1"
  static let widgetPayloadKey = "widget_payload_v1"
  /// Last native scheduling error code, surfaced to Dart via
  /// status instead of being swallowed by `try?`.
  static let lastErrorKey = "app_lock_last_error_v1"

  /// Apple caps DeviceActivity at 20 concurrent activities.
  /// Reserve one slot for relock and one for the test lock.
  static let maxPrayerActivities = 18
  static let allPrayers = ["fajr", "dhuhr", "asr", "maghrib", "isha"]

  /// True when Masjedy's own language is Arabic (synced into
  /// the App Group); falls back to the system language before
  /// the first sync. Shield + picker must match the rich
  /// screen's language, not the system's.
  static var isArabic: Bool {
    if let language = defaults?.string(forKey: languageKey) {
      return language == "ar"
    }
    // Locale.language is iOS 16+; Runner deploys to iOS 15,
    // so the ungated call would not compile. languageCode is
    // deprecated on iOS 16+ but available on every target OS.
    return Locale.current.languageCode == "ar"
  }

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

  // ManagedSettingsStore.Name / init(named:) are iOS 16+;
  // Runner deploys to iOS 15, so the stored property itself
  // must be availability-gated (every use already sits behind
  // a guard or in an @available(iOS 16.0, *) function).
  @available(iOS 16.0, *)
  static let storeName = ManagedSettingsStore.Name("masjedyAppLock")

  private static var defaults: UserDefaults? {
    UserDefaults(suiteName: appGroup)
  }

  /// Cross-process visibility: shield/monitor extensions read the
  /// App Group from other processes, so flush after writes they
  /// must observe immediately. `synchronize()` is deprecated but
  /// still the only explicit flush; harmless if it no-ops.
  static func flushDefaults() {
    _ = defaults?.synchronize()
  }

  // MARK: - Authorization (tri-state)

  /// "approved" | "denied" | "notDetermined" | "unsupported" |
  /// "approvedWithDataAccess" (future/unknown approved variants).
  static var authorizationState: String {
    guard #available(iOS 16.0, *) else { return "unsupported" }
    switch AuthorizationCenter.shared.authorizationStatus {
    case .approved:
      return "approved"
    case .denied:
      return "denied"
    case .notDetermined:
      return "notDetermined"
    @unknown default:
      // e.g. iOS 26.4 `.approvedWithDataAccess`, which older SDKs
      // do not know. An unknown future case is an approval
      // variant, not a denial; treating it as denied would break
      // locking after an OS update. Compile-safe on any SDK.
      return "approvedWithDataAccess"
    }
  }

  /// Canonical Dart contract (2026-12-26): `supported` Bool
  /// (iOS 16+ Screen Time lock available), `testLockActive`
  /// Bool, error code `unsupported_ios` (never
  /// `unsupported_os`). `testActive` is sent as a temporary
  /// alias of `testLockActive` for the current Dart reader;
  /// Dart should migrate to the canonical keys and the alias
  /// can then be dropped.
  static var isSupported: Bool {
    if #available(iOS 16.0, *) { return true }
    return false
  }

  static var statusPayload: [String: Any] {
    [
      "platform": "ios",
      "supported": isSupported,
      "usageAccess": false,
      "overlay": false,
      "screenTimeAuthorized": isAuthorized,
      // Tri-state: approved | denied | notDetermined |
      // unsupported | approvedWithDataAccess.
      "screenTimeAuthorization": authorizationState,
      "selectedCount": selectedCount,
      "lockActive": lockActive,
      "testLockActive": testLockActive,
      // Temporary alias for the current Dart reader.
      "testActive": testLockActive,
      // Epoch seconds of the latest end among prayer activities
      // actually scheduled (monitor tops up beyond this from
      // the stored horizon); 0 when nothing is armed. Written
      // on every arm/disarm path, removed when disarmed.
      "armedUntilEpoch": armedUntilEpoch,
      // Full stored horizon end (60-day window set the monitor
      // chains through); armedUntil alone only covers the
      // soonest 18 activities Apple lets us arm at once.
      "storedUntilEpoch": storedUntilEpoch,
      "timeZoneChanged": timeZoneChanged,
      // Explicit NSNull: a boxed nil Optional in [String: Any]
      // is not a value Flutter's codec can encode reliably.
      "lastError": lastError ?? NSNull(),
    ]
  }

  static var isAuthorized: Bool {
    authorizationState == "approved"
      || authorizationState == "approvedWithDataAccess"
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
      || store.shield.webDomains != nil
      || store.shield.webDomainCategories != nil
  }

  static var testLockActive: Bool {
    guard defaults?.bool(forKey: testActiveKey) == true,
      let end = (defaults?.object(forKey: testEndKey) as? NSNumber)?
        .doubleValue
    else { return false }
    return end > Date().timeIntervalSince1970
  }

  static var armedUntilEpoch: Double {
    (defaults?.object(forKey: armedUntilKey) as? NSNumber)?
      .doubleValue ?? 0
  }

  /// Last end among stored EFFECTIVE windows: coverage the
  /// monitor will chain through without the app opening.
  static var storedUntilEpoch: Double {
    storedWindows(key: windowsKey)
      .map { $0.end.timeIntervalSince1970 }
      .max() ?? 0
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
      flushDefaults()
    }
  }

  static func requestAuthorization(
    completion: @escaping (Bool) -> Void
  ) {
    guard #available(iOS 16.0, *) else {
      recordError("unsupported_ios")
      completion(false)
      return
    }
    Task {
      do {
        try await AuthorizationCenter.shared.requestAuthorization(
          for: .individual
        )
      } catch {
        // Denied (or previously denied: iOS will not re-prompt).
        // Status exposes the tri-state so Dart can explain and
        // offer the Settings deep link instead of a dead end.
        recordError("screen_time_not_authorized")
      }
      await MainActor.run {
        if isAuthorized {
          // First grant must arm immediately from stored windows;
          // the user should not have to wait for the next prayer
          // sync after enabling + picking + granting.
          resyncStored()
        }
        completion(isAuthorized)
      }
    }
  }

  /// Opens Masjedy's page in iOS Settings, where a denied Screen
  /// Time authorization can be changed (re-requesting in-app does
  /// not re-prompt after a denial).
  static func openSystemSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString)
    else { return }
    DispatchQueue.main.async {
      UIApplication.shared.open(url)
    }
  }

  // MARK: - Picker (once-only, topmost)

  private static var pickerPresenting = false

  /// Presents the system picker over the Flutter UI. The user
  /// chooses any apps/categories; unchecked ones stay usable.
  /// Completion runs exactly once, from the topmost view
  /// controller, and a second request while presenting completes
  /// immediately with the current count instead of stacking.
  static func presentPicker(completion: @escaping (Int) -> Void) {
    guard #available(iOS 16.0, *) else {
      recordError("unsupported_ios")
      completion(0)
      return
    }
    DispatchQueue.main.async {
      if pickerPresenting {
        completion(selectedCount)
        return
      }
      guard let top = topmostViewController() else {
        recordError("picker_unavailable")
        completion(selectedCount)
        return
      }
      pickerPresenting = true
      var completed = false
      func finish(_ count: Int) {
        if completed { return }
        completed = true
        pickerPresenting = false
        completion(count)
      }
      let picker = AppLockPickerView(
        initialSelection: loadSelection() ?? FamilyActivitySelection(),
        onDone: { selection in
          saveSelection(selection)
          top.dismiss(animated: true) {
            // Picker changes must reach an active shield now:
            // added apps shield, removed apps unshield. Re-arm
            // from stored windows (also covers first enable,
            // where the picker is the last setup step).
            resyncStored()
            finish(selectedCount)
          }
        },
        onCancel: {
          top.dismiss(animated: true) { finish(selectedCount) }
        }
      )
      let host = UIHostingController(rootView: picker)
      host.modalPresentationStyle = .formSheet
      // Force an explicit Save/Cancel choice so the completion
      // above always runs exactly once.
      host.isModalInPresentation = true
      top.present(host, animated: true)
    }
  }

  private static func topmostViewController() -> UIViewController? {
    let root = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .flatMap({ $0.windows })
      .first(where: { $0.isKeyWindow })?
      .rootViewController
    var top = root
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  // MARK: - Shield

  @available(iOS 16.0, *)
  static func applyShield() {
    // A bypass for the CURRENT window (prayed/emergency/remind)
    // must not re-shield. A bypass tagged for another window is
    // stale and does not block this window.
    if bypassAppliesToActiveWindow() {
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
    // Category picks must also shield web domains in those
    // categories, not only apps.
    store.shield.webDomainCategories =
      selection.categoryTokens.isEmpty
      ? nil : .specific(selection.categoryTokens)
  }

  static func clearShield() {
    guard #available(iOS 16.0, *) else { return }
    ManagedSettingsStore(named: storeName).clearAllSettings()
  }

  /// True when a live bypass belongs to the active window (or to
  /// the test lock). Untagged legacy bypasses are honoured only
  /// while the active window is fresh.
  private static func bypassAppliesToActiveWindow() -> Bool {
    guard let bypass = defaults?.object(forKey: bypassUntilKey)
      as? NSNumber,
      bypass.doubleValue > Date().timeIntervalSince1970
    else { return false }
    guard let taggedStart = defaults?
      .object(forKey: bypassWindowStartKey) as? NSNumber
    else {
      return activeWindowIsFresh()
    }
    let activeStart =
      (defaults?.object(forKey: activeStartKey) as? NSNumber)?
      .doubleValue ?? -1
    return abs(taggedStart.doubleValue - activeStart) < 2
  }

  private static func activeWindowIsFresh() -> Bool {
    let now = Date().timeIntervalSince1970
    let start =
      (defaults?.object(forKey: activeStartKey) as? NSNumber)?
      .doubleValue ?? 0
    let end =
      (defaults?.object(forKey: activeEndKey) as? NSNumber)?
      .doubleValue ?? 0
    return start <= now && now < end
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
  /// when nothing is pending or the window already ended (a stale
  /// flag is cleared, never popped into a later window).
  /// `peek` leaves the flag in place so Dart can consume it only
  /// after its navigator is ready, then call
  /// `acknowledgePendingLockScreen()`. Default consumes, as
  /// before, for the current Dart caller.
  static func pendingLockScreen(peek: Bool = false) -> [String: Any]? {
    guard defaults?.bool(forKey: openLockScreenKey) == true else {
      return nil
    }
    let end =
      (defaults?.object(forKey: activeEndKey) as? NSNumber)?
      .doubleValue ?? 0
    let remaining = Int(end - Date().timeIntervalSince1970)
    guard remaining > 0, activeWindowIsFresh() else {
      defaults?.set(false, forKey: openLockScreenKey)
      flushDefaults()
      return nil
    }
    if !peek {
      defaults?.set(false, forKey: openLockScreenKey)
      flushDefaults()
    }
    return [
      "prayer": defaults?.string(forKey: activePrayerKey) ?? "test",
      "theme": defaults?.string(forKey: themeKey) ?? "classic",
      "remainingSeconds": remaining,
      // The in-app lock screen shows the REAL prayer times and a
      // live countdown from these instants, never hard-coded
      // sample times. Times are only handed over when they were
      // stamped today, never yesterday's table.
      "prayerTimes": todaysPrayerTimes(),
      "windowStartEpoch":
        (defaults?.object(forKey: activeStartKey) as? NSNumber)?
        .doubleValue ?? 0,
      "windowEndEpoch": end,
    ]
  }

  static func acknowledgePendingLockScreen() {
    defaults?.set(false, forKey: openLockScreenKey)
    flushDefaults()
  }

  private static func todaysPrayerTimes() -> [String: String] {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    guard defaults?.string(forKey: prayerTimesDateKey)
      == formatter.string(from: Date())
    else { return [:] }
    return defaults?.dictionary(forKey: prayerTimesKey)
      as? [String: String] ?? [:]
  }

  private static var activeEnd: Date {
    let end =
      (defaults?.object(forKey: activeEndKey) as? NSNumber)?
      .doubleValue ?? Date().timeIntervalSince1970
    return Date(timeIntervalSince1970: end)
  }

  private static func setBypass(kind: String, until: Date) {
    defaults?.set(until.timeIntervalSince1970, forKey: bypassUntilKey)
    defaults?.set(kind, forKey: bypassKindKey)
    defaults?.set(
      (defaults?.object(forKey: activeStartKey) as? NSNumber)?
        .doubleValue ?? 0,
      forKey: bypassWindowStartKey)
    defaults?.set(
      activeEnd.timeIntervalSince1970, forKey: bypassWindowEndKey)
    defaults?.set(false, forKey: openLockScreenKey)
    flushDefaults()
  }

  private static func clearBypass() {
    for key in [
      bypassUntilKey, bypassKindKey,
      bypassWindowStartKey, bypassWindowEndKey,
    ] {
      defaults?.removeObject(forKey: key)
    }
  }

  /// Prayed/emergency: shield lifts until the window ends.
  /// Returns false (no-op) when the active window is stale, so a
  /// late tap cannot clear a later window's shield.
  @discardableResult
  static func liftForWindow(kind: String = "prayed") -> Bool {
    guard activeWindowIsFresh() else {
      defaults?.set(false, forKey: openLockScreenKey)
      flushDefaults()
      return false
    }
    setBypass(kind: kind, until: activeEnd)
    clearShield()
    return true
  }

  /// Remind later: shield lifts for 5 minutes (capped at the
  /// window end), then the monitor re-applies it and the same
  /// lock screen repeats. Each remind-later earns 5 more.
  @discardableResult
  static func remindLater() -> Bool {
    guard activeWindowIsFresh() else {
      defaults?.set(false, forKey: openLockScreenKey)
      flushDefaults()
      return false
    }
    // A test lock is only one minute: capping the snooze at
    // its end made relock impossible (same defect proven on
    // Android device testing 2026-12-26). In a test, extend
    // the test/active end to one minute past the snooze and
    // re-register the test interval first; if registration
    // fails the shield stays up and failure is reported.
    let relock: Date
    // B6 rollback state: extending a test stops its working
    // interval first, so any registration failure below must
    // restore the original test end/interval — or end the test
    // cleanly — never leave the shield up with no end coming,
    // and never silently extend the test without the snooze.
    var testRollback: (() -> Void)?
    if testLockActive {
      relock = Date().addingTimeInterval(5 * 60)
      let newEnd = relock.addingTimeInterval(60)
      guard #available(iOS 16.0, *) else { return false }
      let originalTestEnd =
        (defaults?.object(forKey: testEndKey) as? NSNumber)?
        .doubleValue
      let originalActiveEnd = activeEnd
      testRollback = {
        if #available(iOS 16.0, *) {
          stopActivities(prefix: "masjedyAppLockTest.")
          stopActivities(prefix: "masjedyAppLock.test.")
        }
        if let originalTestEnd {
          defaults?.set(originalTestEnd, forKey: testEndKey)
        }
        defaults?.set(
          originalActiveEnd.timeIntervalSince1970,
          forKey: activeEndKey)
        flushDefaults()
        let restored: Bool
        if #available(iOS 16.0, *) {
          restored = originalTestEnd.map {
            startMonitoring(
              DeviceActivityName(
                "masjedyAppLockTest.\(Int(Date().timeIntervalSince1970))"
                  + ".\(UUID().uuidString)"),
              start: Date(),
              end: Date(timeIntervalSince1970: $0))
          } ?? false
        } else {
          restored = false
        }
        if !restored {
          // Original interval cannot be re-registered either:
          // end the test and restore the real state instead of
          // sticking the shield.
          endTestLock()
        }
        recordError("device_activity_failed")
        flushDefaults()
      }
      stopActivities(prefix: "masjedyAppLockTest.")
      stopActivities(prefix: "masjedyAppLock.test.")
      let registered = startMonitoring(
        DeviceActivityName(
          "masjedyAppLockTest.\(Int(Date().timeIntervalSince1970))"
            + ".\(UUID().uuidString)"),
        start: Date(), end: newEnd)
      guard registered else {
        testRollback?()
        return false
      }
      defaults?.set(newEnd.timeIntervalSince1970, forKey: testEndKey)
      defaults?.set(newEnd.timeIntervalSince1970, forKey: activeEndKey)
      flushDefaults()
    } else {
      relock = min(
        Date().addingTimeInterval(5 * 60), activeEnd)
    }
    // Register the relock BEFORE lifting the shield: if
    // registration fails the shield stays up and the caller
    // reports failure, instead of the lock silently staying
    // off for the rest of the window with no relock coming.
    guard armRelock(at: relock) else {
      // Shield was never lifted; undo the test extension too.
      testRollback?()
      return false
    }
    setBypass(kind: "remind", until: relock)
    clearShield()
    return true
  }

  /// (Re)arms the remind-later relock in its reserved slot.
  /// Also called after a schedule sync to restore a pending
  /// relock. Returns false when no relock is registered; the
  /// caller decides recovery (keep the shield up, or re-shield
  /// if it was already lifted for a remind bypass).
  ///
  /// A working relock is never stopped before its replacement
  /// is registered: the new (versioned) name is registered
  /// first and old relock names are stopped only after that
  /// succeeds. The one exception is Apple's 20-activity cap:
  /// at the cap (18 prayers + old relock + test) the new name
  /// cannot register alongside the old, so if the first attempt
  /// fails at the cap the old relock is stopped and the new
  /// one retried once; if that also fails the caller recovers
  /// by keeping/re-applying the shield, never by leaving the
  /// window silently unlocked.
  @discardableResult
  static func armRelock(at relock: Date) -> Bool {
    // Relock at/after the window end needs no activity: the
    // window's own interval end lifts the shield.
    if relock >= activeEnd { return true }
    guard #available(iOS 16.0, *) else { return false }
    let prayer = defaults?.string(forKey: activePrayerKey) ?? "test"
    let name = DeviceActivityName(
      "masjedyAppLockRelock.\(prayer)."
        + "\(Int(relock.timeIntervalSince1970))."
        + "\(Int(activeEnd.timeIntervalSince1970))")
    let center = DeviceActivityCenter()
    let existing = center.activities.map { $0.rawValue }
    if existing.contains(name.rawValue) {
      // Identical relock already scheduled: leave the working
      // activity completely untouched.
      return true
    }
    let oldRelocks = existing.filter {
      $0.hasPrefix("masjedyAppLockRelock.")
    }
    if startMonitoring(name, start: relock, end: activeEnd) {
      stopActivities(
        named: oldRelocks.filter { $0 != name.rawValue })
      return true
    }
    // First attempt failed with the old relock still working.
    // Below the cap that failure is not slot starvation, so
    // keep the old relock and report failure. At the cap, free
    // the relock slot and retry the replacement once.
    guard existing.count >= 20, !oldRelocks.isEmpty else {
      return false
    }
    stopActivities(named: oldRelocks)
    return startMonitoring(name, start: relock, end: activeEnd)
  }

  // MARK: - DeviceActivity scheduling

  @available(iOS 16.0, *)
  private static func stopActivities(prefix: String) {
    let center = DeviceActivityCenter()
    let names = center.activities.filter {
      $0.rawValue.hasPrefix(prefix)
    }
    if !names.isEmpty {
      center.stopMonitoring(names)
    }
  }

  @available(iOS 16.0, *)
  private static func stopActivities(named names: [String]) {
    if names.isEmpty { return }
    DeviceActivityCenter().stopMonitoring(
      names.map { DeviceActivityName($0) })
  }

  @available(iOS 16.0, *)
  private static func stopPrayerActivities() {
    // Prayer activities only: relock and test keep their slots.
    // Legacy test names ("masjedyAppLock.test.…") are excluded.
    let center = DeviceActivityCenter()
    let names = center.activities.filter {
      $0.rawValue.hasPrefix("masjedyAppLock.")
        && !$0.rawValue.hasPrefix("masjedyAppLock.test.")
    }
    if !names.isEmpty {
      center.stopMonitoring(names)
    }
  }

  /// Starts one DeviceActivity interval, surfacing failures
  /// instead of swallowing them.
  ///
  /// Interval rules (audit Critical):
  /// - Already-started intervals (in-progress window, test lock,
  ///   immediate relock) are BACKDATED so the start is safely in
  ///   the past, use hour/minute/second components only, and span
  ///   at least 15 minutes by backdating further — so the end
  ///   stays the real window end and `intervalDidEnd` lifts the
  ///   shield on time instead of holding it to a padded end.
  /// - Future intervals keep full date components (a multi-day
  ///   horizon must fire on its own day, not the next occurrence
  ///   of that clock time). A future interval shorter than
  ///   15 minutes (5/10-minute duration, short relock tail) has
  ///   its end padded to 15 minutes (internal only, never a
  ///   user-facing error — B8); the monitor clears at the padded end
  ///   after checking no effective window is active. Whether
  ///   Apple truly rejects <15-minute intervals needs device
  ///   proof; this is defensive, not verified.
  @available(iOS 16.0, *)
  @discardableResult
  private static func startMonitoring(
    _ name: DeviceActivityName, start: Date, end: Date
  ) -> Bool {
    let now = Date()
    guard end > now else { return false }
    let calendar = Calendar.current
    var scheduleStart = start
    var scheduleEnd = end
    var timeOnly = false
    if start <= now.addingTimeInterval(2) {
      timeOnly = true
      scheduleStart = min(
        now.addingTimeInterval(-60),
        end.addingTimeInterval(-15 * 60))
    } else if end.timeIntervalSince(start) < 15 * 60 {
      scheduleEnd = start.addingTimeInterval(15 * 60)
    }
    // Midnight-wrap guard (B1, mirrors the monitor): time-only
    // components crossing midnight wrap to another day, so use
    // full date components with the real instants instead.
    if timeOnly
      && !calendar.isDate(scheduleStart, inSameDayAs: scheduleEnd)
    {
      timeOnly = false
    }
    func components(_ date: Date) -> DateComponents {
      timeOnly
        ? calendar.dateComponents([.hour, .minute, .second], from: date)
        : calendar.dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: date)
    }
    let schedule = DeviceActivitySchedule(
      intervalStart: components(scheduleStart),
      intervalEnd: components(scheduleEnd),
      repeats: false
    )
    do {
      try DeviceActivityCenter().startMonitoring(name, during: schedule)
      return true
    } catch {
      recordError("device_activity_failed")
      return false
    }
  }

  // MARK: - Test lock (isolated)

  /// Immediate test shield for [minutes], lifted by its reserved
  /// DeviceActivity slot. Snapshots the real active/bypass state
  /// first and restores it at test end (monitor) or stop, so a
  /// test can never corrupt a real window. Neutral "test" label.
  /// Returns true only when the test interval is registered
  /// AND the shield applied. The shield is applied only after
  /// successful registration; on registration failure the
  /// snapshotted real state is restored and the shield
  /// reconciled, so a failed test can never stick the shield
  /// with nothing scheduled to lift it.
  @discardableResult
  static func startTestLock(minutes: Int) -> Bool {
    guard #available(iOS 16.0, *) else {
      recordError("unsupported_ios")
      return false
    }
    if !isAuthorized {
      recordError("screen_time_not_authorized")
      return false
    }
    // An expired-but-flagged test (its interval end was never
    // delivered) must restore the real state first; otherwise
    // the fresh snapshot below would snapshot test state.
    recoverExpiredTestLockIfNeeded()
    let now = Date()
    let end = now.addingTimeInterval(
      TimeInterval(max(1, min(minutes, 60)) * 60)
    )
    if !testLockActive {
      snapshotForTest()
    }
    defaults?.set(true, forKey: testActiveKey)
    defaults?.set(end.timeIntervalSince1970, forKey: testEndKey)
    defaults?.set("test", forKey: activePrayerKey)
    defaults?.set(now.timeIntervalSince1970, forKey: activeStartKey)
    defaults?.set(end.timeIntervalSince1970, forKey: activeEndKey)
    // The test shields even inside a real bypass: clear the
    // bypass view for the test, the snapshot restores it after.
    clearBypass()
    defaults?.set(false, forKey: openLockScreenKey)
    flushDefaults()
    // Free the reserved test slot before registering the new
    // interval (at the 20-activity cap the old test activity
    // would starve the new one). If registration then fails,
    // the rollback below restores the real state and lifts /
    // re-applies the shield correctly — a restarted test that
    // fails ends the test honestly instead of sticking.
    stopActivities(prefix: "masjedyAppLockTest.")
    stopActivities(prefix: "masjedyAppLock.test.")
    let registered = startMonitoring(
      DeviceActivityName(
        "masjedyAppLockTest.\(Int(now.timeIntervalSince1970))"
          + ".\(UUID().uuidString)"),
      start: now, end: end)
    guard registered else {
      endTestLock()
      recordError("device_activity_failed")
      flushDefaults()
      return false
    }
    recordError(nil)
    applyShield()
    return true
  }

  /// Recovery for a test whose end passed without its
  /// DeviceActivity interval end being delivered (failed
  /// registration on an older build, system drop): restore
  /// the snapshotted real state instead of letting the stale
  /// test flag block prayer windows forever.
  static func recoverExpiredTestLockIfNeeded() {
    guard defaults?.bool(forKey: testActiveKey) == true,
      !testLockActive
    else { return }
    endTestLock()
  }

  private static func snapshotForTest() {
    for key in [
      activePrayerKey, activeStartKey, activeEndKey,
      bypassUntilKey, bypassKindKey,
      bypassWindowStartKey, bypassWindowEndKey,
      openLockScreenKey,
    ] {
      if let value = defaults?.object(forKey: key) {
        defaults?.set(value, forKey: testSnapshotPrefix + key)
      } else {
        defaults?.removeObject(forKey: testSnapshotPrefix + key)
      }
    }
  }

  /// Ends the test lock and restores the snapshotted real state.
  /// If a real effective window is active now, it is adopted and
  /// shielded (unless its bypass is live); otherwise the shield
  /// lifts. Safe to call when no test is running.
  static func endTestLock() {
    guard defaults?.bool(forKey: testActiveKey) == true else { return }
    if #available(iOS 16.0, *) {
      stopActivities(prefix: "masjedyAppLockTest.")
      stopActivities(prefix: "masjedyAppLock.test.")
    }
    defaults?.set(false, forKey: testActiveKey)
    defaults?.removeObject(forKey: testEndKey)
    for key in [
      activePrayerKey, activeStartKey, activeEndKey,
      bypassUntilKey, bypassKindKey,
      bypassWindowStartKey, bypassWindowEndKey,
      openLockScreenKey,
    ] {
      if let value = defaults?.object(
        forKey: testSnapshotPrefix + key)
      {
        defaults?.set(value, forKey: key)
      } else {
        defaults?.removeObject(forKey: key)
      }
      defaults?.removeObject(forKey: testSnapshotPrefix + key)
    }
    // A restored pending flag for an ended window must not pop.
    if !activeWindowIsFresh() {
      defaults?.set(false, forKey: openLockScreenKey)
    }
    flushDefaults()
    // A relock armed by remind-later DURING the test belongs
    // to the test and must not fire into the real window
    // (it would clear a real prayed bypass and re-shield).
    // Stop every relock, then re-arm only the restored real
    // remind bypass, if one is still live.
    if #available(iOS 16.0, *) {
      stopActivities(prefix: "masjedyAppLockRelock.")
    }
    refreshShieldForActiveWindow()
    if defaults?.string(forKey: bypassKindKey) == "remind",
      let bypass = defaults?.object(forKey: bypassUntilKey)
        as? NSNumber,
      bypass.doubleValue > Date().timeIntervalSince1970,
      activeWindowIsFresh()
    {
      if !armRelock(
        at: Date(timeIntervalSince1970: bypass.doubleValue))
      {
        // No relock coming: restore the lock now instead of
        // leaving the window silently unlocked.
        clearBypass()
        flushDefaults()
        if #available(iOS 16.0, *) { applyShield() }
      }
    }
  }

  /// Manual stop: ends a test lock (restoring real state) or
  /// lifts the shield. Returns whether anything was stopped.
  @discardableResult
  static func stopLock() -> Bool {
    if defaults?.bool(forKey: testActiveKey) == true {
      endTestLock()
      return true
    }
    clearShield()
    defaults?.set(false, forKey: openLockScreenKey)
    flushDefaults()
    return true
  }

  /// Reconciles the shield with the stored effective windows:
  /// adopt+shield a current window (unless bypassed), lift when
  /// none is current. Never touches a running test lock.
  private static func refreshShieldForActiveWindow() {
    guard #available(iOS 16.0, *) else { return }
    recoverExpiredTestLockIfNeeded()
    if testLockActive {
      applyShield()
      return
    }
    let now = Date()
    let effective = storedWindows(key: windowsKey)
    if defaults?.bool(forKey: enabledKey) == true,
      let current = effective.first(where: {
        $0.start <= now && now < $0.end
      })
    {
      defaults?.set(current.prayer, forKey: activePrayerKey)
      defaults?.set(
        current.start.timeIntervalSince1970, forKey: activeStartKey)
      defaults?.set(
        current.end.timeIntervalSince1970, forKey: activeEndKey)
      flushDefaults()
      if bypassAppliesToActiveWindow() {
        clearShield()
      } else {
        applyShield()
      }
    } else {
      clearShield()
      clearBypass()
      defaults?.removeObject(forKey: activePrayerKey)
      defaults?.removeObject(forKey: activeStartKey)
      defaults?.removeObject(forKey: activeEndKey)
      defaults?.set(false, forKey: openLockScreenKey)
      flushDefaults()
    }
  }

  // MARK: - Clear all (honest)

  /// Delete-my-data native clear: stop every schedule, lift the
  /// shield, remove ALL app-lock App Group state including the
  /// selection and the widget payload. Returns true only when
  /// the keys are actually gone and no shield/activity remains.
  /// Screen Time authorization itself cannot be revoked
  /// programmatically; it stays granted until the user changes
  /// it in iOS Settings (disclosed via `clearAllDetailed`).
  @discardableResult
  static func clearAll() -> Bool {
    if #available(iOS 16.0, *) {
      DeviceActivityCenter().stopMonitoring()
    }
    clearShield()
    for key in allStateKeys {
      defaults?.removeObject(forKey: key)
    }
    flushDefaults()
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
    let keysGone = allStateKeys.allSatisfy {
      defaults?.object(forKey: $0) == nil
    }
    var activitiesGone = true
    if #available(iOS 16.0, *) {
      activitiesGone = DeviceActivityCenter().activities.isEmpty
    }
    return defaults != nil && keysGone && activitiesGone && !lockActive
  }

  static var allStateKeys: [String] {
    var keys = [
      selectionKey, themeKey, languageKey, prayerTimesKey,
      prayerTimesDateKey,
      windowsKey, rawWindowsKey, windowsSyncedKey,
      activePrayerKey, activeEndKey, activeStartKey,
      bypassUntilKey, bypassKindKey,
      bypassWindowStartKey, bypassWindowEndKey,
      openLockScreenKey, includedKey,
      durationKey, enabledKey, lastErrorKey,
      armedUntilKey, testActiveKey, testEndKey,
      timeZoneChangedKey, widgetPayloadKey,
    ]
    for key in [
      activePrayerKey, activeStartKey, activeEndKey,
      bypassUntilKey, bypassKindKey,
      bypassWindowStartKey, bypassWindowEndKey,
      openLockScreenKey,
    ] {
      keys.append(testSnapshotPrefix + key)
    }
    return keys
  }

  // MARK: - Sync

  /// Sync contract (mirrored on Android, audit-amended):
  /// - `windowsProvided` false = settings-only sync: rebuild
  ///   effective windows from stored raw windows with the new
  ///   duration/included prayers and re-arm.
  /// - `windowsProvided` true + enabled = replace raw windows
  ///   (empty genuinely disarms). Disabled + empty keeps stored
  ///   raw windows so re-enable can arm immediately, while
  ///   effective windows are cleared and schedules stopped.
  /// - `includedPrayers` nil = keep stored set; an explicit empty
  ///   array means lock nothing and disarms.
  /// - Windows arrive for ALL five prayers; filtering happens
  ///   here so re-including a prayer takes effect immediately.
  /// - Enabled but unauthorized/unsupported: state is stored, an
  ///   error is recorded, nothing is armed — never a silent lie.
  static func syncSchedule(
    enabled: Bool,
    windows: [(prayer: String, start: Date, end: Date)],
    theme: String = "classic",
    prayerTimes: [String: String] = [:],
    includedPrayers: [String]? = nil,
    durationMinutes: Int = 15,
    windowsProvided: Bool = true,
    language: String? = nil
  ) {
    let knownThemes = [
      "classic", "lines", "horizon", "dua", "tasbih", "today",
      "mihrab", "midnight", "andalus",
    ]
    defaults?.set(
      knownThemes.contains(theme) ? theme : "classic", forKey: themeKey)
    if language == "ar" || language == "en" {
      defaults?.set(language, forKey: languageKey)
    }
    defaults?.set(enabled, forKey: enabledKey)
    defaults?.set(durationMinutes, forKey: durationKey)
    if let includedPrayers {
      // Persist exactly, including empty = none.
      defaults?.set(includedPrayers, forKey: includedKey)
    }
    if !prayerTimes.isEmpty {
      defaults?.set(prayerTimes, forKey: prayerTimesKey)
      let formatter = DateFormatter()
      formatter.calendar = Calendar(identifier: .gregorian)
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.dateFormat = "yyyy-MM-dd"
      defaults?.set(
        formatter.string(from: Date()), forKey: prayerTimesDateKey)
    }
    if windowsProvided && (enabled || !windows.isEmpty) {
      // Including an explicit empty set: this sync IS the
      // prayer sync, so later empty-raw handling disarms
      // silently instead of reporting windows_not_synced.
      storeWindows(windows, key: rawWindowsKey)
      defaults?.set(true, forKey: windowsSyncedKey)
    }
    flushDefaults()

    guard #available(iOS 16.0, *) else {
      if enabled { recordError("unsupported_ios") }
      return
    }
    if !enabled {
      DeviceActivityCenter().stopMonitoring()
      clearShield()
      storeWindows([], key: windowsKey)
      clearBypass()
      defaults?.removeObject(forKey: activePrayerKey)
      defaults?.removeObject(forKey: activeStartKey)
      defaults?.removeObject(forKey: activeEndKey)
      defaults?.removeObject(forKey: armedUntilKey)
      defaults?.set(false, forKey: openLockScreenKey)
      defaults?.set(false, forKey: testActiveKey)
      defaults?.removeObject(forKey: testEndKey)
      for key in [
        activePrayerKey, activeStartKey, activeEndKey,
        bypassUntilKey, bypassKindKey,
        bypassWindowStartKey, bypassWindowEndKey,
        openLockScreenKey,
      ] {
        defaults?.removeObject(forKey: testSnapshotPrefix + key)
      }
      recordError(nil)
      flushDefaults()
      return
    }
    if !isAuthorized {
      // Store effective windows so a later grant arms instantly,
      // but do not schedule or shield without authorization.
      let effective = effectiveWindows(
        storedWindows(key: rawWindowsKey),
        includedPrayers: currentIncludedPrayers(),
        durationMinutes: durationMinutes)
      storeWindows(effective, key: windowsKey)
      stopPrayerActivities()
      defaults?.removeObject(forKey: armedUntilKey)
      if !testLockActive {
        // Authorization lost mid-window must not stick the
        // shield with every schedule stopped.
        stopActivities(prefix: "masjedyAppLockRelock.")
        clearShield()
        clearBypass()
        defaults?.removeObject(forKey: activePrayerKey)
        defaults?.removeObject(forKey: activeStartKey)
        defaults?.removeObject(forKey: activeEndKey)
        defaults?.set(false, forKey: openLockScreenKey)
      }
      recordError("screen_time_not_authorized")
      flushDefaults()
      return
    }
    armFromStored(durationMinutes: durationMinutes)
  }

  /// Re-arms from stored raw windows + stored settings. Used on
  /// first enable paths that happen natively: authorization
  /// grant and picker save.
  static func resyncStored() {
    // armFromStored is iOS 16+; on iOS 15 Screen Time locking
    // is unsupported and syncSchedule already records
    // unsupported_ios, so there is nothing to re-arm.
    guard #available(iOS 16.0, *) else { return }
    guard defaults?.bool(forKey: enabledKey) == true else {
      // Picker save while disabled still updates an active test
      // shield selection; nothing else to arm.
      if testLockActive { refreshShieldForActiveWindow() }
      return
    }
    let duration =
      (defaults?.object(forKey: durationKey) as? NSNumber)?.intValue
      ?? 15
    armFromStored(durationMinutes: duration)
  }

  private static func currentIncludedPrayers() -> [String] {
    // Absent key (never synced) defaults to all five; a stored
    // empty array is an explicit "none" and stays empty.
    defaults?.stringArray(forKey: includedKey) ?? allPrayers
  }

  @available(iOS 16.0, *)
  private static func armFromStored(durationMinutes: Int) {
    recoverExpiredTestLockIfNeeded()
    if !isAuthorized {
      let effective = effectiveWindows(
        storedWindows(key: rawWindowsKey),
        includedPrayers: currentIncludedPrayers(),
        durationMinutes: durationMinutes)
      storeWindows(effective, key: windowsKey)
      stopPrayerActivities()
      defaults?.removeObject(forKey: armedUntilKey)
      if !testLockActive {
        stopActivities(prefix: "masjedyAppLockRelock.")
        clearShield()
        clearBypass()
        defaults?.removeObject(forKey: activePrayerKey)
        defaults?.removeObject(forKey: activeStartKey)
        defaults?.removeObject(forKey: activeEndKey)
        defaults?.set(false, forKey: openLockScreenKey)
      }
      recordError("screen_time_not_authorized")
      flushDefaults()
      return
    }
    let raw = storedWindows(key: rawWindowsKey)
    if raw.isEmpty {
      // Explicit empty (Dart provided windows and there are
      // none, e.g. every prayer deselected) disarms silently.
      // Only a genuinely never-synced install reports
      // windows_not_synced. Either way the shield/active/
      // bypass are cleared: stopping the activities that
      // would lift the shield without clearing it stuck the
      // shield forever (final-review Critical).
      let everSynced =
        defaults?.bool(forKey: windowsSyncedKey) == true
        || defaults?.object(forKey: rawWindowsKey) != nil
      disarmForNoWindows(
        errorCode: everSynced ? nil : "windows_not_synced")
      return
    }
    let effective = effectiveWindows(
      raw,
      includedPrayers: currentIncludedPrayers(),
      durationMinutes: durationMinutes)
    // Single source for monitor/shield, written before scheduling.
    storeWindows(effective, key: windowsKey)
    flushDefaults()
    if effective.isEmpty {
      // Every prayer excluded: disarm and lift (test shield
      // itself untouched, its snapshot scrubbed).
      disarmForNoWindows(errorCode: nil)
      return
    }
    recordError(nil)
    scheduleWindows(effective)
    extendBypassIfWindowGrew(effective)
    if !testLockActive,
      let bypass = defaults?.object(forKey: bypassUntilKey)
        as? NSNumber,
      defaults?.string(forKey: bypassKindKey) == "remind",
      bypass.doubleValue > Date().timeIntervalSince1970,
      activeWindowIsFresh()
    {
      // Re-arm the pending remind relock after the prayer
      // schedule replacement. If registration fails, restore
      // the lock now rather than leaving the window silently
      // unlocked until it ends.
      if !armRelock(
        at: Date(timeIntervalSince1970: bypass.doubleValue))
      {
        clearBypass()
        flushDefaults()
        applyShield()
      }
    }
    if !testLockActive {
      refreshShieldForActiveWindow()
    }
  }

  /// No effective windows: stop prayer schedules and clear
  /// shield/active/bypass/armedUntil so nothing can stick.
  /// A running test lock keeps its shield and relock slot;
  /// only its snapshot of the real state is scrubbed, so test
  /// end cannot resurrect a deselected window.
  @available(iOS 16.0, *)
  private static func disarmForNoWindows(errorCode: String?) {
    storeWindows([], key: windowsKey)
    stopPrayerActivities()
    defaults?.removeObject(forKey: armedUntilKey)
    if testLockActive {
      for key in [
        activePrayerKey, activeStartKey, activeEndKey,
        bypassUntilKey, bypassKindKey,
        bypassWindowStartKey, bypassWindowEndKey,
        openLockScreenKey,
      ] {
        defaults?.removeObject(forKey: testSnapshotPrefix + key)
      }
    } else {
      stopActivities(prefix: "masjedyAppLockRelock.")
      clearShield()
      clearBypass()
      defaults?.removeObject(forKey: activePrayerKey)
      defaults?.removeObject(forKey: activeStartKey)
      defaults?.removeObject(forKey: activeEndKey)
      defaults?.set(false, forKey: openLockScreenKey)
    }
    recordError(errorCode)
    flushDefaults()
  }

  /// Duration extension: a prayed/emergency bypass tagged for a
  /// window whose effective end moved later extends to the new
  /// end, instead of relocking mid-window. Remind bypasses keep
  /// their 5-minute relock.
  private static func extendBypassIfWindowGrew(
    _ effective: [(prayer: String, start: Date, end: Date)]
  ) {
    // During a test lock the real bypass lives in the test
    // snapshot; extending the duration must extend THAT one,
    // or the restored bypass ends at the old window end and
    // the shield returns mid-window after the test.
    let prefix = testLockActive ? testSnapshotPrefix : ""
    let kind = defaults?.string(forKey: prefix + bypassKindKey)
    guard kind == "prayed" || kind == "emergency",
      let taggedStart = defaults?
        .object(forKey: prefix + bypassWindowStartKey) as? NSNumber,
      let bypassUntil = defaults?
        .object(forKey: prefix + bypassUntilKey) as? NSNumber
    else { return }
    guard let window = effective.first(where: {
      abs($0.start.timeIntervalSince1970 - taggedStart.doubleValue) < 2
    }) else {
      // Bypassed window was excluded/removed: bypass is moot.
      for key in [
        bypassUntilKey, bypassKindKey,
        bypassWindowStartKey, bypassWindowEndKey,
      ] {
        defaults?.removeObject(forKey: prefix + key)
      }
      flushDefaults()
      return
    }
    if window.end.timeIntervalSince1970 > bypassUntil.doubleValue {
      defaults?.set(
        window.end.timeIntervalSince1970,
        forKey: prefix + bypassUntilKey)
      defaults?.set(
        window.end.timeIntervalSince1970,
        forKey: prefix + bypassWindowEndKey)
      if prefix.isEmpty, #available(iOS 16.0, *) {
        // Live bypass extended: any pending relock is moot.
        // During a test the live relock belongs to the test.
        stopActivities(prefix: "masjedyAppLockRelock.")
      }
      flushDefaults()
    }
  }

  // MARK: - Window storage / computation

  private static func storeWindows(
    _ windows: [(prayer: String, start: Date, end: Date)],
    key: String
  ) {
    defaults?.set(
      windows.map {
        [
          "prayer": $0.prayer,
          "start": $0.start.timeIntervalSince1970,
          "end": $0.end.timeIntervalSince1970,
        ] as [String: Any]
      },
      forKey: key
    )
  }

  private static func storedWindows(
    key: String
  ) -> [(prayer: String, start: Date, end: Date)] {
    guard
      let raw = defaults?.array(forKey: key) as? [[String: Any]]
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
  /// cap overlaps at the next start (a 60-minute Maghrib window
  /// must not run into Isha — the monitor would clear the shield
  /// at Maghrib's interval end mid-Isha).
  // Internal (not private) so RunnerTests can pin the
  // explicit-empty / duration / overlap rules without
  // touching DeviceActivity or the shield.
  static func effectiveWindows(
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

  /// Activity name carries start AND end, so a duration
  /// change is a different activity and an identical name
  /// means an identical schedule that must be left working.
  /// Monitor parses the start from component 2 and builds
  /// the same name for top-up; keep the two in sync.
  static func prayerActivityName(
    prayer: String, start: Date, end: Date
  ) -> String {
    "masjedyAppLock.\(prayer)."
      + "\(Int(start.timeIntervalSince1970))."
      + "\(Int(end.timeIntervalSince1970))"
  }

  @available(iOS 16.0, *)
  private static func scheduleWindows(
    _ windows: [(prayer: String, start: Date, end: Date)]
  ) {
    // Soonest 18; relock + test slots stay reserved. The full
    // effective horizon stays stored and the monitor tops up
    // from it as intervals end, chaining coverage to the stored
    // horizon end instead of dying after the first 18.
    //
    // Working activities are never stopped before their
    // replacement registers (stop-then-register destroyed a
    // healthy schedule when re-registration failed): desired
    // activities that already exist are left untouched, only
    // missing ones are registered, and stale ones are stopped
    // afterwards — first only when the 20-activity cap leaves
    // no slot for a missing replacement.
    let upcoming = Array(
      windows
        .filter { $0.end > Date() }
        .sorted { $0.start < $1.start }
        .prefix(maxPrayerActivities))
    let desiredNames = Set(upcoming.map {
      prayerActivityName(prayer: $0.prayer, start: $0.start, end: $0.end)
    })
    let center = DeviceActivityCenter()
    let existing = center.activities.map { $0.rawValue }
    let stale = existing.filter {
      $0.hasPrefix("masjedyAppLock.")
        && !$0.hasPrefix("masjedyAppLock.test.")
        && !desiredNames.contains($0)
    }
    let missing = upcoming.filter {
      !existing.contains(
        prayerActivityName(
          prayer: $0.prayer, start: $0.start, end: $0.end))
    }
    var staleStopped = false
    if existing.count + missing.count > 20, !stale.isEmpty {
      stopActivities(named: stale)
      staleStopped = true
    }
    var scheduledNames = Set(existing).intersection(desiredNames)
    var failures = 0
    for window in missing {
      let name = prayerActivityName(
        prayer: window.prayer, start: window.start, end: window.end)
      if startMonitoring(
        DeviceActivityName(name), start: window.start, end: window.end)
      {
        scheduledNames.insert(name)
      } else {
        failures += 1
      }
    }
    if !staleStopped {
      stopActivities(named: stale)
    }
    // armedUntil is written on every arm, from activities
    // actually scheduled (pre-existing desired + newly
    // registered), never from windows that failed.
    var armedUntil = 0.0
    for window in upcoming
    where scheduledNames.contains(
      prayerActivityName(
        prayer: window.prayer, start: window.start, end: window.end))
    {
      armedUntil = max(armedUntil, window.end.timeIntervalSince1970)
    }
    if armedUntil > 0 {
      defaults?.set(armedUntil, forKey: armedUntilKey)
    } else {
      defaults?.removeObject(forKey: armedUntilKey)
    }
    if failures > 0 {
      recordError("device_activity_failed")
    }
    flushDefaults()
  }

  /// Time-zone / clock change: stored windows are absolute
  /// instants, so native code cannot recompute prayer wall times
  /// for a new zone — Dart must re-sync on resume. What native
  /// can do is re-arm the stored set (in case the system dropped
  /// schedules) and flag the change in status.
  static func handleTimeZoneOrClockChange() {
    defaults?.set(true, forKey: timeZoneChangedKey)
    flushDefaults()
    resyncStored()
  }

  static var timeZoneChanged: Bool {
    defaults?.bool(forKey: timeZoneChangedKey) == true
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
          AppLockManager.isArabic
            ? "اختيار التطبيقات" : "Choose apps"
        )
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(
              AppLockManager.isArabic ? "إلغاء" : "Cancel"
            ) {
              onCancel()
            }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(
              AppLockManager.isArabic ? "حفظ" : "Save"
            ) {
              onDone(selection)
            }
          }
        }
    }
  }
}
