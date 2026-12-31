import Flutter
import Foundation
import UserNotifications

/// 提醒采用目标日的实际时区规则，不用原话当日的临时偏移推算未来。
/// Same results as Android's CompanionReminderTime.kt.
enum CompanionReminderTime {
  static func observe() -> [String: Any] {
    let now = Date()
    let zone = TimeZone.current
    return [
      "utcMs": Int(now.timeIntervalSince1970 * 1000),
      "zoneId": zone.identifier,
      "offsetSeconds": zone.secondsFromGMT(for: now),
    ]
  }

  static func resolve(localDate: String, localTime: String, zoneId: String, selectedOffsetSeconds: Int?) -> [String: Any]? {
    let parser = DateFormatter()
    parser.locale = Locale(identifier: "en_US_POSIX")
    parser.calendar = Calendar(identifier: .gregorian)
    parser.timeZone = TimeZone(secondsFromGMT: 0)
    parser.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    let time = localTime.count == 5 ? localTime + ":00" : localTime
    // Formatting it back refuses a day the calendar rolled over, such as 02-30.
    guard let zone = zone(zoneId), let local = parser.date(from: "\(localDate)T\(time)"),
      parser.string(from: local) == "\(localDate)T\(time)"
    else { return nil }
    let wall = local.timeIntervalSince1970
    // The offsets a day either side cover any one transition around this wall
    // time; an offset is valid when the zone really has it at that instant.
    // Earlier instant first, like java.time's getValidOffsets.
    var offsets: [Int] = []
    for near in [wall - 86400, wall + 86400] {
      let offset = zone.secondsFromGMT(for: Date(timeIntervalSince1970: near))
      if !offsets.contains(offset), zone.secondsFromGMT(for: Date(timeIntervalSince1970: wall - Double(offset))) == offset {
        offsets.append(offset)
      }
    }
    offsets.sort(by: >)
    if let selectedOffsetSeconds {
      guard offsets.contains(selectedOffsetSeconds) else { return nil }
      offsets = [selectedOffsetSeconds]
    }
    return [
      "kind": offsets.isEmpty ? "gap" : offsets.count == 1 ? "unique" : "overlap",
      "localDate": localDate,
      "localTime": time.hasSuffix(":00") ? String(time.dropLast(3)) : time,
      "zoneId": zoneId,
      "moments": offsets.map { ["epochMs": (Int(wall) - $0) * 1000, "offsetSeconds": $0] },
    ]
  }

  /// Foundation has no fixed-offset identifier of the form java.time accepts.
  private static func zone(_ id: String) -> TimeZone? {
    let parts = id.dropFirst().split(separator: ":").compactMap { Int($0) }
    guard let sign = id.first, sign == "+" || sign == "-", id.count == 6, parts.count == 2 else {
      return TimeZone(identifier: id)
    }
    return TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (parts[0] * 3600 + parts[1] * 60))
  }
}

/// `dsh/companion_reminders` on iOS: time rules and UNUserNotificationCenter only.
/// It must never open memory.sqlite: Dart links its own SQLite, and the system
/// library on the same file in this process would drop that one's file locks.
/// The executor that writes the receipts is lib/companion/companion_reminder_ios.dart.
final class CompanionReminderChannel {
  static let prefix = "dsh-reminder:"

  private let channel: FlutterMethodChannel

  init(messenger: any FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "dsh/companion_reminders", binaryMessenger: messenger)
    channel.setMethodCallHandler(Self.handle)
  }

  private static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    let args = arguments(call)
    let failed = { (message: String) in FlutterError(code: "reminder_platform", message: message, details: nil) }
    switch call.method {
    case "clock": result(CompanionReminderTime.observe())
    case "resolve":
      result(CompanionReminderTime.resolve(
        localDate: args["localDate"] as? String ?? "",
        localTime: args["localTime"] as? String ?? "",
        zoneId: args["zoneId"] as? String ?? "",
        selectedOffsetSeconds: args["selectedOffsetSeconds"] as? Int
      ) ?? failed("Invalid local time"))
    case "capabilities":
      guard let executorId = try? executorId() else { return result(failed("No reminder installation identity")) }
      // iOS has one switch per app; the channel and group keys keep Android's map.
      let reply = { (on: Bool) in
        onMain {
          result([
            "executorId": executorId, "notifications": on, "appNotifications": on,
            "channelNotifications": true, "groupNotifications": true,
          ])
        }
      }
      center.getNotificationSettings { settings in
        let status = settings.authorizationStatus
        if status == .notDetermined, args["ask"] as? Bool == true {
          center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in reply(granted) }
        } else {
          reply(status != .denied && status != .notDetermined)
        }
      }
    case "schedule":
      let content = UNMutableNotificationContent()
      content.body = args["text"] as? String ?? ""
      content.sound = .default
      content.userInfo = ["kind": "reminder"]
      let atMs = (args["epochMs"] as? NSNumber)?.doubleValue ?? 0
      // An interval, not calendar fields: the agreed instant holds when the phone
      // changes zone. The same id replaces a pending request, so one revision rings once.
      // shortcut: iOS keeps 64 pending requests per app (shared with timers) and drops the rest, queue the soonest if reminders ever get near that.
      let trigger = UNTimeIntervalNotificationTrigger(
        timeInterval: max(1, atMs / 1000 - Date().timeIntervalSince1970), repeats: false)
      let request = UNNotificationRequest(identifier: args["id"] as? String ?? "", content: content, trigger: trigger)
      center.add(request) { error in
        onMain { result(error.map { failed($0.localizedDescription) }) }
      }
    case "cancel":
      center.removePendingNotificationRequests(withIdentifiers: [args["id"] as? String ?? ""])
      result(nil)
    case "delivered":
      center.getDeliveredNotifications { delivered in
        let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        onMain { result(ids) }
      }
    case "openSettings":
      guard args["kind"] as? String == "notifications" else { return result(failed("Unknown reminder settings")) }
      NotifyChannel.openNotificationSettings(center, result: result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  /// One identity per installation, as on Android: kept in the data container so
  /// it survives relaunches and a re-signed install over the top (the Keychain
  /// does not survive a team change), and out of backups so a restored phone
  /// does not adopt another phone's reminders.
  static func executorId() throws -> String {
    var file = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appendingPathComponent("companion-reminder-id")
    if let saved = try? String(contentsOf: file, encoding: .utf8), UUID(uuidString: saved) != nil { return saved }
    let created = UUID().uuidString.lowercased()
    try created.write(to: file, atomically: true, encoding: .utf8)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try file.setResourceValues(values)
    return created
  }
}
