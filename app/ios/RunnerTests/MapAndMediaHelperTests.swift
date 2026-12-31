import XCTest
@testable import Runner

/// The pure rules behind `dsh/companion_maps` and `dsh/media_video`. Nothing here opens
/// Maps or plays a file.
final class MapAndMediaHelperTests: XCTestCase {
  func testAddressIsOneEncodedQueryValue() {
    // The same bytes as Dart's Uri.encodeComponent (companion_maps_ios_test.dart).
    XCTAssertEqual(
      CompanionMapAddress.url(" 文华路 18 号 & A座（入口😀）；q=1#x+y ")?.absoluteString,
      "https://maps.apple.com/?q=%20%E6%96%87%E5%8D%8E%E8%B7%AF%2018%20%E5%8F%B7%20%26%20A%E5%BA%A7"
        + "%EF%BC%88%E5%85%A5%E5%8F%A3%F0%9F%98%80%EF%BC%89%EF%BC%9Bq%3D1%23x%2By%20")
    XCTAssertEqual(CompanionMapAddress.url("a-b_c.d!e~f*g'h(i)")?.absoluteString,
      "https://maps.apple.com/?q=a-b_c.d!e~f*g'h(i)")
    XCTAssertNil(CompanionMapAddress.url("  \n"))
    XCTAssertNil(CompanionMapAddress.url("a\0b"))
  }

  func testSeekAndSpeedStayInRange() {
    XCTAssertEqual(MediaVideos.seek(-5, duration: 1000), 0)
    XCTAssertEqual(MediaVideos.seek(1500, duration: 1000), 1000)
    XCTAssertEqual(MediaVideos.seek(10, duration: -1), 0)
    XCTAssertEqual(MediaVideos.speed(nil), 1)
    XCTAssertEqual(MediaVideos.speed(.nan), 1)
    XCTAssertEqual(MediaVideos.speed(0.1), 0.25)
    XCTAssertEqual(MediaVideos.speed(9), 4)
    XCTAssertEqual(MediaVideos.speed(1.5), 1.5)
  }

  func testTurnedVideoReportsTheSizeAsShown() {
    let natural = CGSize(width: 1920, height: 1080)
    XCTAssertTrue(MediaVideos.displaySize(natural, .identity) == (1920, 1080))
    // A portrait phone recording: a quarter turn stored in the track.
    XCTAssertTrue(MediaVideos.displaySize(natural, CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)) == (1080, 1920))
    XCTAssertTrue(MediaVideos.displaySize(natural, CGAffineTransform(rotationAngle: .pi)) == (1920, 1080))
  }

  func testOnlyAnAbsoluteExistingFileIsLocal() {
    XCTAssertFalse(MediaVideos.localFile(nil))
    XCTAssertFalse(MediaVideos.localFile("relative.mp4"))
    XCTAssertFalse(MediaVideos.localFile(NSTemporaryDirectory()))
    XCTAssertTrue(MediaVideos.localFile(Bundle(for: Self.self).bundlePath + "/Info.plist"))
  }
}
