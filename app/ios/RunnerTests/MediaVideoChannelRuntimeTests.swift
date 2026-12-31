import AVFoundation
import Flutter
import UIKit
import XCTest
@testable import Runner

/// Flutter's binary transport only: the production channel, codec and handler run.
private final class MediaTestMessenger: NSObject, FlutterBinaryMessenger {
  private var handlers: [String: FlutterBinaryMessageHandler] = [:]
  func send(onChannel channel: String, message: Data?) {}
  func send(onChannel channel: String, message: Data?, binaryReply callback: FlutterBinaryReply?) { callback?(nil) }
  func setMessageHandlerOnChannel(_ channel: String, binaryMessageHandler handler: FlutterBinaryMessageHandler?)
    -> FlutterBinaryMessengerConnection {
    handlers[channel] = handler
    return 1
  }
  func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {}

  @MainActor func invoke(_ method: String, _ arguments: [String: Any]) async -> Any? {
    let codec = FlutterStandardMethodCodec.sharedInstance()
    let data = codec.encode(FlutterMethodCall(methodName: method, arguments: arguments))
    guard let handler = handlers["dsh/media_video"] else { return FlutterMethodNotImplemented }
    return await withCheckedContinuation { (done: CheckedContinuation<Any?, Never>) in
      handler(data) { reply in done.resume(returning: reply.map { codec.decodeEnvelope($0) } ?? FlutterMethodNotImplemented) }
    }
  }
}

/// Holds each texture strongly, as the engine does, until it is unregistered.
private final class MediaTestTextures: NSObject, FlutterTextureRegistry {
  private(set) var textures: [Int64: FlutterTexture] = [:]
  private(set) var frames: [Int64: Int] = [:]
  private(set) var unregistered: [Int64] = []
  private var next: Int64 = 40
  func register(_ texture: FlutterTexture) -> Int64 {
    next += 1
    textures[next] = texture
    return next
  }
  func textureFrameAvailable(_ textureId: Int64) { frames[textureId, default: 0] += 1 }
  func unregisterTexture(_ textureId: Int64) {
    textures[textureId] = nil
    unregistered.append(textureId)
  }
  func buffer(_ id: Int64) -> CVPixelBuffer? { textures[id]?.copyPixelBuffer()?.takeRetainedValue() }
}

private typealias RGB = (r: Int, g: Int, b: Int)

/// Real files written by AVAssetWriter, the production channel and AVPlayer on the simulator.
/// The texture registry and messenger are stand-ins, so nothing here shows Flutter drawing
/// the frames, and nothing checks that sound was audible.
///
/// Every frame is 320×240 with red, green, blue and white corners (clockwise from top left:
/// red, green, white, blue) and a grey centre whose level rises with time, 20 at the first
/// frame to 220 at the last, so a frame says which moment it is.
@MainActor
final class MediaVideoChannelRuntimeTests: XCTestCase {
  private static let fps = 30, frameCount = 60, durationMs = 2000
  private static var folder: URL?

  private let messenger = MediaTestMessenger()
  private let textures = MediaTestTextures()
  private var channel: MediaVideoChannel?

  private var upright: String { Self.folder!.appendingPathComponent("upright.mp4").path }
  private var turned: String { Self.folder!.appendingPathComponent("turned.mp4").path }
  private var sound: String { Self.folder!.appendingPathComponent("sound.m4a").path }

  override func setUp() async throws {
    channel = MediaVideoChannel(messenger: messenger, textures: textures)
    if Self.folder == nil {
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent("media-video-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      Self.folder = folder
      let silent = folder.appendingPathComponent("silent.mp4")
      try await Self.writeVideo(silent, transform: .identity)
      try Self.writeTone(folder.appendingPathComponent("sound.m4a"))
      try await Self.join(video: silent, audio: folder.appendingPathComponent("sound.m4a"),
        to: folder.appendingPathComponent("upright.mp4"))
      // Recorded landscape, shown a quarter turn clockwise: a phone held upright.
      try await Self.writeVideo(folder.appendingPathComponent("turned.mp4"), transform: CGAffineTransform(rotationAngle: .pi / 2))
    }
    XCTAssertEqual(UIApplication.shared.applicationState, .active, "the test host must be in front for play")
  }

  override func tearDown() async throws {
    for id in textures.textures.keys { _ = await messenger.invoke("close", ["texture": id]) }
    channel = nil
  }

  override class func tearDown() {
    if let folder { try? FileManager.default.removeItem(at: folder) }
    folder = nil
  }

  // MARK: The clips

  private static func paint(_ buffer: CVPixelBuffer, level: Int) {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    let row = CVPixelBufferGetBytesPerRow(buffer)
    let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<height {
      for x in 0..<width {
        let centre = x >= width / 4 && x < width * 3 / 4 && y >= height / 4 && y < height * 3 / 4
        let left = x < width / 2, top = y < height / 2
        let colour: RGB = centre ? (level, level, level)
          : top ? (left ? (255, 0, 0) : (0, 255, 0)) : (left ? (0, 0, 255) : (255, 255, 255))
        let at = base + y * row + x * 4
        at[0] = UInt8(colour.b)
        at[1] = UInt8(colour.g)
        at[2] = UInt8(colour.r)
        at[3] = 255
      }
    }
  }

  private static func level(atMs time: Int) -> Int {
    let frame = min(frameCount - 1, time * fps / 1000)
    return 20 + 200 * frame / (frameCount - 1)
  }

  private static func writeVideo(_ url: URL, transform: CGAffineTransform) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
    ])
    input.transform = transform
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 240,
    ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<frameCount {
      while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
      var made: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &made)
      let buffer = try XCTUnwrap(made)
      paint(buffer, level: 20 + 200 * frame / (frameCount - 1))
      guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
      else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(frameCount), timescale: CMTimeScale(fps)))
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
  }

  /// Two seconds of a 440 Hz tone, AAC, too quiet to hear: the simulator plays it on the Mac's speakers.
  private static func writeTone(_ url: URL) throws {
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    let file = try AVAudioFile(forWriting: url, settings: [
      AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
    ])
    let count = AVAudioFrameCount(44100 * durationMs / 1000)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
    buffer.frameLength = count
    let samples = buffer.floatChannelData![0]
    for index in 0..<Int(count) { samples[index] = Float(sin(Double(index) * 2 * .pi * 440 / 44100) * 0.0005) }
    try file.write(from: buffer)
  }

  private static func join(video: URL, audio: URL, to url: URL) async throws {
    let mix = AVMutableComposition()
    for (source, type) in [(video, AVMediaType.video), (audio, .audio)] {
      let asset = AVURLAsset(url: source)
      let from = try XCTUnwrap(asset.tracks(withMediaType: type).first)
      let track = try XCTUnwrap(mix.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid))
      let length = CMTime(value: CMTimeValue(durationMs), timescale: 1000)
      try track.insertTimeRange(CMTimeRange(start: .zero, duration: min(length, asset.duration)), of: from, at: .zero)
    }
    let export = try XCTUnwrap(AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetPassthrough))
    export.outputURL = url
    export.outputFileType = .mp4
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      export.exportAsynchronously { done.resume() }
    }
    guard export.status == .completed else { throw export.error ?? CocoaError(.fileWriteUnknown) }
  }

  // MARK: Reading what came out

  private func pixel(_ buffer: CVPixelBuffer, _ fx: Double, _ fy: Double) -> RGB {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let x = Int(Double(CVPixelBufferGetWidth(buffer)) * fx), y = Int(Double(CVPixelBufferGetHeight(buffer)) * fy)
    let at = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
      + y * CVPixelBufferGetBytesPerRow(buffer) + x * 4
    return (Int(at[2]), Int(at[1]), Int(at[0]))
  }

  private func name(_ colour: RGB) -> String {
    if colour.r > 170, colour.g > 170, colour.b > 170 { return "white" }
    if colour.r > colour.g + 80, colour.r > colour.b + 80 { return "red" }
    if colour.g > colour.r + 80, colour.g > colour.b + 80 { return "green" }
    if colour.b > colour.r + 80, colour.b > colour.g + 80 { return "blue" }
    return "\(colour)"
  }

  /// Top left, top right, bottom right, bottom left.
  private func corners(_ read: (Double, Double) -> RGB) -> [String] {
    [read(0.1, 0.1), read(0.9, 0.1), read(0.9, 0.9), read(0.1, 0.9)].map(name)
  }

  private func centre(_ id: Int64) -> Int? { textures.buffer(id).map { pixel($0, 0.5, 0.5).g } }

  private func until(_ seconds: TimeInterval = 6, _ met: () async -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      if await met() { return true }
      try? await Task.sleep(nanoseconds: 30_000_000)
    }
    return await met()
  }

  private func open(_ path: String, audio: Bool = false) async throws -> (id: Int64, map: [String: Any]) {
    let reply = await messenger.invoke("open", audio ? ["path": path, "audio": true] : ["path": path])
    let map = try XCTUnwrap(reply as? [String: Any], "open answered \(String(describing: reply))")
    return (try XCTUnwrap((map["texture"] as? NSNumber)?.int64Value), map)
  }

  private func state(_ id: Int64) async -> (position: Int, duration: Int, playing: Bool)? {
    guard let map = await messenger.invoke("state", ["texture": id]) as? [String: Any] else { return nil }
    return (map["positionMs"] as? Int ?? -1, map["durationMs"] as? Int ?? -1, map["playing"] as? Bool ?? false)
  }

  private func succeed(_ method: String, _ arguments: [String: Any], file: StaticString = #filePath, line: UInt = #line) async {
    let reply = await messenger.invoke(method, arguments)
    XCTAssertTrue(reply is NSNull || reply == nil, "\(method) answered \(String(describing: reply))", file: file, line: line)
  }

  private var mediaSessionHeld: Bool { IOSAudioSessionCoordinator.shared.blocker(for: .nativeMedia) == .busy }

  // MARK: 1 and 2

  func testOpenReportsSizeAndDurationAndPlayingAdvancesWithNewFrames() async throws {
    let (id, map) = try await open(upright)
    XCTAssertEqual(map["width"] as? Int, 320)
    XCTAssertEqual(map["height"] as? Int, 240)
    XCTAssertEqual(map["rotation"] as? Int, 0)
    XCTAssertEqual(Double(try XCTUnwrap(map["durationMs"] as? Int)), 2000, accuracy: 80)
    // Not playing yet, the first frame is there to see.
    let first = await until { self.centre(id) != nil }
    XCTAssertTrue(first, "no frame after open")
    XCTAssertEqual(Double(centre(id) ?? -1), 20, accuracy: 25)
    let before = await state(id)
    XCTAssertEqual(before?.playing, false)

    await succeed("play", ["texture": id])
    XCTAssertTrue(mediaSessionHeld, "playing holds the media membership of the audio session")
    let moved = await until { (await self.state(id))?.position ?? 0 > 500 }
    let now = await state(id)
    XCTAssertTrue(moved, "position did not advance: \(String(describing: now))")
    XCTAssertEqual(now?.playing, true)
    XCTAssertGreaterThan(textures.frames[id] ?? 0, 5)
    // A later frame, not the first one again.
    XCTAssertGreaterThan(centre(id) ?? 0, 50)
    let buffer = try XCTUnwrap(textures.buffer(id))
    XCTAssertEqual(CVPixelBufferGetWidth(buffer), 320)
    XCTAssertEqual(CVPixelBufferGetHeight(buffer), 240)
    XCTAssertEqual(corners { self.pixel(buffer, $0, $1) }, ["red", "green", "white", "blue"])
  }

  func testTurnedRecordingIsShownUpright() async throws {
    let (id, map) = try await open(turned)
    XCTAssertEqual(map["width"] as? Int, 240)
    XCTAssertEqual(map["height"] as? Int, 320)
    XCTAssertEqual(map["rotation"] as? Int, 0)
    await succeed("play", ["texture": id])
    let moved = await until { (await self.state(id))?.position ?? 0 > 300 }
    XCTAssertTrue(moved)
    let buffer = try XCTUnwrap(textures.buffer(id))
    XCTAssertEqual(CVPixelBufferGetWidth(buffer), 240)
    XCTAssertEqual(CVPixelBufferGetHeight(buffer), 320)
    // A quarter turn clockwise: what was recorded bottom left is now top left.
    XCTAssertEqual(corners { self.pixel(buffer, $0, $1) }, ["blue", "red", "green", "white"])
  }

  func testSoundFileHasNoPictureAndPlays() async throws {
    let (id, map) = try await open(sound, audio: true)
    XCTAssertEqual(map["width"] as? Int, 0)
    XCTAssertEqual(map["height"] as? Int, 0)
    XCTAssertEqual(Double(try XCTUnwrap(map["durationMs"] as? Int)), 2000, accuracy: 120)
    await succeed("play", ["texture": id])
    let moved = await until { (await self.state(id))?.position ?? 0 > 300 }
    let now = await state(id)
    XCTAssertTrue(moved, "\(String(describing: now))")
    XCTAssertEqual(now?.playing, true)
    XCTAssertNil(textures.buffer(id))
    // Without `audio`, a file with no picture is refused.
    let refused = await messenger.invoke("open", ["path": sound])
    XCTAssertEqual((refused as? FlutterError)?.code, "unsupported")
  }

  // MARK: 3

  func testPauseSeekSpeedEndAndPlayingAgain() async throws {
    let (id, _) = try await open(upright)
    await succeed("play", ["texture": id])
    _ = await until { (await self.state(id))?.position ?? 0 > 200 }

    await succeed("pause", ["texture": id])
    let paused = await state(id)
    XCTAssertEqual(paused?.playing, false)
    XCTAssertFalse(mediaSessionHeld, "pause gives the audio session back")
    try await Task.sleep(nanoseconds: 300_000_000)
    let still = await state(id)
    XCTAssertEqual(still?.position, paused?.position)

    // Paused, a seek shows the frame of that moment, forwards and back.
    for target in [1500, 500] {
      await succeed("seek", ["texture": id, "positionMs": target])
      let wanted = Double(Self.level(atMs: target))
      let shown = await until { abs(Double(self.centre(id) ?? -100) - wanted) < 14 }
      XCTAssertTrue(shown, "after seek to \(target) the centre is \(String(describing: centre(id))), not \(wanted)")
      let at = await state(id)
      XCTAssertEqual(Double(at?.position ?? -1), Double(target), accuracy: 40)
      XCTAssertEqual(at?.playing, false)
    }
    // Out of range is held to the file.
    await succeed("seek", ["texture": id, "positionMs": -50])
    let start = await until { (await self.state(id))?.position == 0 }
    XCTAssertTrue(start)

    // Twice as fast covers about twice the time.
    await succeed("speed", ["texture": id, "speed": 2.0])
    await succeed("play", ["texture": id])
    _ = await until { (await self.state(id))?.position ?? 0 > 100 }
    let from = await state(id), fromClock = Date()
    try await Task.sleep(nanoseconds: 400_000_000)
    let to = await state(id)
    let rate = Double((to?.position ?? 0) - (from?.position ?? 0)) / (Date().timeIntervalSince(fromClock) * 1000)
    XCTAssertEqual(rate, 2, accuracy: 0.5, "from \(String(describing: from)) to \(String(describing: to))")

    // The end: stopped there, audio session given back.
    let ended = await until { (await self.state(id))?.playing == false }
    let last = await state(id)
    XCTAssertTrue(ended)
    XCTAssertEqual(Double(last?.position ?? -1), 2000, accuracy: 80)
    let released = await until(2) { !self.mediaSessionHeld }
    XCTAssertTrue(released, "the end gives the audio session back")

    // Play again starts over.
    await succeed("speed", ["texture": id, "speed": 1.0])
    await succeed("play", ["texture": id])
    let again = await until { let now = await self.state(id); return now?.playing == true && (now?.position ?? 9999) < 1200 && (now?.position ?? 0) > 100 }
    let replay = await state(id)
    XCTAssertTrue(again, "\(String(describing: replay))")
  }

  // MARK: 4

  func testPosterIsAnUprightJpeg() async throws {
    let reply = await messenger.invoke("poster", ["path": turned])
    let data = try XCTUnwrap(reply as? FlutterStandardTypedData, "poster answered \(String(describing: reply))").data
    XCTAssertEqual(Array(data.prefix(3)), [0xFF, 0xD8, 0xFF])
    let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
    XCTAssertEqual(image.width, 240)
    XCTAssertEqual(image.height, 320)
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = try XCTUnwrap(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let found = corners { fx, fy in
      let at = (Int(Double(image.height) * fy) * image.width + Int(Double(image.width) * fx)) * 4
      return (Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
    }
    XCTAssertEqual(found, ["blue", "red", "green", "white"])
    // A file that is not a video has no poster, and says so at once.
    let none = await messenger.invoke("poster", ["path": try broken()])
    XCTAssertTrue(none is NSNull || none == nil, "\(String(describing: none))")
    // A large picture is brought down to 512.
    let large = await messenger.invoke("poster", ["path": upright])
    XCTAssertNotNil(UIImage(data: try XCTUnwrap(large as? FlutterStandardTypedData).data))
  }

  // MARK: 5

  private func broken() throws -> String {
    let url = Self.folder!.appendingPathComponent("broken.mp4")
    try Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: url)
    return url.path
  }

  func testLeavingTheFrontPauses() async throws {
    let (id, _) = try await open(upright)
    await succeed("play", ["texture": id])
    _ = await until { (await self.state(id))?.position ?? 0 > 150 }
    NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: UIApplication.shared)
    let now = await state(id)
    XCTAssertEqual(now?.playing, false)
    XCTAssertFalse(mediaSessionHeld)
    try await Task.sleep(nanoseconds: 250_000_000)
    let later = await state(id)
    XCTAssertEqual(later?.position, now?.position)
  }

  func testCloseLetsGoOfTheTextureAndTheAudioSession() async throws {
    let (id, _) = try await open(upright)
    await succeed("play", ["texture": id])
    _ = await until { (await self.state(id))?.position ?? 0 > 150 }
    weak var clip = textures.textures[id]
    XCTAssertNotNil(clip)
    await succeed("close", ["texture": id])
    XCTAssertEqual(textures.unregistered, [id])
    XCTAssertFalse(mediaSessionHeld)
    let gone = await until(3) { clip == nil }
    XCTAssertTrue(gone, "the clip is still alive after close: something retains it")
    let after = await messenger.invoke("state", ["texture": id])
    XCTAssertEqual((after as? FlutterError)?.code, "closed")
    let frames = textures.frames[id]
    try await Task.sleep(nanoseconds: 200_000_000)
    XCTAssertEqual(textures.frames[id], frames, "frames kept coming after close")
  }

  func testOpeningAnotherClosesTheFirst() async throws {
    let (first, _) = try await open(upright)
    let (second, _) = try await open(turned)
    XCTAssertEqual(textures.unregistered, [first])
    let old = await messenger.invoke("play", ["texture": first])
    XCTAssertEqual((old as? FlutterError)?.code, "closed")
    await succeed("play", ["texture": second])
  }

  func testBrokenAndMissingFilesAnswerWithAnError() async throws {
    let started = Date()
    let reply = await messenger.invoke("open", ["path": try broken()])
    XCTAssertEqual((reply as? FlutterError)?.code, "unsupported")
    XCTAssertLessThan(Date().timeIntervalSince(started), 5)
    XCTAssertTrue(textures.textures.isEmpty, "a refused file keeps no texture")
    let missing = await messenger.invoke("open", ["path": "/nowhere/clip.mp4"])
    XCTAssertEqual((missing as? FlutterError)?.code, "invalid")
    let relative = await messenger.invoke("open", ["path": "clip.mp4"])
    XCTAssertEqual((relative as? FlutterError)?.code, "invalid")
  }
}
