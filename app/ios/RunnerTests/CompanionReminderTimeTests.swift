import XCTest
@testable import Runner

/// Mirrors Android's CompanionReminderTimeTest.kt, so both platforms
/// hand Dart identical maps for a unique, skipped and repeated wall time.
final class CompanionReminderTimeTests: XCTestCase {
  private func resolve(_ date: String, _ time: String, _ zone: String, _ selected: Int? = nil) -> NSDictionary? {
    CompanionReminderTime.resolve(localDate: date, localTime: time, zoneId: zone, selectedOffsetSeconds: selected)
      as NSDictionary?
  }

  func testUniqueTimeUsesTheTargetDaysOffset() {
    XCTAssertEqual(resolve("2026-07-01", "08:00:00", "America/Los_Angeles"), [
      "kind": "unique", "localDate": "2026-07-01", "localTime": "08:00", "zoneId": "America/Los_Angeles",
      "moments": [["epochMs": 1_782_918_000_000, "offsetSeconds": -25200]],
    ])
    XCTAssertEqual(resolve("2026-11-03", "08:00:30", "+08:00")?["moments"] as? NSArray,
      [["epochMs": 1_793_664_030_000, "offsetSeconds": 28800]])
  }

  func testSkippedTimeIsAGap() {
    let gap = resolve("2026-03-08", "02:30", "America/Los_Angeles")
    XCTAssertEqual(gap?["kind"] as? String, "gap")
    XCTAssertEqual(gap?["moments"] as? NSArray, [])
  }

  func testRepeatedTimeIsAnOverlapEarlierFirstUntilOneIsChosen() {
    let overlap = resolve("2026-11-01", "01:30", "America/Los_Angeles")
    XCTAssertEqual(overlap?["kind"] as? String, "overlap")
    XCTAssertEqual(overlap?["moments"] as? NSArray, [
      ["epochMs": 1_793_521_800_000, "offsetSeconds": -25200],
      ["epochMs": 1_793_525_400_000, "offsetSeconds": -28800],
    ])
    let chosen = resolve("2026-11-01", "01:30", "America/Los_Angeles", -28800)
    XCTAssertEqual(chosen?["kind"] as? String, "unique")
    XCTAssertEqual(chosen?["moments"] as? NSArray, [["epochMs": 1_793_525_400_000, "offsetSeconds": -28800]])
  }

  func testInvalidInputHasNoResult() {
    XCTAssertNil(resolve("2026-02-30", "08:00", "UTC"))
    XCTAssertNil(resolve("2026-07-01", "08:00", "Nowhere/Land"))
    XCTAssertNil(resolve("2026-07-01", "08:00", "America/Los_Angeles", 3600))
  }
}
