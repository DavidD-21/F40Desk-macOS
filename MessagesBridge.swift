import AppKit
import Carbon

// The script is constant. Neither the address nor untrusted SMS text is source code.
@MainActor
enum MessagesBridge {
  static let testBody = "F40 Desk · 连通性测试"
  static let source = """
    on deliver(destinationAddress, messageText)
        with timeout of 15 seconds
            tell application "/System/Applications/Messages.app"
                set selectedAccount to first account whose service type is iMessage and enabled is true
                set targetPerson to participant destinationAddress of selectedAccount
                send messageText to targetPerson
            end tell
        end timeout
        return true
    end deliver
    """
  static func event(to address: String, body: String) -> NSAppleEventDescriptor {
    let args = NSAppleEventDescriptor.list()
    args.insert(NSAppleEventDescriptor(string: address), at: 1)
    args.insert(NSAppleEventDescriptor(string: body), at: 2)
    let call = NSAppleEventDescriptor(
      eventClass: AEEventClass(kASAppleScriptSuite),
      eventID: AEEventID(kASSubroutineEvent), targetDescriptor: nil,
      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
    )
    call.setParam(
      NSAppleEventDescriptor(string: "deliver"), forKeyword: AEKeyword(keyASSubroutineName))
    call.setParam(args, forKeyword: AEKeyword(keyDirectObject))
    return call
  }
  // Ask on a worker thread before starting the timed delivery. The automatic
  // path never brings up a fresh consent prompt for an incoming message.
  static func prepare(ask: Bool) async -> String? {
    let bundle = "com.apple.MobileSMS"
    if NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty {
      let config = NSWorkspace.OpenConfiguration()
      config.activates = false
      do {
        _ = try await NSWorkspace.shared.openApplication(
          at: URL(fileURLWithPath: "/System/Applications/Messages.app"), configuration: config)
      } catch { return "无法启动“信息”，请先手动打开并登录。" }
    }
    let status = await Task.detached(priority: .userInitiated) {
      let app = NSAppleEventDescriptor(bundleIdentifier: bundle)
      return AEDeterminePermissionToAutomateTarget(
        app.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
    }.value
    return problem(for: Int(status))
  }
  static func problem(for code: Int) -> String? {
    switch code {
    case 0: return nil
    case -1744: return "尚未授权。首次发送测试信息时，系统会询问是否允许控制“信息”。"
    case -1743: return "请在系统设置 → 隐私与安全性 → 自动化中允许 F40 Desk 控制“信息”。"
    case -1712: return "“信息”响应超时，发送结果未知。请先检查对话。"
    case -1728: return "请检查 Mac 的 iMessage 登录状态和接收地址。"
    default: return "“信息”返回错误（\(code)），请检查登录和自动化授权。"
    }
  }
  static func submit(to address: String, body: String) -> String? {
    guard let script = NSAppleScript(source: source) else { return "无法加载“信息”脚本" }
    var error: NSDictionary?
    let result = script.executeAppleEvent(event(to: address, body: body), error: &error)
    if result.booleanValue && error == nil { return nil }
    let code = (error?[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? 0
    return problem(for: code) ?? "未收到“信息”的确认，请先检查对话。"
  }
}
