import AVFoundation
import Flutter
import SoundAnalysis
import Speech
import UIKit

// dsh/voice and its events, after android/.../voice/VoicePlugin.kt: the system's
// recognizer with partial results, and a 16 kHz PCM recorder for the engine's own
// recognizer. Everything but the audio tap runs on the main thread.

private typealias VoiceEmit = ([String: Any]) -> Void

private protocol VoiceSession: AnyObject {
  /// The `VoiceError` code for losing the microphone.
  var audioFailure: Int { get }
  func start() throws
  func finish(_ result: @escaping FlutterResult)
  func discard()
}

final class VoiceChannel: NSObject, FlutterStreamHandler {
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?
  private var session: VoiceSession?
  private var sessionId: Int?
  private var pcmSession: Int?

  init(messenger: any FlutterBinaryMessenger) {
    methods = FlutterMethodChannel(name: "dsh/voice", binaryMessenger: messenger)
    events = FlutterEventChannel(name: "dsh/voice/events", binaryMessenger: messenger)
    super.init()
    events.setStreamHandler(self)
    methods.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      self.handle(call, result: result)
    }
  }

  deinit {
    // Keep the already-created session alive until main-thread discard. Its
    // microphone's revocation handler remains effective while cleanup waits.
    let old = session
    IOSAudioMainThreadCleanup { old?.discard() }.perform()
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    endSession()
    return nil
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = arguments(call)
    switch call.method {
    case "capabilities":
      let speech = SFSpeechRecognizer.authorizationStatus()
      let refused = speech == .denied || speech == .restricted
      result([
        "recognizer": !refused && Self.recognizer(nil)?.isAvailable == true,
        "recorder": AVAudioSession.sharedInstance().isInputAvailable,
        // The recognizer listens through pauses until `stop` (RecognizerSession).
        "continuous": true,
      ])
    case "permission":
      result(AVAudioSession.sharedInstance().recordPermission == .granted ? "granted" : "denied")
    case "requestPermission": requestPermission(result)
    case "openSettings": openAppSettings(UIApplication.openSettingsURLString, result: result)
    case "startRecognizer": startRecognizer(args, result: result)
    case "startRecorder":
      let seconds = min(max(args["maxSeconds"] as? Int ?? 60, 1), 600)
      begin(args, result: result) { RecorderSession(maxSeconds: seconds, emit: $0) }
    case "streamingPcm": streamingPcm(args, result: result)
    case "stop":
      guard let session else { return result(nil) }
      session.finish(result)
    case "cancel":
      endSession()
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  /// 20 ms frames of the running recorder for the live words (voice/streaming_pcm.dart);
  /// without `source` it ends them. A call's microphone belongs to dsh/speech:
  /// that source stays unimplemented here, as it was.
  private func streamingPcm(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let id = args["pcmSession"] as? Int else { return result(Self.failure("arguments", code: 5)) }
    guard let source = args["source"] as? String else {
      if pcmSession == id {
        pcmSession = nil
        (session as? RecorderSession)?.onFrame = nil
      }
      return result(nil)
    }
    guard source == "dictation" else { return result(FlutterMethodNotImplemented) }
    guard let recorder = session as? RecorderSession else { return result(Self.failure("audio", code: 100)) }
    pcmSession = id
    recorder.onFrame = { [weak self] frame in
      guard let self, self.pcmSession == id else { return }
      self.sink?([
        "type": "pcm", "bytes": FlutterStandardTypedData(bytes: frame), "rate": 16_000,
        "source": source, "pcmSession": id,
      ])
    }
    result(nil)
  }

  /// The microphone is what's asked for; the recognizer's own question comes with
  /// it, so dictating doesn't stop for a second dialog. Refused, the recorder works
  /// without it and `capabilities` stops offering the recognizer.
  private func requestPermission(_ result: @escaping FlutterResult) {
    let audio = AVAudioSession.sharedInstance()
    switch audio.recordPermission {
    case .granted: askSpeech { result("granted") }
    case .denied: result("blocked")
    default:
      audio.requestRecordPermission { granted in
        onMain {
          if granted {
            self.askSpeech { result("granted") }
          } else {
            result("denied")
          }
        }
      }
    }
  }

  private func askSpeech(then done: @escaping () -> Void) {
    guard SFSpeechRecognizer.authorizationStatus() == .notDetermined else { return done() }
    SFSpeechRecognizer.requestAuthorization { _ in onMain(done) }
  }

  private func startRecognizer(_ args: [String: Any], result: @escaping FlutterResult) {
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
      return result(Self.failure("permission", code: 9))
    }
    guard let recognizer = Self.recognizer(args["language"] as? String) else {
      return result(Self.failure("recognizer", code: 12))
    }
    guard recognizer.isAvailable else { return result(Self.failure("recognizer", code: 2)) }
    begin(args, result: result) { RecognizerSession(recognizer: recognizer, emit: $0) }
  }

  private func begin(
    _ args: [String: Any],
    result: @escaping FlutterResult,
    make: (@escaping VoiceEmit) -> VoiceSession
  ) {
    guard let id = args["sessionId"] as? Int else { return result(Self.failure("arguments", code: 5)) }
    endSession()
    guard AVAudioSession.sharedInstance().recordPermission == .granted else {
      return result(Self.failure("permission", code: 9))
    }
    // A valid foreground start entry may retry after reset. Dart's existing
    // system->recorder fallback also calls startRecorder; this ABI has no
    // origin field and cannot prove a new physical tap. Queries and automatic
    // foreground callbacks do not clear reset; invalid input returns above.
    let activeStartEntry = UIApplication.shared.applicationState == .active
      && UIApplication.shared.isProtectedDataAvailable
    if activeStartEntry { IOSAudioSessionCoordinator.shared.retry(userInitiated: true) }
    let next = make { [weak self] event in self?.send(event, from: id) }
    do {
      try next.start()
      session = next
      sessionId = id
      result(nil)
    } catch {
      next.discard()
      result(Self.failure("audio", code: next.audioFailure))
    }
  }

  private func send(_ event: [String: Any], from id: Int) {
    guard id == sessionId else { return }
    var event = event
    event["sessionId"] = id
    sink?(event)
    if event["type"] as? String == "end" {
      session = nil
      sessionId = nil
    }
  }

  private func endSession() {
    session?.discard()
    session = nil
    sessionId = nil
    pcmSession = nil
  }

  /// The language asked for, else the phone's, then the others the person reads: `en_CN` and the like
  /// have no recognizer of their own.
  private static func recognizer(_ language: String?) -> SFSpeechRecognizer? {
    if let language, let chosen = SFSpeechRecognizer(locale: Locale(identifier: language)) { return chosen }
    return SFSpeechRecognizer()
      ?? Locale.preferredLanguages.lazy.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }.first
  }

  private static func failure(_ code: String, code voiceCode: Int) -> FlutterError {
    FlutterError(code: code, message: nil, details: ["code": voiceCode])
  }
}

// MARK: - The system's recognizer

/// What a dictation that listens through pauses has heard, and whether to go on
/// listening when the recognizer ends a stretch on its own (a pause, its time
/// limit, an error): only `stop` ends the dictation.
struct IOSDictationText {
  /// The stretches the recognizer has finished, joined.
  private(set) var settled = ""
  private var current = ""
  private var barren = 0

  var text: String { Self.joined(settled, current) }

  /// In UTF-16 units, what Dart counts in.
  var settledLength: Int { settled.utf16.count }

  mutating func hear(_ partial: String) { current = partial }

  /// The stretch is over, with [final] as its text when the recognizer gave one.
  /// False when listening again is pointless: three stretches in a row ended
  /// within a second without a word, which is a recognizer that will not run.
  mutating func settle(_ final: String?, after seconds: Double) -> Bool {
    if let final, !final.isEmpty { current = final }
    let heard = !current.isEmpty
    settled = text
    current = ""
    if heard || seconds >= 1 {
      barren = 0
      return true
    }
    barren += 1
    return barren < 3
  }

  /// Latin words on both sides of the seam get a space; CJK does not.
  static func joined(_ left: String, _ right: String) -> String {
    guard let a = left.unicodeScalars.last, let b = right.unicodeScalars.first else { return left + right }
    let word = { (u: Unicode.Scalar) in u.isASCII && (u.properties.isAlphabetic || u.properties.numericType != nil) }
    return (word(a) || ",.!?;:".unicodeScalars.contains(a)) && word(b) ? left + " " + right : left + right
  }
}

/// The request the tap feeds, swapped on the main thread between stretches.
private final class RecognitionFeed {
  private let lock = NSLock()
  private var request: SFSpeechAudioBufferRecognitionRequest?

  func replace(_ next: SFSpeechAudioBufferRecognitionRequest?) {
    lock.lock()
    request = next
    lock.unlock()
  }

  func append(_ buffer: AVAudioPCMBuffer) {
    lock.lock()
    request?.append(buffer)
    lock.unlock()
  }
}

private final class RecognizerSession: VoiceSession {
  let audioFailure = 3

  private let recognizer: SFSpeechRecognizer
  private let emit: VoiceEmit
  private let microphone = Microphone()
  private let feed = RecognitionFeed()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var heardText = IOSDictationText()
  private var stretch = 0
  private var stretchStart = 0.0
  private var finishing = false
  private var over = false

  init(recognizer: SFSpeechRecognizer, emit: @escaping VoiceEmit) {
    self.recognizer = recognizer
    self.emit = emit
    microphone.onRevoked = { [weak self] in
      guard let self, !self.over else { return }
      self.discard()
      self.emit(["type": "error", "code": self.audioFailure])
      self.emit(["type": "end"])
    }
  }

  func start() throws {
    try microphone.start { [feed, emit = self.emit] buffer in
      feed.append(buffer)
      paced(inputLevels(buffer)) { emit(["type": "level", "value": $0]) }
    }
    listen()
  }

  /// One stretch of speech: the recognizer ends it at a pause or at its own
  /// time limit, and the next one starts on the same open microphone.
  private func listen() {
    let next = SFSpeechAudioBufferRecognitionRequest()
    next.shouldReportPartialResults = true
    // On the phone when it can be: what's said stays here.
    next.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
    request = next
    feed.replace(next)
    stretch += 1
    stretchStart = ProcessInfo.processInfo.systemUptime
    let id = stretch
    task = recognizer.recognitionTask(with: next) { [weak self] result, error in
      onMain { self?.heard(result, error, in: id) }
    }
  }

  /// The final text arrives as an event, as it does on Android.
  func finish(_ result: @escaping FlutterResult) {
    finishing = true
    microphone.stop()
    request?.endAudio()
    result(nil)
  }

  func discard() {
    over = true
    microphone.stop()
    feed.replace(nil)
    request?.endAudio()
    task?.cancel()
    task = nil
  }

  private func heard(_ result: SFSpeechRecognitionResult?, _ error: Error?, in id: Int) {
    guard !over, id == stretch else { return }
    if let result, !result.isFinal {
      heardText.hear(result.bestTranscription.formattedString)
      return emit(["type": "partial", "text": heardText.text, "settled": heardText.settledLength])
    }
    let seconds = ProcessInfo.processInfo.systemUptime - stretchStart
    let again = heardText.settle(result?.bestTranscription.formattedString, after: seconds)
    if again, !finishing {
      emit(["type": "partial", "text": heardText.text, "settled": heardText.settledLength])
      return listen()
    }
    discard()
    if !heardText.text.isEmpty {
      emit(["type": "final", "text": heardText.text])
    } else {
      emit(["type": "error", "code": error.map(Self.code) ?? 7])
    }
    emit(["type": "end"])
  }

  /// `kAFAssistantErrorDomain`'s codes as the `SpeechRecognizer.ERROR_*` ones Dart's
  /// messages are keyed on.
  private static func code(_ error: Error) -> Int {
    switch (error as NSError).code {
    case 1110: return 7  // No speech detected.
    case 1700: return 9  // Not authorized.
    case 203: return 2  // Retry: the service couldn't be reached.
    default: return 5
    }
  }
}

// MARK: - The recorder

private final class RecorderSession: VoiceSession {
  let audioFailure = 100

  private static let sampleRate = 16_000
  private static let bytesPerSample = 2

  private let emit: VoiceEmit
  private let maxBytes: Int
  private let microphone = Microphone()
  private var pcm = Data()
  private var over = false

  /// 640-byte (20 ms) frames as they are recorded, on the main thread.
  var onFrame: ((Data) -> Void)? { didSet { pending = Data() } }
  private var pending = Data()

  init(maxSeconds: Int, emit: @escaping VoiceEmit) {
    maxBytes = maxSeconds * Self.sampleRate * Self.bytesPerSample
    self.emit = emit
    microphone.onRevoked = { [weak self] in
      guard let self, !self.over else { return }
      self.discard()
      self.emit(["type": "error", "code": self.audioFailure])
      self.emit(["type": "end"])
    }
  }

  func start() throws {
    guard
      let target = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: Double(Self.sampleRate),
        channels: 1,
        interleaved: true
      )
    else { throw NoMicrophone() }
    var converter: AVAudioConverter?
    try microphone.start { [weak self] buffer in
      if converter == nil { converter = AVAudioConverter(from: buffer.format, to: target) }
      guard let active = converter, let chunk = Self.converted(buffer, with: active, to: target) else { return }
      onMain { self?.add(chunk) }
      paced(inputLevels(buffer)) { self?.level($0) }
    }
  }

  func finish(_ result: @escaping FlutterResult) {
    microphone.stop()
    // Queued behind what the tap had already sent here.
    onMain { [self] in
      over = true
      result(pcm.isEmpty ? nil : FlutterStandardTypedData(bytes: Self.wav(pcm)))
      emit(["type": "end"])
    }
  }

  func discard() {
    over = true
    microphone.stop()
    pcm = Data()
  }

  private func level(_ value: Double) {
    if !over { emit(["type": "level", "value": value]) }
  }

  private func add(_ chunk: Data) {
    guard !over else { return }
    if let onFrame {
      pending.append(chunk)
      while pending.count >= 640 {
        onFrame(Data(pending.prefix(640)))
        pending = pending.dropFirst(640)
      }
    }
    guard pcm.count < maxBytes else { return }
    pcm.append(chunk.prefix(maxBytes - pcm.count))
    if pcm.count >= maxBytes { emit(["type": "limit"]) }
  }

  private static func converted(
    _ buffer: AVAudioPCMBuffer,
    with converter: AVAudioConverter,
    to target: AVAudioFormat
  ) -> Data? {
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
    var handed = false
    var failure: NSError?
    let status = converter.convert(to: out, error: &failure) { _, state in
      if handed {
        state.pointee = .noDataNow
        return nil
      }
      handed = true
      state.pointee = .haveData
      return buffer
    }
    guard status != .error, out.frameLength > 0, let samples = out.int16ChannelData?[0] else { return nil }
    return Data(bytes: samples, count: Int(out.frameLength) * bytesPerSample)
  }

  /// 16 kHz mono PCM16, what the engine's recognizer reads.
  private static func wav(_ pcm: Data) -> Data {
    var data = Data()
    func tag(_ text: String) { data.append(contentsOf: text.utf8) }
    func put<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    tag("RIFF")
    put(UInt32(36 + pcm.count))
    tag("WAVE")
    tag("fmt ")
    put(UInt32(16))
    put(UInt16(1))
    put(UInt16(1))
    put(UInt32(sampleRate))
    put(UInt32(sampleRate * bytesPerSample))
    put(UInt16(bytesPerSample))
    put(UInt16(bytesPerSample * 8))
    tag("data")
    put(UInt32(pcm.count))
    data.append(pcm)
    return data
  }
}

// MARK: - The microphone

private struct NoMicrophone: Error {}

/// A main-thread recording lease. The coordinator retains the original App
/// baseline; a preempted PiP tuple is never saved here and later resurrected.
private final class Microphone {
  var onRevoked: (() -> Void)?
  private let engine = AVAudioEngine()
  private let audio = IOSAudioSessionLease(role: .recording)
  private var tapInstalled = false
  private var running = false

  init() {
    audio.onRevoked = { [weak self] _ in
      guard let self else { return }
      let wasRunning = self.running
      self.stop()
      if wasRunning { self.onRevoked?() }
    }
  }

  /// [tap] runs on the audio thread.
  func start(tap: @escaping (AVAudioPCMBuffer) -> Void) throws {
    precondition(Thread.isMainThread)
    guard !running, !audio.isHeld else { throw NoMicrophone() }
    do {
      // Kept by the coordinator independently of this object's weak callback.
      // It stops capture before reconfiguration even while deinit is queued.
      audio.setOutputStop { [engine] in _ = DshAudioTryEngineStop(engine) }
      try audio.acquire()
      let input = engine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else { throw NoMicrophone() }
      if DshAudioTryInstallTap(input, 0, 1024, format, { buffer, _ in tap(buffer) }) != nil {
        throw NoMicrophone()
      }
      tapInstalled = true
      if DshAudioTryEngineStart(engine) != nil { throw NoMicrophone() }
      guard audio.isValid else { throw NoMicrophone() }
      running = true
    } catch {
      stop()
      throw error
    }
  }

  func stop() {
    precondition(Thread.isMainThread)
    running = false
    if tapInstalled {
      tapInstalled = false
      _ = DshAudioTryRemoveTap(engine.inputNode, 0)
    }
    _ = DshAudioTryEngineStop(engine)
    audio.release()
  }

  deinit {
    let engine = engine
    let audio = audio
    let installed = tapInstalled
    IOSAudioMainThreadCleanup {
      _ = DshAudioTryEngineStop(engine)
      if installed { _ = DshAudioTryRemoveTap(engine.inputNode, 0) }
      audio.release()
    }.perform()
  }
}

/// 0 (silence) to 1, over the range speech covers at the phone's microphone.
private func inputLevel(_ buffer: AVAudioPCMBuffer) -> Double {
  guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
  return inputLevel(samples, 0..<Int(buffer.frameLength))
}

private func inputLevel(_ samples: UnsafePointer<Float>, _ range: Range<Int>) -> Double {
  var sum: Float = 0
  for index in range { sum += samples[index] * samples[index] }
  let decibels = 20 * log10(max((sum / Float(range.count)).squareRoot(), 0.000_001))
  return Double(min(max((decibels + 50) / 40, 0), 1))
}

/// A level for every ~20 ms of [buffer], and the seconds between them: the tap
/// may hand over 100 ms at a time however little it is asked for, and the
/// dictation bars move with each level.
private func inputLevels(_ buffer: AVAudioPCMBuffer) -> (values: [Double], interval: Double) {
  guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return ([], 0) }
  let count = Int(buffer.frameLength)
  let window = max(Int(buffer.format.sampleRate / 50), 1)
  var values: [Double] = []
  var start = 0
  while start < count {
    let end = min(start + window, count)
    values.append(inputLevel(samples, start..<end))
    start = end
  }
  return (values, Double(window) / buffer.format.sampleRate)
}

/// Hands [levels] to the main thread one interval apart, in order.
private func paced(_ levels: (values: [Double], interval: Double), _ emit: @escaping (Double) -> Void) {
  for (index, value) in levels.values.enumerated() {
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * levels.interval) { emit(value) }
  }
}

/// Network PCM chunks are byte-framed, not sample-framed. A 16-bit sample may
/// straddle two chunks; dropping either chunk turns speech into stutter.
struct IOSPCMChunkJoiner {
  private var carry: UInt8?
  private(set) var oddChunks = 0

  mutating func append(_ chunk: Data) -> Data {
    var result = Data()
    if let carry { result.append(carry) }
    result.append(chunk)
    carry = nil
    if !result.count.isMultiple(of: 2) {
      carry = result.removeLast()
      oddChunks += 1
    }
    return result
  }
}

/// How loud each 40 ms of a reply is, handed out as the player's clock says it was heard
/// (Android: PcmStream's `onLevel`). Dart counts one tick per value to know what was said.
struct IOSPlayLevels {
  private var values: [Double] = []
  private var sent = 0
  private var sum = 0.0
  private var counted = 0

  mutating func add(_ samples: UnsafePointer<Int16>, count: Int, rate: Double) {
    let frame = max(1, Int(rate) * 40 / 1000)
    for index in 0..<count {
      let sample = Double(samples[index]) / 32_768
      sum += sample * sample
      counted += 1
      guard counted == frame else { continue }
      let decibels = 10 * log10(max(sum / Double(frame), 1e-12))
      // −50 dBFS and below is closed; −10 dBFS is wide open.
      values.append(min(max((decibels + 50) / 40, 0), 1))
      sum = 0; counted = 0
    }
  }

  /// The values not yet handed out for audio up to `played` samples. A paused player's clock
  /// stands still, so nothing comes while nothing is heard.
  mutating func heard(played: Int64, rate: Double) -> ArraySlice<Double> {
    let frames = rate > 0 ? Int(Double(max(played, 0)) / (rate * 0.04)) : 0
    let due = min(values.count, max(sent, frames))
    defer { sent = due }
    return values[sent..<due]
  }
}

/// A route change stops the call's engine once, and so may each tap on the speaker button. More
/// restarts than a hand can cause is a route that will not settle: the call ends instead of
/// restarting for ever.
struct IOSCallEngineRestarts {
  private var recent: [TimeInterval] = []

  mutating func allow(at now: TimeInterval) -> Bool {
    recent = recent.filter { now - $0 < 10 } + [now]
    return recent.count <= 10
  }
}

/// Speech activity from 20 ms frames of the call's microphone, after Android's SpeechGate (the same
/// constants): an energy gate over an adaptive noise floor, stricter while her voice plays. Time
/// is counted in frames, so a late buffer changes nothing.
struct IOSSpeechGate {
  enum Edge { case none, start, end }

  /// How long a pause ends what the person says (IOSSpeechChannel.setPause).
  var hangoverMs = 950
  private var floor = Double.nan
  private var loud = 0
  private var quietMs = 0
  private var speaking = false
  /// Frames since her voice began; -1 while it is quiet.
  private var playingFrames = -1

  mutating func reset() {
    loud = 0; quietMs = 0; speaking = false
  }

  /// One frame's level in dBFS; the edge it makes, if any.
  mutating func consume(_ level: Double, playing: Bool) -> Edge {
    if playing { playingFrames += 1 } else if playingFrames >= 0 { playingFrames = -1; loud = 0 }
    if floor.isNaN { floor = min(level, -60) }
    // The floor falls fast and rises slowly, never while someone speaks, and never with her echo.
    if level < floor { floor += (level - floor) * 0.5 }
    else if !speaking && !playing { floor += (level - floor) * 0.01 }
    let start = max(floor + (playing ? 24 : 15), playing ? -40 : -50)
    if !speaking {
      // The first 400 ms of her voice: the echo canceller is still adapting.
      if playing && playingFrames * 20 < 400 { loud = 0; return .none }
      loud = level >= start ? loud + 1 : 0
      guard loud >= (playing ? 10 : 6) else { return .none }
      speaking = true; loud = 0; quietMs = 0
      return .start
    }
    guard level < start - 6 else { quietMs = 0; return .none }
    quietMs += 20
    guard quietMs >= hangoverMs else { return .none }
    speaking = false; quietMs = 0
    return .end
  }

  /// RMS of PCM16 samples in dBFS (−100 for silence).
  static func level(_ frame: Data) -> Double {
    let count = frame.count / 2
    guard count > 0 else { return -100 }
    let sum = frame.withUnsafeBytes { raw in
      (0..<count).reduce(0.0) { total, index in
        let sample = Double(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)))
        return total + sample * sample
      }
    }
    let rms = (sum / Double(count)).squareRoot() / 32_768
    return rms <= 1e-5 ? -100 : 20 * log10(rms)
  }
}

/// The call's microphone (16 kHz PCM16, in buffers of any size) cut into utterances, after
/// Android's CallCapture: 20 ms frames through the gate, each utterance with the 300 ms before it.
struct IOSCallUtterances {
  enum Event: Equatable {
    case start(over: Bool)
    case utterance(Data)
  }

  static let frameBytes = 640
  static let prerollBytes = 15 * frameBytes
  // DeepSeek's recognizer takes at most 120 s; an utterance is cut well before.
  static let maxBytes = 110 * 32_000
  /// Her voice still counts this many frames (300 ms) after it ends: the room and a Bluetooth
  /// headset play its tail later than the player says.
  static let tailFrames = 15

  var gate = IOSSpeechGate()
  var bargeIn = false
  private var pending = Data()
  private var preroll = Data()
  private var utterance: Data?
  private var tail = 0

  /// Nothing heard, nothing kept: an utterance under way is dropped.
  mutating func reset() {
    gate.reset()
    pending = Data(); preroll = Data(); utterance = nil
  }

  mutating func add(_ pcm: Data, playing: Bool) -> [Event] {
    var events: [Event] = []
    pending.append(pcm)
    var offset = 0
    while pending.count - offset >= Self.frameBytes {
      let frame = pending.subdata(in: offset..<offset + Self.frameBytes)
      offset += Self.frameBytes
      let over = playing || tail > 0
      tail = playing ? Self.tailFrames : max(0, tail - 1)
      let edge = gate.consume(IOSSpeechGate.level(frame), playing: over)
      if edge == .start, !over || bargeIn {
        utterance = preroll + frame
        events.append(.start(over: over))
      } else if utterance != nil {
        utterance!.append(frame)
        if edge == .end || utterance!.count >= Self.maxBytes {
          if edge != .end { gate.reset() }
          events.append(.utterance(utterance!))
          utterance = nil
        }
      } else if edge == .start {
        // Ignored over her voice: the gate must not stay "speaking" and miss the answer right after her.
        gate.reset()
      }
      preroll.append(frame)
      if preroll.count > Self.prerollBytes { preroll = preroll.subdata(in: Self.frameBytes..<preroll.count) }
    }
    pending = pending.subdata(in: offset..<pending.count)
    return events
  }
}

/// Whether an utterance is a person speaking, by Apple's on-device sound classifier: the gate
/// knows loud from quiet, not words from a knock, and a recognizer handed noise makes words up.
enum IOSSpeechCheck {
  private final class Best: NSObject, SNResultsObserving {
    var value: Double?
    func request(_ request: SNRequest, didProduce result: SNResult) {
      guard let found = (result as? SNClassificationResult)?.classification(forIdentifier: "speech") else { return }
      value = max(value ?? 0, found.confidence)
    }
  }

  /// The highest "speech" confidence over the windows of 16 kHz PCM16 `pcm`; nil when the
  /// classifier could not say (the caller then takes it for speech).
  static func confidence(_ pcm: Data) -> Double? {
    let count = pcm.count / 2
    // The classifier needs a whole window: shorter sound is padded with silence to 1 s.
    let frames = max(count, 16_000)
    guard
      let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
      let samples = buffer.floatChannelData?[0],
      let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) else { return nil }
    buffer.frameLength = AVAudioFrameCount(frames)
    pcm.withUnsafeBytes { raw in
      for index in 0..<frames {
        samples[index] = index < count
          ? Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))) / 32_768 : 0
      }
    }
    request.windowDuration = CMTime(seconds: 0.975, preferredTimescale: 16_000)
    request.overlapFactor = 0.5
    let analyzer = SNAudioStreamAnalyzer(format: format)
    let best = Best()
    guard (try? analyzer.add(request, withObserver: best)) != nil else { return nil }
    analyzer.analyze(buffer, atAudioFramePosition: 0)
    analyzer.completeAnalysis()
    return best.value
  }
}

// The call UI uses dsh/speech, while dictation uses dsh/voice above. Keep a
// single native input/output graph for calls so the microphone and reply can
// coexist under iOS voice processing. Android's channel owns the same wire ABI.
final class IOSSpeechChannel: NSObject {
  private final class Playback {
    let id: String
    let format: AVAudioFormat
    let levels: Bool
    var pending = 0
    var ending = false
    var started = false
    var joiner = IOSPCMChunkJoiner()
    var loud = IOSPlayLevels()
    init(id: String, format: AVAudioFormat, levels: Bool) {
      self.id = id; self.format = format; self.levels = levels
    }
  }

  private final class AudioGraph {
    var engine = AVAudioEngine()
    var player = AVAudioPlayerNode()
    var tapInstalled = false
    var playerFormat: AVAudioFormat?

    init() {
      engine.attach(player)
    }

    func stop() {
      _ = DshAudioTryPlayerNodeStop(player)
      if tapInstalled {
        _ = DshAudioTryRemoveTap(engine.inputNode, 0)
        tapInstalled = false
      }
      _ = DshAudioTryEngineStop(engine)
    }

    func rebuild() {
      stop()
      engine = AVAudioEngine()
      player = AVAudioPlayerNode()
      playerFormat = nil
      engine.attach(player)
    }
  }

  private let channel: FlutterMethodChannel
  private let graph = AudioGraph()
  private let callAudio = IOSAudioSessionLease(role: .call)
  private let mediaAudio = IOSAudioSessionLease(role: .nativeMedia)
  private var playback: Playback?
  private var graphSuspect = false
  private var callActive = false
  private var keepInBackground = false
  private var muted = false
  private var externalPlaying = false
  private var capture = IOSCallUtterances()
  private let speechCheck = DispatchQueue(label: "dsh.speech.check", qos: .userInitiated)
  /// Which call this is: a speech check that comes back to another one is dropped.
  private var callGeneration = 0
  private var oldIdleTimer = false
  private var levelTimer: Timer?
  private var engineRestarts = IOSCallEngineRestarts()

  /// Main-thread observation for EngineChannel so the local Node engine stays alive
  /// while an active voice call keeps the audio session running in the background.
  static var onBackgroundCallChanged: ((Bool) -> Void)?
  static private(set) var isBackgroundCallActive = false

  private func publishBackgroundCall() {
    let active = callActive && keepInBackground
    guard Self.isBackgroundCallActive != active else { return }
    Self.isBackgroundCallActive = active
    Self.onBackgroundCallChanged?(active)
  }

  /// A bounded, content-free record of where native playback stopped.
  private func trace(_ stage: String) {
    guard let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
    let file = directory.appendingPathComponent("dsh-speech.log")
    let previous = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    let line = "\(Date().timeIntervalSince1970) \(stage)\n"
    try? (String(previous.suffix(4096)) + line).write(to: file, atomically: true, encoding: .utf8)
  }

  init(messenger: any FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dsh/speech", binaryMessenger: messenger)
    super.init()
    callAudio.onRevoked = { [weak self] _ in self?.stopCall(error: "audio-interrupted") }
    mediaAudio.onRevoked = { [weak self] _ in self?.stopPlayback(phase: "error") }
    channel.setMethodCallHandler { [weak self] call, reply in self?.handle(call, reply: reply) ?? reply(FlutterMethodNotImplemented) }
    NotificationCenter.default.addObserver(self, selector: #selector(enteredBackground),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(engineChanged(_:)),
      name: .AVAudioEngineConfigurationChange, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(routeChanged),
      name: AVAudioSession.routeChangeNotification, object: nil)
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    let graph = graph
    let callAudio = callAudio
    let mediaAudio = mediaAudio
    let levelTimer = levelTimer
    IOSAudioMainThreadCleanup {
      levelTimer?.invalidate()
      graph.stop()
      callAudio.release()
      mediaAudio.release()
    }.perform()
  }

  private func event(_ values: [String: Any]) { channel.invokeMethod("event", arguments: values) }

  private func handle(_ call: FlutterMethodCall, reply: FlutterResult) {
    precondition(Thread.isMainThread)
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "callStart": reply(startCall(args))
    case "callBackground":
      let requested = args["on"] as? Bool == true
      keepInBackground = callActive && requested
      publishBackgroundCall()
      reply(keepInBackground)
    case "callStop": stopCall(); reply(nil)
    case "callMute": muted = args["on"] as? Bool == true; reply(nil)
    case "callBargeIn": capture.bargeIn = args["on"] as? Bool != false; reply(nil)
    case "callPlaying": externalPlaying = args["on"] as? Bool == true; reply(nil)
    case "callPause": setPause(args["pause"] as? String); reply(nil)
    case "callSpeaker":
      let requested = args["on"] as? Bool != false
      if callActive {
        let wanted = IOSAudioSessionConfiguration.callOutput(speaker: requested)
        try? AVAudioSession.sharedInstance().setCategory(wanted.category, mode: wanted.mode, options: wanted.options)
        IOSAudioSessionCoordinator.shared.adoptSessionConfiguration()
      }
      let speaker = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
      reply(callActive ? speaker : requested)
      if callActive { sendRoute("speaker") }
    case "open": reply(open(args))
    case "write": reply(write(args))
    case "waiting":
      reply(playback?.id == args["id"] as? String ? playback!.pending : -1)
    case "end":
      if let playback, playback.id == args["id"] as? String {
        playback.ending = true
        if playback.pending == 0 { stopPlayback(phase: "done") }
        else { startPlaybackIfReady(force: true) }
      }
      reply(nil)
    case "stop": stopPlayback(phase: "stopped"); reply(nil)
    case "duck":
      if playback?.id == args["id"] as? String { graph.player.volume = args["on"] as? Bool == true ? 0.3 : 1 }
      reply(nil)
    default: reply(FlutterMethodNotImplemented)
    }
  }

  private func setPause(_ value: String?) {
    capture.gate.hangoverMs = switch value {
    case "quick": 550
    case "patient": 1550
    default: 950
    }
  }

  /// Where the call's sound goes, for the page's third button: a headset of any kind always wins.
  /// The trace holds port types only (never a device's name).
  private func sendRoute(_ why: String) {
    let route = AVAudioSession.sharedInstance().currentRoute
    let outputs = route.outputs.map(\.portType)
    let headsets: [AVAudioSession.Port] = [.bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .headphones, .usbAudio, .carAudio]
    let types = { (ports: [AVAudioSession.Port]) in ports.map(\.rawValue).joined(separator: ",") }
    trace("call-route-\(why) in=\(types(route.inputs.map(\.portType))) out=\(types(outputs))")
    event(["type": "callRoute", "speaker": outputs.contains(.builtInSpeaker), "headset": outputs.contains(where: headsets.contains)])
  }

  @objc private func routeChanged() {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.callActive else { return }
      self.sendRoute("changed")
    }
  }

  private func installCallTap() throws {
    let input = graph.engine.inputNode
    try? input.setVoiceProcessingEnabled(true)
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0,
      let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
        channels: 1, interleaved: true),
      let converter = AVAudioConverter(from: format, to: target) else { throw NoMicrophone() }
    if let err = DshAudioTryInstallTap(input, 0, 2048, format, { [weak self] buffer, _ in
      guard let pcm = Self.convert(buffer, converter: converter, target: target) else { return }
      let level = inputLevel(buffer)
      DispatchQueue.main.async { [weak self] in self?.heard(pcm, level: level) }
    }) {
      trace("call-tap-err-\(err)")
      throw NoMicrophone()
    }
    graph.tapInstalled = true
  }

  /// Ensures the call graph has both the VPIO input tap and the player node
  /// connected before `engine.start()`. Connecting `player` to an already
  /// running VPIO engine skips IO cycle allocation and causes `player.play()`
  /// to raise `_player_did_not_see_an_IO_cycle`.
  private func wireCallPlayback(_ format: AVAudioFormat) throws {
    let needsRebuild = graphSuspect || !graph.engine.isRunning || graph.playerFormat != format
    guard needsRebuild else { return }
    trace("play-wire-call-rebuild")
    graph.rebuild()
    try installCallTap()
    if let err = DshAudioTryEngineConnect(graph.engine, graph.player, graph.engine.mainMixerNode, format) {
      trace("play-connect-err-\(err)")
      throw NoMicrophone()
    }
    graph.playerFormat = format
    if let err = DshAudioTryEngineStart(graph.engine) {
      trace("play-engine-start-err-\(err)")
      throw NoMicrophone()
    }
    IOSAudioSessionCoordinator.shared.adoptSessionConfiguration()
    graphSuspect = false
  }

  /// AirPods connecting or a headset going away changes the hardware format: the engine has
  /// stopped itself, and the call would hear and say nothing from here on.
  @objc private func engineChanged(_ note: Notification) {
    DispatchQueue.main.async { [weak self] in
      // Still running: enabling voice processing announces itself this way too, and needs nothing.
      guard let self, self.callActive, (note.object as? AVAudioEngine) === self.graph.engine,
        !self.graph.engine.isRunning else { return }
      self.trace("call-engine-changed")
      guard self.engineRestarts.allow(at: Date().timeIntervalSinceReferenceDate) else {
        return self.stopCall(error: "audio-interrupted")
      }
      // What was queued went with the old player; the rest of the reply plays on the new one.
      if let old = self.playback {
        let next = Playback(id: old.id, format: old.format, levels: old.levels)
        next.joiner = old.joiner
        next.ending = old.ending
        self.playback = next
      }
      do {
        self.graphSuspect = true
        if let format = self.playback?.format ?? self.graph.playerFormat {
          try self.wireCallPlayback(format)
        } else {
          self.graph.rebuild()
          try self.installCallTap()
          if DshAudioTryEngineStart(self.graph.engine) != nil { throw NoMicrophone() }
          IOSAudioSessionCoordinator.shared.adoptSessionConfiguration()
          self.graphSuspect = false
        }
        guard self.callAudio.isValid else { throw NoMicrophone() }
        if self.playback?.ending == true { self.stopPlayback(phase: "stopped") }
      } catch {
        self.trace("call-engine-restart-failed")
        self.stopCall(error: "audio-interrupted")
      }
    }
  }

  private func startCall(_ args: [String: Any]) -> String {
    guard AVAudioSession.sharedInstance().recordPermission == .granted else { return "permission" }
    guard UIApplication.shared.applicationState == .active,
      UIApplication.shared.isProtectedDataAvailable else { return "microphone" }
    stopCall()
    stopPlayback(phase: "stopped")
    IOSAudioSessionCoordinator.shared.retry(userInitiated: true)
    do {
      if !callAudio.isHeld { callAudio.setOutputStop { [graph] in graph.stop() } }
      try callAudio.acquire()
      // AirPods are connected but the phone's own microphone was picked: ask for theirs.
      let session = AVAudioSession.sharedInstance()
      if let headset = session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }),
        session.currentRoute.inputs.first?.uid != headset.uid { try? session.setPreferredInput(headset) }
      graph.rebuild()
      graphSuspect = false
      try installCallTap()
      if let err = DshAudioTryEngineStart(graph.engine) {
        trace("call-start-engine-err-\(err)")
        throw NoMicrophone()
      }
      IOSAudioSessionCoordinator.shared.adoptSessionConfiguration()
      guard callAudio.isValid else { throw NoMicrophone() }
      callActive = true
      callGeneration += 1
      keepInBackground = args["background"] as? Bool == true
      muted = args["muted"] as? Bool == true
      capture = IOSCallUtterances()
      capture.bargeIn = args["bargeIn"] as? Bool != false
      setPause(args["pause"] as? String)
      oldIdleTimer = UIApplication.shared.isIdleTimerDisabled
      UIApplication.shared.isIdleTimerDisabled = true
      publishBackgroundCall()
      sendRoute("start")
      return "ok"
    } catch {
      stopCall()
      return "microphone"
    }
  }

  private func stopCall(error: String? = nil) {
    let wasActive = callActive
    callActive = false
    keepInBackground = false
    publishBackgroundCall()
    stopPlayback(phase: "stopped")
    graph.stop()
    graph.playerFormat = nil
    callAudio.release()
    if wasActive { UIApplication.shared.isIdleTimerDisabled = oldIdleTimer }
    capture.reset()
    if wasActive, let error { event(["type": "callError", "reason": error]) }
  }

  @objc private func enteredBackground() {
    if callActive && !keepInBackground { stopCall(error: "background") }
  }

  private func heard(_ pcm: Data, level: Double) {
    guard callActive else { return }
    // As Android (CallCapture): what was being said when the microphone was muted is not kept.
    guard !muted else { return capture.reset() }
    event(["type": "micLevel", "value": level])
    for heard in capture.add(pcm, playing: playback != nil || externalPlaying) {
      switch heard {
      case .start(let over):
        // Speech over her voice (barge-in on): she steps back at once. Dart decides from what
        // was said whether she stops or comes back up.
        if over, playback != nil { graph.player.volume = 0.3 }
        event(["type": "speechStart", "over": over])
      case .utterance(let pcm):
        let call = callGeneration
        speechCheck.async { [weak self] in
          let confidence = IOSSpeechCheck.confidence(pcm)
          DispatchQueue.main.async {
            guard let self, self.callActive, self.callGeneration == call else { return }
            // Could not say: taken for speech. Not speech: 0 ms tells Dart it was not words.
            let speech = (confidence ?? 1) >= 0.5
            if !speech { self.trace("call-not-speech-\(String(format: "%.2f", confidence ?? 1))-\(pcm.count / 32)ms") }
            self.event(["type": "utterance", "wav": Self.wav(speech ? pcm : Data()), "ms": speech ? pcm.count / 32 : 0])
          }
        }
      }
    }
  }

  private func open(_ args: [String: Any]) -> Bool {
    trace("play-open-requested")
    guard let id = args["id"] as? String, !id.isEmpty,
      let rate = args["rate"] as? Int, (8_000...48_000).contains(rate),
      let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(rate),
        channels: 1, interleaved: true) else { trace("play-open-invalid"); return false }
    let forCall = args["call"] as? Bool == true
    guard !forCall || callActive else { trace("play-open-no-call"); return false }
    stopPlayback(phase: "stopped")
    do {
      if callActive {
        trace("play-open-lease")
        try wireCallPlayback(format)
      } else {
        // A read-aloud tap is a fresh foreground action after a previous call
        // or route interruption; it may explicitly clear coordinator recovery.
        if UIApplication.shared.applicationState == .active && UIApplication.shared.isProtectedDataAvailable {
          IOSAudioSessionCoordinator.shared.retry(userInitiated: true)
        }
        if !mediaAudio.isHeld { mediaAudio.setOutputStop { [graph] in graph.stop() } }
        try mediaAudio.acquire()
        trace("play-open-lease")
        if graphSuspect || graph.playerFormat != format {
          graph.rebuild()
          if let err = DshAudioTryEngineConnect(graph.engine, graph.player, graph.engine.mainMixerNode, format) {
            trace("play-connect-err-\(err)")
            throw NoMicrophone()
          }
          graph.playerFormat = format
        }
        if !graph.engine.isRunning {
          if let err = DshAudioTryEngineStart(graph.engine) {
            trace("play-engine-start-err-\(err)")
            throw NoMicrophone()
          }
        }
        graphSuspect = false
      }
      trace("play-open-engine")
      guard callActive ? callAudio.isValid : mediaAudio.isValid else { throw NoMicrophone() }
      let next = Playback(id: id, format: format, levels: args["levels"] as? Bool == true)
      playback = next
      graph.player.volume = 1
      if next.levels {
        levelTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in self?.sendLevels() }
      }
      event(["type": "play", "id": id, "what": "start"])
      trace("play-open-ok")
      return true
    } catch {
      trace("play-open-failed-\((error as NSError).code)")
      graphSuspect = true
      stopPlayback(phase: "error")
      if !callActive {
        graph.stop()
        mediaAudio.release()
      } else if !graph.engine.isRunning {
        graph.rebuild()
        if (try? installCallTap()) != nil, DshAudioTryEngineStart(graph.engine) == nil {
          IOSAudioSessionCoordinator.shared.adoptSessionConfiguration()
        } else {
          stopCall(error: "audio-interrupted")
        }
      }
      return false
    }
  }

  private func write(_ args: [String: Any]) -> Int {
    guard let playback, playback.id == args["id"] as? String,
      !playback.ending, let bytes = args["bytes"] as? FlutterStandardTypedData,
      bytes.data.count <= 256 * 1024, playback.pending < 2 * 1024 * 1024 else { return -1 }
    let data = playback.joiner.append(bytes.data)
    guard !data.isEmpty else { return playback.pending }
    guard
      let buffer = AVAudioPCMBuffer(pcmFormat: playback.format,
        frameCapacity: AVAudioFrameCount(data.count / 2)),
      let samples = buffer.int16ChannelData?[0] else { return -1 }
    data.copyBytes(to: UnsafeMutableRawBufferPointer(start: samples, count: data.count))
    buffer.frameLength = AVAudioFrameCount(data.count / 2)
    if playback.levels { playback.loud.add(samples, count: data.count / 2, rate: playback.format.sampleRate) }
    playback.pending += data.count
    let id = playback.id
    let count = data.count
    if let err = DshAudioTryPlayerNodeScheduleBuffer(graph.player, buffer, .dataPlayedBack, { [weak self, weak playback] _ in
      DispatchQueue.main.async {
        guard let self, let playback, self.playback === playback, playback.id == id else { return }
        playback.pending = max(0, playback.pending - count)
        if playback.ending && playback.pending == 0 { self.stopPlayback(phase: "done") }
        else if playback.pending == 0 {
          if let pauseErr = DshAudioTryPlayerNodePause(self.graph.player) {
            self.trace("play-pause-err-\(pauseErr)")
            self.graphSuspect = true
            self.stopPlayback(phase: "error")
            return
          }
          playback.started = false
          self.trace("play-underrun")
        }
      }
    }) {
      trace("play-schedule-err-\(err)")
      graphSuspect = true
      stopPlayback(phase: "error")
      return -1
    }
    if !startPlaybackIfReady() { return -1 }
    return playback.pending
  }

  @discardableResult
  private func startPlaybackIfReady(force: Bool = false) -> Bool {
    guard let playback, !playback.started else { return true }
    // Network TTS arrives in small PCM chunks. Starting with the first one
    // makes every network pause audible; keep a short queue before resuming.
    let ready = playback.format.sampleRate * 2 * 0.35
    guard force || Double(playback.pending) >= ready else { return true }
    playback.started = true
    if let err = DshAudioTryPlayerNodePlay(graph.player) {
      trace("play-start-err-\(err)")
      graphSuspect = true
      stopPlayback(phase: "error")
      return false
    }
    trace("play-resumed")
    return true
  }

  /// The player's clock runs only while it plays, and starts at zero for each playback (it is stopped between).
  private func sendLevels() {
    guard let playback, playback.started, let now = graph.player.lastRenderTime,
      let played = graph.player.playerTime(forNodeTime: now) else { return }
    for value in playback.loud.heard(played: played.sampleTime, rate: played.sampleRate) {
      event(["type": "playLevel", "id": playback.id, "value": value])
    }
  }

  private func stopPlayback(phase: String) {
    guard let playback else { return }
    self.playback = nil
    levelTimer?.invalidate()
    levelTimer = nil
    if let err = DshAudioTryPlayerNodeStop(graph.player) {
      trace("play-stop-err-\(err)")
      graphSuspect = true
    }
    trace("play-odd-chunks-\(playback.joiner.oddChunks)")
    event(["type": "play", "id": playback.id, "what": phase])
    if !callActive {
      if let err = DshAudioTryEngineStop(graph.engine) {
        trace("play-engine-stop-err-\(err)")
        graphSuspect = true
      }
      mediaAudio.release()
    }
  }

  private static func convert(_ input: AVAudioPCMBuffer, converter: AVAudioConverter,
                              target: AVAudioFormat) -> Data? {
    let frames = AVAudioFrameCount(Double(input.frameLength) * target.sampleRate / input.format.sampleRate) + 1
    guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: frames) else { return nil }
    var delivered = false
    var error: NSError?
    let status = converter.convert(to: output, error: &error) { _, state in
      guard !delivered else { state.pointee = .noDataNow; return nil }
      delivered = true; state.pointee = .haveData; return input
    }
    guard status != .error, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return nil }
    return Data(bytes: samples, count: Int(output.frameLength) * 2)
  }

  private static func wav(_ pcm: Data) -> Data {
    var data = Data()
    func tag(_ text: String) { data.append(contentsOf: text.utf8) }
    func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    tag("RIFF"); put(UInt32(36 + pcm.count)); tag("WAVEfmt ")
    put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(16_000))
    put(UInt32(32_000)); put(UInt16(2)); put(UInt16(16))
    tag("data"); put(UInt32(pcm.count)); data.append(pcm)
    return data
  }
}
