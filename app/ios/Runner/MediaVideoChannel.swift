import AVFoundation
import Flutter
import UIKit

/// The same rules as Android's `MediaVideos` (MediaVideoPlugin.kt).
enum MediaVideos {
  static func localFile(_ path: String?) -> Bool {
    guard let path, path.hasPrefix("/") else { return false }
    var directory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && !directory.boolValue
  }

  static func seek(_ position: Int, duration: Int) -> Int { min(max(position, 0), max(0, duration)) }

  static func speed(_ value: Double?) -> Float {
    let speed = value ?? 1
    return Float(min(max(speed.isFinite ? speed : 1, 0.25), 4))
  }

  /// As shown: turned the way the track says.
  /// shortcut: a non-square pixel shape is not stretched as on Android, add the track's pixelAspectRatio if such a file shows up.
  static func displaySize(_ natural: CGSize, _ transform: CGAffineTransform) -> (width: Int, height: Int) {
    let shown = natural.applying(transform)
    return (Int(abs(shown.width).rounded()), Int(abs(shown.height).rounded()))
  }
}

/// Local materialized videos and sounds (app/lib/media/video.dart): `dsh/media_video`, an
/// AVPlayer onto a Flutter texture, after android/.../media/MediaVideoPlugin.kt. Separate
/// from launch playback (LaunchClipChannel).
///
/// - `open {path, audio}` → `{texture, width, height, durationMs, rotation}` once ready. A
///   turned phone video is composed upright, so `rotation` is always 0. `audio` plays a file
///   without a picture (width and height 0) and adds its `title`, `artist`, `artwork`.
/// - `play`, `pause`, `seek {positionMs}`, `speed {speed}`, `state`, `close`: all by `texture`.
///   One plays at a time. Playing holds the exclusive media membership of the audio session,
///   which a voice call, dictation or read-aloud in progress refuses (`background`: it just
///   doesn't start); a call, an interruption or headphones coming out pause it, and so does
///   the app leaving the front.
/// - `poster {path}` → a small JPEG of the first frame, or null.
final class MediaVideoChannel: NSObject {
  private let channel: FlutterMethodChannel
  private let textures: any FlutterTextureRegistry
  private var clips: [Int64: MediaClip] = [:]
  private let posterWorker = DispatchQueue(label: "dsh-video-poster", qos: .utility)
  private var probing = false

  init(messenger: any FlutterBinaryMessenger, textures: any FlutterTextureRegistry) {
    channel = FlutterMethodChannel(name: "dsh/media_video", binaryMessenger: messenger)
    self.textures = textures
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      self.handle(call, result: result)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(pauseAll), name: UIApplication.willResignActiveNotification, object: nil)
  }

  private static func failure(_ code: String, _ message: String) -> FlutterError {
    FlutterError(code: code, message: message, details: nil)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = arguments(call)
    switch call.method {
    case "open": return open(args["path"] as? String, audio: args["audio"] as? Bool == true, result: result)
    case "poster": return poster(args["path"] as? String, result: result)
    default: break
    }
    let id = (args["texture"] as? NSNumber)?.int64Value ?? -1
    if call.method == "close" {
      close(id)
      return result(nil)
    }
    guard let clip = clips[id], clip.prepared else { return result(Self.failure("closed", "video is closed")) }
    switch call.method {
    case "play":
      guard UIApplication.shared.applicationState == .active else {
        return result(Self.failure("background", "app is not in foreground"))
      }
      result(clip.play() ? nil : Self.failure("background", "audio is in use"))
    case "pause":
      clip.pause()
      result(nil)
    case "seek":
      clip.seek((args["positionMs"] as? NSNumber)?.intValue ?? 0)
      result(nil)
    case "speed":
      clip.setSpeed(MediaVideos.speed((args["speed"] as? NSNumber)?.doubleValue))
      result(nil)
    case "state": result(clip.state)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func open(_ path: String?, audio: Bool, result: @escaping FlutterResult) {
    guard let path, MediaVideos.localFile(path) else {
      return result(Self.failure("invalid", "a local video file is required"))
    }
    for id in Array(clips.keys) { close(id) }
    let clip = MediaClip(url: URL(fileURLWithPath: path), audio: audio)
    let id = textures.register(clip)
    clips[id] = clip
    clip.onFrame = { [weak self] in self?.textures.textureFrameAvailable(id) }
    clip.onFailed = { [weak self] code in self?.close(id, code) }
    clip.prepare(texture: id, result)
  }

  @objc private func pauseAll() {
    for clip in clips.values where clip.prepared { clip.pause() }
  }

  private func close(_ id: Int64, _ code: String = "closed") {
    guard let clip = clips.removeValue(forKey: id) else { return }
    clip.close(code)
    textures.unregisterTexture(id)
  }

  private func poster(_ path: String?, result: @escaping FlutterResult) {
    guard let path, MediaVideos.localFile(path) else {
      return result(Self.failure("invalid", "a local video file is required"))
    }
    // A stuck decoder must not pile up work while cards scroll.
    guard !probing else { return result(nil) }
    probing = true
    var answered = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
      guard !answered else { return }
      answered = true
      result(Self.failure("timeout", "poster extraction timed out"))
    }
    posterWorker.async { [weak self] in
      let generator = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: path)))
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: 512, height: 512)
      let bytes = (try? generator.copyCGImage(at: .zero, actualTime: nil))
        .flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.8) }
      onMain {
        self?.probing = false
        guard !answered else { return }
        answered = true
        result(bytes.map { FlutterStandardTypedData(bytes: $0) })
      }
    }
  }
}

/// One open file. Everything it holds is let go in `close`; the display link, which retains
/// its target, is the one thing that would otherwise keep it alive.
private final class MediaClip: NSObject, FlutterTexture {
  var onFrame: (() -> Void)?
  var onFailed: ((String) -> Void)?
  private(set) var prepared = false

  private let asset: AVURLAsset
  private let audio: Bool
  private let player = AVPlayer()
  private let lease = IOSAudioSessionLease(role: .nativeMedia)
  private var output: AVPlayerItemVideoOutput?
  private var statusWatch: NSKeyValueObservation?
  private var link: CADisplayLink?
  private var frameUntil: CFTimeInterval = 0
  private var pending: FlutterResult?
  private var timeout: DispatchWorkItem?
  private var opened: [String: Any] = [:]
  private var durationMs = 0
  private var speed: Float = 1
  private var ended = false
  private var closed = false

  /// `latest` is read on the raster thread.
  private let lock = NSLock()
  private var latest: CVPixelBuffer?

  init(url: URL, audio: Bool) {
    asset = AVURLAsset(url: url)
    self.audio = audio
    super.init()
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let latest else { return nil }
    return Unmanaged.passRetained(latest)
  }

  func prepare(texture: Int64, _ result: @escaping FlutterResult) {
    pending = result
    opened = ["texture": texture, "rotation": 0]
    let timeout = DispatchWorkItem { [weak self] in self?.onFailed?("timeout") }
    self.timeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: timeout)
    asset.loadValuesAsynchronously(forKeys: ["playable", "tracks", "duration", "commonMetadata"]) { [weak self] in
      onMain { self?.assetLoaded() }
    }
  }

  private func assetLoaded() {
    guard !closed else { return }
    let loaded = ["playable", "tracks", "duration"].allSatisfy {
      asset.statusOfValue(forKey: $0, error: nil) == .loaded
    }
    guard loaded, asset.isPlayable else { onFailed?("unsupported"); return }
    let track = audio ? nil : asset.tracks(withMediaType: .video).first
    let size = track.map { MediaVideos.displaySize($0.naturalSize, $0.preferredTransform) } ?? (width: 0, height: 0)
    guard audio || (size.width > 0 && size.height > 0) else { onFailed?("unsupported"); return }
    let seconds = CMTimeGetSeconds(asset.duration)
    durationMs = seconds.isFinite && seconds > 0 ? Int((seconds * 1000).rounded()) : 0
    opened["width"] = size.width
    opened["height"] = size.height
    opened["durationMs"] = durationMs
    if audio { tags() }

    let item = AVPlayerItem(asset: asset)
    item.audioTimePitchAlgorithm = .timeDomain // A faster voice keeps its pitch.
    if let track {
      // A phone records turned, with the turn in the track: the texture needs it upright.
      if !track.preferredTransform.isIdentity { item.videoComposition = AVVideoComposition(propertiesOf: asset) }
      let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      ])
      item.add(output)
      self.output = output
    }
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(itemEnded), name: .AVPlayerItemDidPlayToEndTime, object: item)
    center.addObserver(self, selector: #selector(itemFailed), name: .AVPlayerItemFailedToPlayToEndTime, object: item)
    player.actionAtItemEnd = .pause
    statusWatch = item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
      onMain { self?.statusChanged() }
    }
    player.replaceCurrentItem(with: item)
  }

  /// What a sound file says about itself: title, artist, cover (unless huge).
  private func tags() {
    guard asset.statusOfValue(forKey: "commonMetadata", error: nil) == .loaded else { return }
    let found = { [asset] (key: AVMetadataKey) in
      AVMetadataItem.metadataItems(from: asset.commonMetadata, withKey: key, keySpace: .common).first
    }
    for (name, key) in [("title", AVMetadataKey.commonKeyTitle), ("artist", .commonKeyArtist)] {
      if let text = found(key)?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
        opened[name] = text
      }
    }
    if let cover = found(.commonKeyArtwork)?.dataValue, !cover.isEmpty, cover.count <= 8 * 1024 * 1024 {
      opened["artwork"] = FlutterStandardTypedData(bytes: cover)
    }
  }

  private func statusChanged() {
    guard !closed, let item = player.currentItem else { return }
    switch item.status {
    case .readyToPlay:
      guard !prepared else { return }
      prepared = true
      timeout?.cancel()
      let done = pending
      pending = nil
      done?(opened)
      wantFrame()
    case .failed: onFailed?(prepared ? "playback" : "unsupported")
    default: break
    }
  }

  /// Posted on any thread.
  @objc private func itemFailed() {
    onMain { [weak self] in self?.onFailed?("playback") }
  }

  /// Posted on any thread. The player has stopped at the end by itself.
  @objc private func itemEnded() {
    onMain { [weak self] in
      guard let self, !self.closed else { return }
      self.ended = true
      self.lease.release()
    }
  }

  /// False when a call, dictation or read-aloud holds the audio session: those are not interrupted.
  func play() -> Bool {
    if !(lease.isHeld && lease.isValid) {
      lease.release()
      // An explicit foreground play may recover the session after an interruption.
      IOSAudioSessionCoordinator.shared.retry(userInitiated: true)
      // The coordinator stops this output itself before anything exclusive takes over.
      lease.setOutputStop { [player] in player.pause() }
      do { try lease.acquire() } catch { return false }
    }
    if ended {
      ended = false
      player.seek(to: .zero)
    }
    player.rate = speed
    guard lease.isValid else {
      pause()
      return false
    }
    wantFrame()
    return true
  }

  func pause() {
    player.pause()
    lease.release()
  }

  func seek(_ positionMs: Int) {
    ended = false
    let time = CMTime(value: CMTimeValue(MediaVideos.seek(positionMs, duration: durationMs)), timescale: 1000)
    player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
      onMain { self?.wantFrame() }
    }
  }

  func setSpeed(_ value: Float) {
    speed = value
    if player.rate != 0 { player.rate = value }
  }

  var state: [String: Any] {
    let seconds = CMTimeGetSeconds(player.currentTime())
    return [
      "positionMs": seconds.isFinite ? max(0, Int((seconds * 1000).rounded())) : 0,
      "durationMs": durationMs,
      "playing": player.rate != 0,
    ]
  }

  /// The display link runs while it plays, and for a moment after opening or seeking so a
  /// paused picture shows the frame it is on.
  private func wantFrame() {
    guard output != nil, !closed else { return }
    frameUntil = CACurrentMediaTime() + 1
    if link == nil {
      let link = CADisplayLink(target: self, selector: #selector(tick))
      link.add(to: .main, forMode: .common)
      self.link = link
    }
    link?.isPaused = false
  }

  @objc private func tick() {
    guard let output else { return }
    let now = CACurrentMediaTime()
    let time = output.itemTime(forHostTime: now)
    if output.hasNewPixelBuffer(forItemTime: time),
      let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
      lock.lock()
      latest = buffer
      lock.unlock()
      onFrame?()
    }
    if player.rate == 0, now > frameUntil { link?.isPaused = true }
  }

  func close(_ code: String) {
    guard !closed else { return }
    closed = true
    timeout?.cancel()
    timeout = nil
    let done = pending
    pending = nil
    done?(FlutterError(code: code, message: "video unavailable", details: nil))
    statusWatch?.invalidate()
    statusWatch = nil
    NotificationCenter.default.removeObserver(self)
    link?.invalidate()
    link = nil
    player.pause()
    player.replaceCurrentItem(with: nil)
    lease.release()
    output = nil
    lock.lock()
    latest = nil
    lock.unlock()
    onFrame = nil
    onFailed = nil
  }
}
