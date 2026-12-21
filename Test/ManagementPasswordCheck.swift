// Run separately on macOS. Uses a local AppKit control and synthetic text only.
import AppKit
import SwiftUI

@main @MainActor struct ManagementPasswordCheck {
  static func main() {
    _ = NSApplication.shared
    var value = ""
    var returns = 0
    let binding = Binding<String>(get: { value }, set: { value = $0 })
    let input = ManagementPassword(text: binding, placeholder: "Test", onReturn: { returns += 1 })
    let field = ManagementPassword.secureField(placeholder: "Test")
    let coordinator = input.makeCoordinator()
    field.delegate = coordinator
    let cell = field.cell as! PasswordCell
    precondition(cell.echosBullets)
    precondition(cell.allowedInputSourceLocales == nil && cell.direct)
    for code in 32...126 {
      let key = String(UnicodeScalar(code)!)
      precondition(PasswordCell.literal(key, modifiers: [], composing: false) == key)
      precondition(PasswordCell.literal(key, modifiers: .shift, composing: false) == key)
      precondition(PasswordCell.literal(key, modifiers: .capsLock, composing: false) == key)
    }
    func unexpected() -> String { fatalError("Shortcuts or composition must pass untouched") }
    for flags: NSEvent.ModifierFlags in [.command, .option, .control, .function, [.control, .option]] {
      precondition(PasswordCell.literal(unexpected(), modifiers: flags, composing: false) == nil)
    }
    precondition(PasswordCell.literal(unexpected(), modifiers: [], composing: true) == nil)
    for text: String? in [nil, "", "中", "ä", "é", "あ", "🙂", "ab", "\n", "\r", "\t", "\u{7f}"] {
      precondition(PasswordCell.literal(text, modifiers: [], composing: false) == nil)
    }
    for text in ["u", "auz", "uU", "abcdefghijklmnopqrstuvwxyz", " 0u-$#? ", ""] {
      field.stringValue = text
      coordinator.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
      precondition(value.utf8.elementsEqual(text.utf8))
      precondition(returns == 0)
    }
    let editor = NSTextView()
    let newline = #selector(NSResponder.insertNewline(_:))
    precondition(coordinator.control(field, textView: editor, doCommandBy: newline))
    precondition(returns == 1)
    coordinator.parent = ManagementPassword(text: binding, placeholder: "Settings")
    precondition(!coordinator.control(field, textView: editor, doCommandBy: newline))
    precondition(returns == 1)
    field.stringValue = "synthetic"
    ManagementPassword.dismantleNSView(field, coordinator: coordinator)
    precondition(field.stringValue.isEmpty && field.delegate == nil)
    print("PASS unrestricted secure field, printable ASCII, IME, shortcuts, case and punctuation, return behavior, removal")
  }
}
