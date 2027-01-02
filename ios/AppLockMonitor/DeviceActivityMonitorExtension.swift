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
/// Audit fixes (2026-12-26):
/// - Reads EFFECTIVE windows only (`app_lock_windows_v1` is the
///   single source written by AppLockManager: included prayers,
///   duration applied, overlaps capped). Raw windows are never
///   consulted here, so an excluded/shrunk window can no longer
///   be adopted at interval end and stick the shield.
/// - A stale activity (disabled, excluded, or no longer in the
///   effective set) never shields.
/// - Horizon chaining: as intervals end, the next stored
///   effective windows are topped up into the freed prayer slots
///   (max 18 prayer activities; relock + test slots reserved),
///   so coverage chains to the end of the stored horizon instead
///   of dying after the first 18 windows if the app stays closed.
/// - Test-lock end restores the snapshotted real state.
/// - Category picks shield web domains too
///   (`webDomainCategories`), not only apps.
class DeviceActivityMonitorExtension: DeviceActivityMonitor {
  private let appGroup = "group.com.masjedy.app"
  private let selectionKey = "app_lock_selection_v1"
  private let maxPrayerActivities = 18
  private let store = ManagedSettingsStore(
    named: ManagedSettingsStore.Name("masjedyAppLock")
  )

  private var defaults: UserDefaults? {
    UserDefaults(suiteName: appGroup)
  }

  private func flush() {
    _ = defaults?.synchronize()
  }

  private struct Window {
    let prayer: String
    let start: Double
    let end: Double
  }

  /// Effective windows, the single source of truth.
  private func effectiveWindows() -> [Window] {
    guard let raw = defaults?.array(forKey: "app_lock_windows_v1")
      as? [[String: Any]]
    else { return [] }
    return raw.compactMap { window in
      guard let start = (window["start"] as? NSNumber)?.doubleValue,
        let end = (window["end"] as? NSNumber)?.doubleValue
      else { return nil }
      return Window(
        prayer: window["prayer"] as? String ?? "",
        start: start, end: end)
    }.sorted { $0.start < $1.start }
  }

  /// Delete-my-data tombstone (App Group copy written first by
  /// Dart): while present with a `deleted:` value, no interval
  /// may shield or top up — stale activities only lift.
  private var deleteTombstoned: Bool {
    defaults?.string(forKey: "delete_my_data_tombstone_v1")?
      .hasPrefix("deleted:") == true
  }

  private var isEnabled: Bool {
    defaults?.bool(forKey: "app_lock_enabled_v1") == true
  }

  private var testFlag: Bool {
    defaults?.bool(forKey: "app_lock_test_active_v1") == true
  }

  /// Live test only: flag set AND its end still in the
  /// future. A flagged test whose end passed without its
  /// interval end being delivered (failed registration on an
  /// older build, system drop) must not block prayer windows
  /// or stick the shield forever.
  private var testActive: Bool {
    guard testFlag,
      let end = (defaults?.object(forKey: "app_lock_test_end_v1")
        as? NSNumber)?.doubleValue
    else { return false }
    return end > Date().timeIntervalSince1970
  }

  /// Restores the snapshotted real state when a test expired
  /// without delivery. Called at every interval boundary, so
  /// the next prayer/relock event self-heals the stale test.
  private func recoverExpiredTestLockIfNeeded() {
    if testFlag && !testActive {
      endTestLock()
    }
  }

  override func intervalDidStart(for activity: DeviceActivityName) {
    super.intervalDidStart(for: activity)
    if deleteTombstoned {
      store.shield.applications = nil
      store.shield.applicationCategories = nil
      store.shield.webDomains = nil
      store.shield.webDomainCategories = nil
      return
    }
    recoverExpiredTestLockIfNeeded()
    let name = activity.rawValue
    if name.hasPrefix("masjedyAppLockRelock.") {
      // Remind-later relock: the 5-minute opening is over. Only
      // re-shield if the window it belongs to is still the
      // active effective window (or the test lock); a stale
      // relock must not shield a later window early.
      let now = Date().timeIntervalSince1970
      let activeStart =
        (defaults?.object(forKey: "app_lock_active_start_v1")
          as? NSNumber)?.doubleValue ?? 0
      let activeEnd =
        (defaults?.object(forKey: "app_lock_active_end_v1")
          as? NSNumber)?.doubleValue ?? 0
      // The relock must match the live remind bypass it was
      // armed for (name: ...Relock.<prayer>.<relockEpoch>
      // [.<endEpoch>]). A relock armed during a test whose
      // bypass was overwritten by test-end restore, or any
      // superseded relock, fails this and cannot clear a
      // real prayed bypass or re-shield the wrong window.
      let parts = name.split(separator: ".")
      let relockEpoch = parts.count >= 3 ? Double(parts[2]) : nil
      let bypassUntil =
        (defaults?.object(forKey: "app_lock_bypass_until_v1")
          as? NSNumber)?.doubleValue
      let matchesBypass =
        defaults?.string(forKey: "app_lock_bypass_kind_v1")
        == "remind"
        && relockEpoch != nil && bypassUntil != nil
        && abs(bypassUntil! - relockEpoch!) < 2
      let stillCurrent = matchesBypass
        && activeStart <= now && now < activeEnd
        && (testActive
          || effectiveWindows().contains {
            abs($0.start - activeStart) < 2
          })
      if stillCurrent && (isEnabled || testActive) {
        clearBypass()
        flush()
        applyShield()
      }
      return
    }
    if name.hasPrefix("masjedyAppLockTest.")
      || name.hasPrefix("masjedyAppLock.test.")
    {
      if testActive {
        applyShield()
      }
      return
    }
    // Prayer activity
    // "masjedyAppLock.<prayer>.<startEpoch>.<endEpoch>"
    // (legacy names without the end component also parse).
    let parts = name.split(separator: ".")
    guard parts.count >= 3, let start = Double(parts[2]) else { return }
    guard isEnabled, !testActive else {
      // Disabled, or a test lock owns the shield right now: the
      // test end / next sync reconciles. Top up regardless so
      // the horizon keeps chaining.
      topUp()
      return
    }
    guard let window = effectiveWindows().first(where: {
      abs($0.start - start) < 2
    }) else {
      // Stale activity for an excluded/removed window: never
      // shield from it.
      topUp()
      return
    }
    // Now-in-window guard (B1): a late/early/duplicate start
    // delivery (or a time-only interval re-firing on another
    // day) must not shield outside the window it names. 2s
    // tolerance matches the start matching above.
    let nowEpoch = Date().timeIntervalSince1970
    guard window.start - 2 <= nowEpoch && nowEpoch < window.end
    else {
      topUp()
      return
    }
    defaults?.set(window.prayer, forKey: "app_lock_active_prayer_v1")
    defaults?.set(window.start, forKey: "app_lock_active_start_v1")
    defaults?.set(window.end, forKey: "app_lock_active_end_v1")
    flush()
    applyShield()
    topUp()
  }

  override func intervalDidEnd(for activity: DeviceActivityName) {
    super.intervalDidEnd(for: activity)
    if deleteTombstoned {
      store.shield.applications = nil
      store.shield.applicationCategories = nil
      store.shield.webDomains = nil
      store.shield.webDomainCategories = nil
      return
    }
    let name = activity.rawValue
    if name.hasPrefix("masjedyAppLockTest.")
      || name.hasPrefix("masjedyAppLock.test.")
    {
      // endTestLock is a no-op if expiry recovery already ran.
      endTestLock()
      topUp(excluding: name)
      return
    }
    recoverExpiredTestLockIfNeeded()
    if testActive {
      // A prayer/relock interval ending during a test must not
      // lift the test shield; test end restores real state.
      topUp(excluding: name)
      return
    }
    // Adopt another effective window active right now (overlap
    // cap edge, or a padded <15-minute interval ending inside
    // the next window). Latest-starting wins. A live bypass
    // tagged for that window keeps the shield lifted.
    let now = Date().timeIntervalSince1970
    if isEnabled,
      let current = effectiveWindows()
        .filter({ $0.start <= now && now < $0.end })
        .max(by: { $0.start < $1.start })
    {
      defaults?.set(current.prayer, forKey: "app_lock_active_prayer_v1")
      defaults?.set(current.start, forKey: "app_lock_active_start_v1")
      defaults?.set(current.end, forKey: "app_lock_active_end_v1")
      flush()
      if bypassApplies(windowStart: current.start) {
        store.clearAllSettings()
      } else {
        applyShield()
      }
      topUp(excluding: name)
      return
    }
    defaults?.removeObject(forKey: "app_lock_active_prayer_v1")
    defaults?.removeObject(forKey: "app_lock_active_start_v1")
    defaults?.removeObject(forKey: "app_lock_active_end_v1")
    defaults?.set(false, forKey: "app_lock_open_lock_screen_v1")
    clearBypass()
    flush()
    store.clearAllSettings()
    topUp(excluding: name)
  }

  // MARK: - Horizon top-up (chaining)

  /// Schedules stored effective windows that are not yet
  /// scheduled, up to the 18 prayer-activity budget. Called at
  /// every interval start/end, so each freed slot is refilled
  /// from the stored horizon even if Masjedy is never opened.
  /// Beyond the stored horizon nothing can be invented here:
  /// prayer times must come from the app/background sync.
  private func topUp(excluding excluded: String? = nil) {
    guard isEnabled else { return }
    let center = DeviceActivityCenter()
    var scheduled = Set(center.activities.map { $0.rawValue })
    // The activity whose interval just ended may still be listed;
    // do not let it consume a prayer slot in this top-up.
    if let excluded {
      scheduled.remove(excluded)
    }
    let now = Date()
    let upcoming = effectiveWindows().filter {
      Date(timeIntervalSince1970: $0.end) > now
    }
    // Activity names carry start AND end (same format as
    // AppLockManager.prayerActivityName; keep in sync).
    func activityName(_ window: Window) -> String {
      "masjedyAppLock.\(window.prayer).\(Int(window.start))"
        + ".\(Int(window.end))"
    }
    let desiredNames = Set(upcoming.map(activityName))
    // Clean stale prayer activities (excluded/removed windows,
    // legacy name format, ended intervals the system still
    // lists): left in place they eat the 18 prayer slots and
    // the horizon chain dies silently. Relock/test slots are
    // never touched here.
    let stale = scheduled.filter {
      $0.hasPrefix("masjedyAppLock.")
        && !$0.hasPrefix("masjedyAppLock.test.")
        && !desiredNames.contains($0)
    }
    if !stale.isEmpty {
      center.stopMonitoring(
        stale.map { DeviceActivityName($0) })
      scheduled.subtract(stale)
    }
    var prayerCount = scheduled.filter {
      $0.hasPrefix("masjedyAppLock.")
        && !$0.hasPrefix("masjedyAppLock.test.")
    }.count
    for window in upcoming {
      if prayerCount >= maxPrayerActivities { break }
      let name = activityName(window)
      if scheduled.contains(name) { continue }
      let start = Date(timeIntervalSince1970: window.start)
      let end = Date(timeIntervalSince1970: window.end)
      if startMonitoring(
        DeviceActivityName(name), start: start, end: end)
      {
        prayerCount += 1
        scheduled.insert(name)
      }
      // Registration failure is recorded by startMonitoring;
      // the window stays unscheduled and a later top-up or
      // app sync retries it. armedUntil below only counts
      // activities actually scheduled.
    }
    // armedUntil is recomputed from scheduled activities on
    // every top-up (never a stale monotonic maximum), and
    // removed when nothing is scheduled.
    var armedUntil = 0.0
    for window in upcoming
    where scheduled.contains(activityName(window)) {
      armedUntil = max(armedUntil, window.end)
    }
    if armedUntil > 0 {
      defaults?.set(armedUntil, forKey: "app_lock_armed_until_v1")
    } else {
      defaults?.removeObject(forKey: "app_lock_armed_until_v1")
    }
    flush()
  }

  /// Same interval rules as AppLockManager: already-started
  /// intervals are backdated with hour/minute/second components
  /// and span >=15 minutes ending at the real end; future
  /// intervals keep full date components, padded to 15 minutes
  /// when shorter. Failures are recorded, not swallowed.
  private func startMonitoring(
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
      // Internal padding only (B8): a user-chosen 5/10-minute
      // duration is valid, never a user-facing error.
      scheduleEnd = start.addingTimeInterval(15 * 60)
    }
    // Midnight-wrap guard (B1): hour/minute/second-only
    // components cannot express an interval crossing midnight
    // (end clock <= start clock reads as a wrap to another
    // day). Fall back to full date components carrying the
    // real instants; callers that need the shield now apply
    // it directly, and the real end still lifts it.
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
      defaults?.set(
        "device_activity_failed", forKey: "app_lock_last_error_v1")
      flush()
      return false
    }
  }

  // MARK: - Test lock restore

  private func endTestLock() {
    guard testFlag else { return }
    defaults?.set(false, forKey: "app_lock_test_active_v1")
    defaults?.removeObject(forKey: "app_lock_test_end_v1")
    let prefix = "app_lock_test_snapshot_"
    for key in [
      "app_lock_active_prayer_v1", "app_lock_active_start_v1",
      "app_lock_active_end_v1", "app_lock_bypass_until_v1",
      "app_lock_bypass_kind_v1", "app_lock_bypass_window_start_v1",
      "app_lock_bypass_window_end_v1",
      "app_lock_open_lock_screen_v1",
    ] {
      if let value = defaults?.object(forKey: prefix + key) {
        defaults?.set(value, forKey: key)
      } else {
        defaults?.removeObject(forKey: key)
      }
      defaults?.removeObject(forKey: prefix + key)
    }
    // Reconcile with effective windows: adopt a current real
    // window, otherwise lift and clear stale active state.
    let now = Date().timeIntervalSince1970
    if isEnabled,
      let current = effectiveWindows()
        .filter({ $0.start <= now && now < $0.end })
        .max(by: { $0.start < $1.start })
    {
      defaults?.set(current.prayer, forKey: "app_lock_active_prayer_v1")
      defaults?.set(current.start, forKey: "app_lock_active_start_v1")
      defaults?.set(current.end, forKey: "app_lock_active_end_v1")
      flush()
      if bypassApplies(windowStart: current.start) {
        store.clearAllSettings()
      } else {
        applyShield()
      }
    } else {
      defaults?.removeObject(forKey: "app_lock_active_prayer_v1")
      defaults?.removeObject(forKey: "app_lock_active_start_v1")
      defaults?.removeObject(forKey: "app_lock_active_end_v1")
      defaults?.set(false, forKey: "app_lock_open_lock_screen_v1")
      clearBypass()
      flush()
      store.clearAllSettings()
    }
    // A relock armed by remind-later DURING the test belongs
    // to the test and must not fire into the real window
    // (it would clear a real prayed bypass and re-shield).
    // Stop every relock, then re-arm only the restored real
    // remind bypass, if one is still live; if re-arming
    // fails, restore the lock now instead of leaving the
    // window silently unlocked.
    let center = DeviceActivityCenter()
    let relocks = center.activities.filter {
      $0.rawValue.hasPrefix("masjedyAppLockRelock.")
    }
    if !relocks.isEmpty {
      center.stopMonitoring(relocks)
    }
    let nowEpoch = Date().timeIntervalSince1970
    let activeStart =
      (defaults?.object(forKey: "app_lock_active_start_v1")
        as? NSNumber)?.doubleValue ?? 0
    let activeEnd =
      (defaults?.object(forKey: "app_lock_active_end_v1")
        as? NSNumber)?.doubleValue ?? 0
    if defaults?.string(forKey: "app_lock_bypass_kind_v1")
      == "remind",
      let bypass = defaults?
        .object(forKey: "app_lock_bypass_until_v1") as? NSNumber,
      bypass.doubleValue > nowEpoch,
      activeStart <= nowEpoch && nowEpoch < activeEnd,
      bypass.doubleValue < activeEnd
    {
      let prayer =
        defaults?.string(forKey: "app_lock_active_prayer_v1")
        ?? "test"
      let name = DeviceActivityName(
        "masjedyAppLockRelock.\(prayer)."
          + "\(Int(bypass.doubleValue)).\(Int(activeEnd))")
      if !startMonitoring(
        name,
        start: Date(timeIntervalSince1970: bypass.doubleValue),
        end: Date(timeIntervalSince1970: activeEnd))
      {
        clearBypass()
        flush()
        applyShield()
      }
    }
  }

  // MARK: - Bypass / shield

  private func clearBypass() {
    for key in [
      "app_lock_bypass_until_v1", "app_lock_bypass_kind_v1",
      "app_lock_bypass_window_start_v1",
      "app_lock_bypass_window_end_v1",
    ] {
      defaults?.removeObject(forKey: key)
    }
  }

  private func bypassApplies(windowStart: Double) -> Bool {
    guard let bypass = defaults?
      .object(forKey: "app_lock_bypass_until_v1") as? NSNumber,
      bypass.doubleValue > Date().timeIntervalSince1970
    else { return false }
    guard let tagged = defaults?
      .object(forKey: "app_lock_bypass_window_start_v1") as? NSNumber
    else { return true }
    return abs(tagged.doubleValue - windowStart) < 2
  }

  private func applyShield() {
    // A bypass for the active window must not re-shield; a
    // bypass tagged for another window does not block this one.
    let activeStart =
      (defaults?.object(forKey: "app_lock_active_start_v1")
        as? NSNumber)?.doubleValue ?? -1
    if bypassApplies(windowStart: activeStart) {
      return
    }
    guard
      let data = defaults?.data(forKey: selectionKey),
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
    store.shield.webDomainCategories =
      selection.categoryTokens.isEmpty
      ? nil : .specific(selection.categoryTokens)
  }
}
