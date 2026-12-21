import AppKit
import SwiftUI

// Let the user keep the current input source. The field's direct mode inserts the
// keyboard layout's printable ASCII before an IME can consume it as a prefix.
final class PasswordCell: NSSecureTextFieldCell {
  var direct = true
  private var handler: Any?

  static func literal(_ characters: @autoclosure () -> String?,
                      modifiers: NSEvent.ModifierFlags, composing: Bool) -> String? {
    guard !composing, modifiers.intersection([.command, .control, .option, .function]).isEmpty,
      let text = characters(), text.utf8.count == 1, let byte = text.utf8.first,
      (32...126).contains(byte)
    else { return nil }
    return text
  }

  override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
    stopDirectInput()
    let result = super.setUpFieldEditorAttributes(textObj)
    guard let editor = result as? NSTextView else { return result }
    editor.allowedInputSourceLocales = nil
    // This handler exists only while this secure cell is editing. Never inspect
    // characters from a different window, field, shortcut or active composition.
    handler = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak editor] event in
      guard let self, self.direct, let editor, let window = event.window,
        window === editor.window, window.firstResponder === editor,
        let field = self.controlView as? NSSecureTextField, field.currentEditor() === editor,
        let value = Self.literal(event.characters, modifiers: event.modifierFlags,
                                 composing: editor.hasMarkedText())
      else { return event }
      editor.insertText(value, replacementRange: editor.selectedRange())
      return nil
    }
    return result
  }

  func stopDirectInput() {
    if let handler { NSEvent.removeMonitor(handler) }
    handler = nil
  }

  override func endEditing(_ textObj: NSText) {
    stopDirectInput()
    super.endEditing(textObj)
  }
}

final class PasswordField: NSSecureTextField {
  override class var cellClass: AnyClass? {
    get { PasswordCell.self }
    set { }
  }
}

struct ManagementPassword: NSViewRepresentable {
  @Binding var text: String
  let placeholder: String
  var direct = true
  var focusOnAppear = false
  var onReturn: (() -> Void)? = nil

  final class Coordinator: NSObject, NSTextFieldDelegate {
    var parent: ManagementPassword
    init(_ parent: ManagementPassword) { self.parent = parent }

    func controlTextDidChange(_ event: Notification) {
      guard let field = event.object as? NSSecureTextField else { return }
      parent.text = field.stringValue
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
      guard command == #selector(NSResponder.insertNewline(_:)),
        let onReturn = parent.onReturn else { return false }
      onReturn()
      return true
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  static func secureField(placeholder: String) -> NSSecureTextField {
    let field = PasswordField()
    field.placeholderString = placeholder
    field.setAccessibilityLabel(placeholder)
    field.controlSize = .large
    field.font = .systemFont(ofSize: NSFont.systemFontSize(for: .large))
    field.bezelStyle = .roundedBezel
    field.lineBreakMode = .byClipping
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    (field.cell as? NSSecureTextFieldCell)?.allowedInputSourceLocales = nil
    return field
  }

  func makeNSView(context: Context) -> NSSecureTextField {
    let field = Self.secureField(placeholder: placeholder)
    field.delegate = context.coordinator
    if focusOnAppear {
      DispatchQueue.main.async { [weak field] in
        guard let field, let window = field.window else { return }
        window.makeFirstResponder(field)
      }
    }
    return field
  }

  func updateNSView(_ field: NSSecureTextField, context: Context) {
    context.coordinator.parent = self
    (field.cell as? PasswordCell)?.direct = direct
    // Polling the modem must not restart editing or replace the current selection.
    if (field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
    if field.stringValue.utf8.elementsEqual(text.utf8) { return }
    field.stringValue = text
  }

  static func dismantleNSView(_ field: NSSecureTextField, coordinator: Coordinator) {
    (field.cell as? PasswordCell)?.stopDirectInput()
    field.delegate = nil
    field.stringValue = ""
  }
}

struct PasswordInputHint: View {
  let count: Int
  @Binding var direct: Bool
  var body: some View {
    HStack {
      Toggle("字母直输", isOn: $direct)
        .toggleStyle(.checkbox).controlSize(.small)
        .help("使用当前键盘布局直接输入英文字母、数字和符号。可随时切换输入法。输入中文等需要组字的内容时请取消勾选。")
      Spacer(minLength: 6)
      Text("已输入 \(count) 个字符").monospacedDigit()
    }.font(.caption).foregroundStyle(.secondary)
  }
}
