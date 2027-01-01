// Pairing and the v1 envelope are adapted from iCTRL (iCTRLApp/Models/RunnerClient.swift,
// iCTRLKit/SecureEnvelope.swift, iCTRLKit/KeychainStore.swift), Apache License 2.0.
// Modified: one loopback client for DSH Go's phone runner, admission-checked dispatch,
// an injectable store, and no server half. See THIRD_PARTY_NOTICES.md.

import CryptoKit
import Foundation
import Security
import UIKit

/// The user's own iCTRL runner on this phone, reached over 127.0.0.1 only.
/// The key is native-owned: it is never returned over a channel, logged, or
/// placed where a model tool could read it.
@MainActor
final class IOSPhoneICTRL {
  enum Failure: Error, Equatable {
    /// Certainly not dispatched: nothing answered, no usable key, or admission ended before sending.
    case notRunning, notPaired, keyRejected, notAdmitted
    case pairDenied, pairBusy
    /// A processed JSON-RPC error. Whether an input happened is the caller's to judge.
    case server(String)
    /// Anything else. After an input this means the result is unknown.
    case unknown
  }

  struct Store {
    var load: () -> Data?
    var save: (Data) -> Bool
    var clear: () -> Void
  }

  /// How the runner is brought up. Only native code calls this, after the user's grant.
  struct Launcher {
    var openURL: @MainActor (URL) async -> Bool
    var openBundle: @MainActor (String) -> Bool
    var isActive: @MainActor () -> Bool
    var sleep: (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
  }

  static let shared = IOSPhoneICTRL()
  /// The user's own signed runner. `ictrl://` is tried first; a build without the scheme opens by this.
  static let runnerBundleID = "com.inksdx.ictrl.uitests.xctrunner"
  /// The callback only brings DSH Go back to the front. It is swallowed unread and proves nothing:
  /// readiness is always asked of the server itself.
  static let startURL = URL(string: "ictrl://start?callback=dshgo%3A%2F%2Fictrl-ready")!
  static let notRunningText =
    "iCTRL 中途停止了，所以这一步没有执行。请告诉用户：回到 DSH iPhone 重新发起这个任务，DSH iPhone 会重新打开它。不要自动重试。"
  static let needsForegroundText =
    "iCTRL 还没有运行，而 DSH iPhone 不在前台，不能替用户打开它，所以这一步没有执行。请告诉用户：回到 DSH iPhone 再发起一次。不要自动重试。"
  static let didNotOpenText =
    "iCTRL 没能打开，所以这一步没有执行。请告诉用户：可能是 iCTRLUITests-Runner 没有安装，或者它的 7 天签名过期了，需要在 Mac 上重新签名安装。不要自动重试。"
  static let notReadyText =
    "iCTRL 打开了，但 75 秒内没有准备好，所以这一步没有执行。请告诉用户：如果手机弹出了输入锁屏密码的窗口，需要输入密码；如果手机重启过，需要先重新挂载开发者磁盘映像（DDI）。处理好以后回到 DSH iPhone 再发起一次。不要自动重试。"
  static let pairRefusedText =
    "iCTRL 的配对没有完成，所以这一步没有执行。请告诉用户：手机上会出现一条 iCTRL 的配对通知，要在 60 秒内长按它并点 Allow；再发起一次即可。不要自动重试。"
  static let keyRejectedText =
    "iCTRL 不再接受 DSH iPhone 的配对，这一步没有执行。请告诉用户：再发起一次任务，并在 iCTRL 的配对通知上点 Allow。不要自动重试。"

  private struct Record: Codable {
    let key: String  // hex, 32 bytes
    let tok: String  // hex, 4 bytes
  }

  private static let routeKey = "dsh.ios.phone.ictrl.enabled"
  private let port: Int
  private let store: Store
  private let launcher: Launcher
  private let defaults: UserDefaults
  private let session: URLSession
  private var cached: Record?
  /// This process launched the runner, so this process stops it. One the user started is left alone.
  private(set) var startedHere = false
  private var onlyClient = false
  private var stopping: Task<Void, Never>?

  init(port: Int = 8200, store: Store = .keychain, launcher: Launcher = .system, defaults: UserDefaults = .standard) {
    self.port = port; self.store = store; self.launcher = launcher; self.defaults = defaults
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieStorage = nil
    configuration.connectionProxyDictionary = [:]
    session = URLSession(configuration: configuration)
  }

  private var record: Record? {
    if cached == nil { cached = store.load().flatMap { try? JSONDecoder().decode(Record.self, from: $0) } }
    return cached
  }

  var isPaired: Bool { record != nil }

  /// The user chose iCTRL in settings. It stays the route when the key is later rejected,
  /// so the next task pairs again instead of silently using another backend.
  var isRoute: Bool { defaults.bool(forKey: Self.routeKey) }

  func stopped() async { await stopping?.value }

  func choose() { defaults.set(true, forKey: Self.routeKey) }

  /// The user's own "forget": the key and the route choice.
  func forget() { dropKey(); defaults.set(false, forKey: Self.routeKey) }

  private func dropKey() { cached = nil; store.clear() }

  /// Nil once the server answers. Launches at most once; never fills or skips iOS's own
  /// passcode sheet, it only waits for the user to answer it.
  func start(current: @escaping () -> Bool) async -> String? {
    await stopping?.value
    if await isRunning() { return nil }
    guard current(), launcher.isActive() else { return Self.needsForegroundText }
    var opened = await launcher.openURL(Self.startURL)
    if !opened { opened = launcher.openBundle(Self.runnerBundleID) }
    guard opened else { return Self.didNotOpenText }
    startedHere = true
    var left = false
    // Counted in waits, not wall time: while iOS suspends this app behind its passcode
    // sheet nothing is counted, so the user's typing does not use the allowance up.
    for round in 1...150 where current() {
      await launcher.sleep(0.5)
      if await isRunning() { return nil }
      if !launcher.isActive() { left = true }
      // Nothing took the screen: the runner is missing or its signature no longer launches.
      else if !left, round > 12 { startedHere = false; return Self.didNotOpenText }
    }
    // This process can be suspended while the passcode sheet is up; ask once more on the way back.
    if await isRunning() { return nil }
    return Self.notReadyText
  }

  /// iOS can withdraw a running iCTRL's permission: it still answers, but sees and touches
  /// nothing. Only a restart brings that back, so one is done here, with DSH Go in front.
  /// `restarted`: the runner was told to stop and launched again, which leaves it in front of DSH Go.
  func restartIfBlind(current: @escaping () -> Bool) async -> (restarted: Bool, failure: String?) {
    guard isPaired, let system = try? await call("device_info", timeout: 8, permitted: current)["system"] as? [String: Any],
      system["foreground_app"] == nil, system["screen_locked"] as? Bool != true else { return (false, nil) }
    ContinuedRun.trace("ictrl blind-restarting")
    guard current(), launcher.isActive() else { return (false, Self.needsForegroundText) }
    _ = try? await call("config", ["stop_server": true], timeout: 5, permitted: { true })
    for _ in 0..<12 {
      await launcher.sleep(0.5)
      if !(await isRunning()) { break }
    }
    let failure = await start(current: current)
    return (true, failure)
  }

  /// Nil once paired. The user answers iCTRL's own notification; nothing here answers for them.
  func ensurePaired() async -> String? {
    if isPaired { await revokeOthers(); return nil }
    do { try await pair(); await revokeOthers(); return nil }
    catch Failure.notRunning { return Self.notRunningText }
    catch { return Self.pairRefusedText }
  }

  /// Any other paired client could tap and type without this app's payment and password checks,
  /// so its key ends here. Once per launch of the app; tried again if it could not be read.
  private func revokeOthers() async {
    guard !onlyClient, let own = record?.tok,
      let sessions = try? await call("config", timeout: 5, permitted: { true })["sessions"] as? [[String: Any]]
    else { return }
    let ids = sessions.compactMap { $0["session_id"] as? String }
    guard ids.contains(own) else { return }
    for id in ids where id != own {
      guard (try? await call("config", ["revoke_session_id": id], timeout: 5, permitted: { true })) != nil else { return }
      ContinuedRun.trace("ictrl revoked-another-client")
    }
    onlyClient = true
  }

  /// Ends a runner this process launched, so its "automation running" banner goes away.
  func stopIfStartedHere() {
    guard startedHere else { return }
    startedHere = false
    guard isPaired else { return }
    let previous = stopping
    stopping = Task { [weak self] in
      await previous?.value
      _ = try? await self?.call("config", ["stop_server": true], timeout: 5, permitted: { true })
      // It stops listening about a second after replying.
      try? await Task.sleep(nanoseconds: 1_500_000_000)
    }
  }

  /// While a task this process started the runner for is alive. A runner built with the
  /// idle stop ends itself when these stop coming; an unmodified one ignores the key.
  func keepAlive() async {
    guard startedHere, isPaired else { return }
    _ = try? await call("config", ["idle_stop_seconds": 180], timeout: 5, permitted: { true })
  }

  /// Cheap and unauthenticated: only whether an iCTRL server answers on loopback.
  func isRunning() async -> Bool {
    var http = URLRequest(url: url("/whoami"))
    http.timeoutInterval = 2
    guard let (data, response) = try? await session.data(for: http),
      (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 4096,
      let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
    return body["protocol_version"] != nil
  }

  /// Blocks until the user answers iCTRL's own notification (60 s on its side).
  func pair() async throws {
    let secret = Curve25519.KeyAgreement.PrivateKey()
    let mine = secret.publicKey.rawRepresentation
    let (status, body) = try await post("/pair", ["client_name": "DSH iPhone", "pub": mine.base64EncodedString()],
      timeout: 90)
    switch status {
    case 200: break
    case 403: throw Failure.pairDenied
    case 429: throw Failure.pairBusy
    default: throw Failure.unknown
    }
    guard let theirs = (body["pub"] as? String).flatMap({ Data(base64Encoded: $0) }),
      let wrapped = (body["token_ct"] as? String).flatMap(Self.unhex), wrapped.count == 32,
      let peer = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: theirs),
      let shared = try? secret.sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes({ Data($0) })
    else { throw Failure.unknown }
    let wrap = Self.hmac(shared, Data("ictrl-pair".utf8) + mine + theirs)
    let pad = Self.hmac(wrap, Data("ictrl-wrap".utf8))
    let key = Data(zip(wrapped, pad).map { $0 ^ $1 })
    let next = Record(key: Self.hex(key), tok: Self.hex(Data(SHA256.hash(data: key)).prefix(4)))
    guard let data = try? JSONEncoder().encode(next), store.save(data) else { throw Failure.unknown }
    cached = next
    defaults.set(true, forKey: Self.routeKey)
  }

  /// One enveloped JSON-RPC call. `permitted` is rechecked before sending, while
  /// waiting and before the reply is published; nothing here retries.
  func call(_ method: String, _ params: [String: Any] = [:], timeout: TimeInterval,
            permitted: @escaping () -> Bool) async throws -> [String: Any] {
    guard let record, let key = Self.unhex(record.key), key.count == 32, let nonce = Self.random(16) else {
      throw Failure.notPaired
    }
    guard timeout > 0, JSONSerialization.isValidJSONObject(params),
      let plaintext = try? JSONSerialization.data(withJSONObject:
        ["jsonrpc": "2.0", "method": method, "params": params, "id": 1]) else { throw Failure.unknown }
    let envelope = Self.seal(plaintext, key: key, tok: record.tok, nonce: nonce,
      timestamp: UInt64(Date().timeIntervalSince1970))
    var http = URLRequest(url: url("/rpc"))
    http.httpMethod = "POST"
    http.timeoutInterval = timeout
    http.setValue("application/json", forHTTPHeaderField: "Content-Type")
    http.httpBody = try? JSONSerialization.data(withJSONObject: envelope)
    let data: Data, response: URLResponse
    do {
      (data, response) = try await IOSPhoneRPCDispatch.perform(http, permitted: permitted,
        send: { [session] request in try await session.data(for: request) })
    } catch let error as URLError where error.code == .cannotConnectToHost {
      throw Failure.notRunning
    } catch IOSPhoneRPCDispatchError.notAdmitted {
      throw Failure.notAdmitted
    } catch {
      throw Failure.unknown
    }
    let status = (response as? HTTPURLResponse)?.statusCode
    if status == 401 {
      // Revoked, expired, or iCTRL was reinstalled: the key is dead for good.
      dropKey()
      throw Failure.keyRejected
    }
    guard status == 200, data.count <= 4 * 1024 * 1024,
      let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let opened = Self.open(body, key: key, nonce: nonce),
      let reply = try? JSONSerialization.jsonObject(with: opened) as? [String: Any] else { throw Failure.unknown }
    if let error = reply["error"] as? [String: Any] {
      throw Failure.server(String((error["message"] as? String ?? "RPC error").prefix(600)))
    }
    return reply["result"] as? [String: Any] ?? [:]
  }

  private func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }

  private func post(_ path: String, _ json: [String: Any], timeout: TimeInterval) async throws -> (Int, [String: Any]) {
    var http = URLRequest(url: url(path))
    http.httpMethod = "POST"
    http.timeoutInterval = timeout
    http.setValue("application/json", forHTTPHeaderField: "Content-Type")
    http.httpBody = try? JSONSerialization.data(withJSONObject: json)
    do {
      let (data, response) = try await session.data(for: http)
      let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
      return ((response as? HTTPURLResponse)?.statusCode ?? 0, body)
    } catch let error as URLError where error.code == .cannotConnectToHost {
      throw Failure.notRunning
    } catch {
      throw Failure.unknown
    }
  }

  // MARK: - Protocol v1 (HMAC-SHA256 only; labels are the wire protocol)

  nonisolated static func hmac(_ key: Data, _ data: Data) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key)))
  }

  /// keystream_i = HMAC(key, nonce || be32(i))
  nonisolated static func keystreamXOR(key: Data, nonce: Data, data: Data) -> Data {
    var stream = Data(capacity: data.count + 32)
    var counter: UInt32 = 0
    while stream.count < data.count {
      var be = counter.bigEndian
      stream.append(hmac(key, nonce + Data(bytes: &be, count: 4)))
      counter += 1
    }
    return Data(zip(data, stream).map { $0 ^ $1 })
  }

  nonisolated static func seal(_ plaintext: Data, key: Data, tok: String, nonce: Data, timestamp: UInt64) -> [String: Any] {
    let ct = keystreamXOR(key: hmac(key, Data("ictrl-v1|enc-req".utf8) + nonce), nonce: nonce, data: plaintext)
    var be = timestamp.bigEndian
    let signed = Data("v1".utf8) + (unhex(tok) ?? Data()) + Data(bytes: &be, count: 8) + nonce + ct
    return ["v": 1, "tok": tok, "ts": Int(timestamp), "nonce": hex(nonce), "ct": ct.base64EncodedString(),
      "tag": hex(hmac(hmac(key, Data("ictrl-v1|mac".utf8) + nonce), signed))]
  }

  /// Nil unless the reply's tag verifies under this request's nonce.
  nonisolated static func open(_ body: [String: Any], key: Data, nonce: Data) -> Data? {
    guard let ct = (body["ct"] as? String).flatMap({ Data(base64Encoded: $0) }),
      let tag = (body["tag"] as? String).flatMap(unhex),
      HMAC<SHA256>.isValidAuthenticationCode(tag, authenticating: Data("resp".utf8) + nonce + ct,
        using: SymmetricKey(data: hmac(key, Data("ictrl-v1|mac".utf8) + nonce))) else { return nil }
    return keystreamXOR(key: hmac(key, Data("ictrl-v1|enc-resp".utf8) + nonce), nonce: nonce, data: ct)
  }

  nonisolated static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

  nonisolated static func unhex(_ text: String) -> Data? {
    let bytes = Array(text.utf8)
    guard bytes.count % 2 == 0 else { return nil }
    var out = Data(capacity: bytes.count / 2)
    for index in stride(from: 0, to: bytes.count, by: 2) {
      guard let byte = UInt8(String(decoding: bytes[index..<index + 2], as: UTF8.self), radix: 16) else { return nil }
      out.append(byte)
    }
    return out
  }

  nonisolated private static func random(_ count: Int) -> Data? {
    var bytes = [UInt8](repeating: 0, count: count)
    return SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess ? Data(bytes) : nil
  }
}

extension IOSPhoneICTRL.Store {
  /// This device only, never synced or restored to another device, readable only while unlocked.
  static var keychain: Self {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "dsh") + ".ictrl",
      kSecAttrAccount as String: "runner-key",
    ]
    return Self(
      load: {
        var result: AnyObject?
        let wanted = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        return SecItemCopyMatching(wanted as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
      },
      save: { data in
        SecItemDelete(query as CFDictionary)
        let item = query.merging([kSecValueData as String: data, kSecAttrSynchronizable as String: false,
          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
      },
      clear: { SecItemDelete(query as CFDictionary) })
  }
}

extension IOSPhoneICTRL.Launcher {
  static var system: Self {
    Self(
      openURL: { url in await UIApplication.shared.open(url) },
      openBundle: { IOSPhoneCoreActions.requestForeground($0) },
      isActive: { UIApplication.shared.applicationState == .active })
  }
}
