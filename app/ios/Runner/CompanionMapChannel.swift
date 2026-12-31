import Flutter
import UIKit

/// The only URL builder used by the map handoff. The address is one encoded value, with the
/// same bytes as Dart's `Uri.encodeComponent` (companion_map_ledger.dart records that form).
enum CompanionMapAddress {
  private static let plain = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

  static func url(_ address: String) -> URL? {
    guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !address.contains("\0"),
      let query = address.addingPercentEncoding(withAllowedCharacters: plain)
    else { return nil }
    return URL(string: "https://maps.apple.com/?q=" + query)
  }
}

/// `dsh/companion_maps` on iOS: says whether the app is in front and hands one address to
/// Apple Maps. No service, timer, screen access or location request. Like
/// CompanionReminderChannel it must never open memory.sqlite; the claim and the receipts are
/// written by lib/companion/companion_maps_ios.dart, and `accepted` is only iOS taking the
/// URL, never proof of what Maps then showed.
final class CompanionMapChannel: NSObject {
  private static let maps: [String: Any] = [
    "packageName": "com.apple.Maps", "componentName": "maps.apple.com", "uid": 0, "label": "Apple Maps",
  ]

  private let channel: FlutterMethodChannel
  /// One explicit handoff's scope: gone once used, and when the app leaves the front.
  private var scope: String?

  init(messenger: any FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dsh/companion_maps", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      self.handle(call, result: result)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(leftFront), name: UIApplication.willResignActiveNotification, object: nil)
  }

  @objc private func leftFront() { scope = nil }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = arguments(call)
    let failed = { (message: String) in FlutterError(code: "map_platform", message: message, details: nil) }
    let front = UIApplication.shared.applicationState == .active
    switch call.method {
    case "capabilities":
      guard let executorId = try? CompanionReminderChannel.executorId() else {
        return result(failed("No installation identity"))
      }
      result(["executorId": executorId])
    case "targets":
      // iOS decides which app takes a map link: nothing to choose here or to recheck later.
      result(["kind": "known", "targets": [Self.maps], "defaultTarget": Self.maps])
    case "openScope":
      let session = args["sourceSessionId"] as? String ?? ""
      guard front, !session.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, session.count <= 256 else {
        return result(failed("The original page is not in the foreground"))
      }
      let id = UUID().uuidString.lowercased()
      scope = id
      result(["scopeId": id])
    case "closeScope":
      if scope == args["scopeId"] as? String { scope = nil }
      result(nil)
    case "foreground": result(front)
    case "open":
      guard let id = args["scopeId"] as? String, id == scope else { return result(["blocked": "map_scope_closed"]) }
      scope = nil // A fresh explicit action needs a new scope.
      guard front else { return result(["blocked": "map_foreground_unavailable"]) }
      guard let url = CompanionMapAddress.url(args["address"] as? String ?? "") else {
        return result(["accepted": false])
      }
      UIApplication.shared.open(url, options: [:]) { accepted in result(["accepted": accepted]) }
    default: result(FlutterMethodNotImplemented)
    }
  }
}
