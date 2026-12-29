import Flutter
import UIKit
import XCTest

@testable import Runner

class RunnerTests: XCTestCase {

  func testExample() {
    // If you add code to the Runner application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

  /// Canonical Dart contract: supported/testLockActive are
  /// Bools (testActive is a temporary alias of the same value)
  /// and armedUntilEpoch is always present. This pins the keys
  /// the final review found mismatched Dart<->iOS; it does not
  /// touch DeviceActivity, the shield, or App Group state.
  func testStatusPayloadContractKeys() {
    let payload = AppLockManager.statusPayload
    XCTAssertTrue(payload["supported"] is Bool)
    XCTAssertTrue(payload["testLockActive"] is Bool)
    XCTAssertEqual(
      payload["testActive"] as? Bool,
      payload["testLockActive"] as? Bool)
    XCTAssertNotNil(payload["armedUntilEpoch"])
    XCTAssertEqual(payload["platform"] as? String, "ios")
  }

  /// Explicitly deselecting every prayer yields no effective
  /// windows (the disarm path), never a fallback to all five.
  func testEffectiveWindowsExplicitEmptyIncluded() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let windows: [(prayer: String, start: Date, end: Date)] =
      AppLockManager.allPrayers.enumerated().map { index, prayer in
        let windowStart = start.addingTimeInterval(
          TimeInterval(index * 3600))
        return (
          prayer: prayer, start: windowStart,
          end: windowStart.addingTimeInterval(15 * 60)
        )
      }
    XCTAssertTrue(
      AppLockManager.effectiveWindows(
        windows, includedPrayers: [], durationMinutes: 15
      ).isEmpty)
    XCTAssertEqual(
      AppLockManager.effectiveWindows(
        windows, includedPrayers: ["fajr"], durationMinutes: 15
      ).count, 1)
  }

  /// Duration is applied from the window start and an
  /// overlapping window is capped at the next start.
  func testEffectiveWindowsDurationAndOverlapCap() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let windows: [(prayer: String, start: Date, end: Date)] = [
      (
        prayer: "maghrib", start: start,
        end: start.addingTimeInterval(15 * 60)
      ),
      (
        prayer: "isha",
        start: start.addingTimeInterval(30 * 60),
        end: start.addingTimeInterval(45 * 60)
      ),
    ]
    let effective = AppLockManager.effectiveWindows(
      windows,
      includedPrayers: ["maghrib", "isha"],
      durationMinutes: 60)
    XCTAssertEqual(effective.count, 2)
    XCTAssertEqual(
      effective[0].end, start.addingTimeInterval(30 * 60))
    XCTAssertEqual(
      effective[1].end, start.addingTimeInterval(90 * 60))
  }

  /// Delete-my-data must clear the windows-synced flag too,
  /// or a post-delete empty sync would be misread.
  func testAllStateKeysIncludeWindowsSyncedFlag() {
    XCTAssertTrue(
      AppLockManager.allStateKeys.contains(
        AppLockManager.windowsSyncedKey))
    XCTAssertTrue(
      AppLockManager.allStateKeys.contains(
        AppLockManager.rawWindowsKey))
  }

  /// Activity names carry start and end so a duration change
  /// is a new activity and an identical name can be left
  /// working instead of stop-then-register.
  func testPrayerActivityNameCarriesStartAndEnd() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let name = AppLockManager.prayerActivityName(
      prayer: "fajr", start: start,
      end: start.addingTimeInterval(15 * 60))
    XCTAssertEqual(name, "masjedyAppLock.fajr.1800000000.1800000900")
  }
}
