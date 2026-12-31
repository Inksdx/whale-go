import XCTest
@testable import Runner

/// The two decisions of KeyboardInsetGuard on plain numbers. Whether UIKit's
/// keyboard layout guide and the engine really disagree after an app switch is
/// a device matter these do not observe.
final class KeyboardInsetGuardTests: XCTestCase {
  func testGuideRestingOnTheSafeAreaIsNoKeyboard() {
    XCTAssertEqual(KeyboardInsetGuard.inset(viewHeight: 874, guideTop: 840, safeBottom: 34), 0)
    XCTAssertEqual(KeyboardInsetGuard.inset(viewHeight: 667, guideTop: 667, safeBottom: 0), 0)
  }

  func testDockedKeyboardAndHardwareKeyboardBarCountInFull() {
    XCTAssertEqual(KeyboardInsetGuard.inset(viewHeight: 874, guideTop: 538, safeBottom: 34), 336)
    XCTAssertEqual(KeyboardInsetGuard.inset(viewHeight: 874, guideTop: 805, safeBottom: 34), 69)
  }

  func testOnlyMoreThanAPixelApartIsStale() {
    XCTAssertFalse(KeyboardInsetGuard.stale(engine: 1008, real: 1008))
    XCTAssertFalse(KeyboardInsetGuard.stale(engine: 1007.5, real: 1008))
    XCTAssertTrue(KeyboardInsetGuard.stale(engine: 0, real: 1008))
    XCTAssertTrue(KeyboardInsetGuard.stale(engine: 1008, real: 0))
    XCTAssertTrue(KeyboardInsetGuard.stale(engine: 1008, real: 876))
  }
}
