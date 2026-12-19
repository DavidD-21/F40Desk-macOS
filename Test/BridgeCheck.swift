import AppKit

@main struct BridgeCheck {
  @MainActor static func main() {
    var error: NSDictionary?
    precondition(MessagesBridge.problem(for: 0) == nil)
    precondition(MessagesBridge.problem(for: -1743)?.contains("自动化") == true)
    precondition(MessagesBridge.problem(for: -1712)?.contains("未知") == true)
    precondition(MessagesBridge.problem(for: -1728) != nil)
    let script = NSAppleScript(source: MessagesBridge.source)!
    guard script.compileAndReturnError(&error) else {
      print("Script compile error:", error ?? [:])
      exit(1)
    }
    let payload = "test \" \\ \n end tell 🚲"
    let call = MessagesBridge.event(to: "test@example.invalid", body: payload)
    let args = call.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))!
    precondition(args.atIndex(1)?.stringValue == "test@example.invalid")
    precondition(args.atIndex(2)?.stringValue == payload)
    print("PASS compile & typed iMessage arguments (no send)")
  }
}
