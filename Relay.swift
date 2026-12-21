import Foundation

enum RelayMode: String, Codable, CaseIterable {
  case notice, filtered, full
  var title: String {
    switch self {
    case .notice: return "仅提醒"
    case .filtered: return "隐藏疑似验证码"
    case .full: return "完整正文"
    }
  }
  var detail: String {
    switch self {
    case .notice: return "只发送新短信条数，不带号码或正文。"
    case .filtered: return "普通短信附发件人、时间和正文。验证码识别可能漏判。"
    case .full: return "发件人、时间、完整正文和验证码都会进入“信息”，可能同步到其他设备或出现在通知预览。"
    }
  }
  func message(_ items: [Letter]) -> String? {
    guard !items.isEmpty else { return nil }
    let summary = "F40 Desk · 收到 \(items.count) 条新短信"
    guard self != .notice else { return summary }
    guard items.count <= 8 else { return summary + "，请在 Mac 查看。" }
    var parts = [String]()
    for item in items.sorted(by: { $0.date < $1.date }) {
      let suspicious =
        item.code != nil
        || item.text.range(
          of:
            #"(?i)验证码|校验码|动态码|动态口令|一次性|登录码|密码|passcode|one.time|security code|\botp\b|\bcode\b|\d{4,}"#,
          options: .regularExpression) != nil
      if self == .filtered && suspicious {
        parts.append("F40 Desk · 疑似验证码，请在 Mac 查看。")
      } else {
        let sender = item.sender.components(separatedBy: .newlines).joined(separator: " ")
        parts.append("【F40 短信】\(sender)  \(item.stamp)\n\(item.text)")
      }
    }
    let body = parts.joined(separator: "\n\n")
    return body.utf8.count > 12000 ? summary + "，内容较长，请在 Mac 查看。" : body
  }
}

struct RelayPreference: Codable, Equatable {
  let destination: String
  let mode: RelayMode
  let deviceID: String
  let slot: String
  static func email(_ value: String) -> String? {
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.utf8.count <= 254, !text.contains(".."),
      text.range(
        of:
          #"^[A-Za-z0-9][A-Za-z0-9._%+\-]{0,63}@[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?)+$"#,
        options: .regularExpression) != nil
    else { return nil }
    return text
  }
  static func testApplies(_ tested: String?, to input: String) -> Bool {
    guard let tested else { return false }
    return tested == email(input)
  }
  func matches(_ id: String?, _ currentSlot: String) -> Bool {
    !deviceID.isEmpty && id == deviceID && !slot.isEmpty && slot == currentSlot
      && Self.email(destination) == destination
  }
}

// Discard the first snapshot for each store. IDs can differ between SIM and
// device, so keep a bounded, memory-only set of fingerprints across both.
struct RelayWindow {
  private var stores = Set<Int>()
  private var order = [Int]()
  private var seen = Set<Int>()
  private var newest = [Int: String]()
  private static func stamp(_ item: Letter) -> String? {
    let fields = item.date.split(separator: ",", omittingEmptySubsequences: false).prefix(6)
    guard fields.count == 6 else { return nil }
    var normalized = ""
    for (index, value) in fields.enumerated() {
      let part = value.trimmingCharacters(in: .whitespaces)
      guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
        part.count <= 2 || (index == 0 && part.count == 4)
      else { return nil }
      normalized += (part.count == 1 ? "0" + part : String(part.suffix(2)))
    }
    return normalized
  }
  private var observedAt: Date?
  private var resuming = false

  mutating func beginHandoff() { resuming = true }

  mutating func receive(_ snapshots: [Int: [Letter]], now: Date = Date()) -> [Letter] {
    // Across a short USB/Wi-Fi transition keep only the fingerprints, never
    // the message body. A cold start or a long absence re-establishes baselines.
    if resuming {
      if let last = observedAt, !(0...180).contains(now.timeIntervalSince(last)) {
        self = RelayWindow()
      }
      resuming = false
    }
    observedAt = now
    var output = [Letter]()
    for store in snapshots.keys.sorted() {
      let first = stores.insert(store).inserted
      let previous = newest[store]
      let rows = snapshots[store] ?? []
      for item in rows {
        var h = Hasher()
        h.combine(item.sender)
        h.combine(Self.stamp(item) ?? item.date)
        h.combine(item.text)
        let key = h.finalize()
        guard seen.insert(key).inserted else { continue }
        order.append(key)
        guard !first, let stamp = Self.stamp(item), stamp >= (previous ?? ""),
          !item.text.isEmpty
        else { continue }
        output.append(item)
      }
      newest[store] = max(previous ?? "", rows.compactMap(Self.stamp).max() ?? "")
    }
    if order.count > 2048 {
      let count = order.count - 2048
      for key in order.prefix(count) { seen.remove(key) }
      order.removeFirst(count)
    }
    return output
  }
}
