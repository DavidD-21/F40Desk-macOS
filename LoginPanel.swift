import SwiftUI

struct LoginPanel: View {
  @State private var directInput = true
  @ObservedObject var d: Desk
  @Environment(\.colorScheme) private var scheme
  private var waiting: Bool { !d.logged && d.loginScreen == .submitting }
  private var original: Bool { d.logged || d.loginScreen == .original || waiting }

  private var prompt: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack(spacing: 12) {
        Emblem()
        VStack(alignment: .leading, spacing: 3) {
          Text("登录中兴 F40").font(.title2.bold())
          Text("本地管理页  ·  http://192.168.0.1").font(.callout.monospaced()).foregroundStyle(
            .secondary)
        }
        Spacer()
        Image(systemName: "key.fill").font(.title2).foregroundStyle(Color.accentColor)
      }
      VStack(alignment: .leading, spacing: 6) {
        ManagementPassword(
          text: $d.keyInput, placeholder: "管理页登录密码，可能与 Wi-Fi 密码不同",
          direct: directInput, focusOnAppear: true,
          onReturn: { if !d.keyInput.isEmpty { d.submitLogin(d.keyInput, remember: false) } }
        )
        PasswordInputHint(count: d.keyInput.count, direct: $directInput)
      }
      if d.otherLoginSaved {
        Text("已记住另一台设备。若要更换，请先移除原来的登录信息。").foregroundStyle(.secondary)
      } else {
        Text("选择「登录并记住」后，密码会保存在这台 Mac 的钥匙串中。下次通过 USB 或已配对的 Wi-Fi 连接这台 F40 时会自动登录。")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if !d.keyNote.isEmpty {
        Text(d.keyNote).font(.callout).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
      }
      HStack {
        Button("仅本次登录") { d.submitLogin(d.keyInput, remember: false) }.help("按回车仅登录本次")
        Spacer()
        Button("登录并记住") { d.submitLogin(d.keyInput, remember: true) }
          .buttonStyle(.borderedProminent).disabled(d.otherLoginSaved)
      }.controlSize(.large).disabled(d.keyInput.isEmpty)
      Divider()
      HStack {
        Button("使用原厂页面或切换 SIM") { d.useOriginal() }
        Spacer()
        if d.remembered { Button("移除登录信息") { d.confirmAction = "移除登录副本" } }
      }.buttonStyle(.link).font(.callout)
    }
    .padding(25).frame(width: 422)
    .background(
      scheme == .dark ? Color.white.opacity(0.06) : Color.white,
      in: RoundedRectangle(cornerRadius: 20)
    )
    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.06)))
    .shadow(color: .black.opacity(0.04), radius: 8, y: 4)
  }

  var body: some View {
    if original {
      HStack {
        if waiting {
          ProgressView().controlSize(.small)
          Text("请查看下方的中兴登录提示，应用不会自动重试。")
          Spacer()
          Button("转为手动登录") { d.useOriginal("本次已取消记住密码。") }
        } else {
          Text(
            d.pendingMode != nil
              ? d.hotspotNote : (d.keyNote.isEmpty
                ? (d.logged ? "中兴本地管理页  ·  192.168.0.1" : "请在中兴原厂页输入管理密码。登录后可在「设置」启用钥匙串自动登录。")
                : d.keyNote)
          )
          .foregroundStyle(.secondary).lineLimit(2)
          Spacer()
          if !d.logged {
            if d.remembered { Button("移除登录信息") { d.confirmAction = "移除登录副本" } }
            if d.loginDevice != nil && !d.otherLoginSaved {
              Button("登录并记住…") { d.showLoginPrompt() }
            }
          }
        }
      }
    }
    ZStack {
      // Keep the vendor page mounted so WebKit can validate and submit its own form.
      Portal(web: d.web).id(ObjectIdentifier(d.web)).clipShape(RoundedRectangle(cornerRadius: 14))
        .allowsHitTesting(original && !waiting).accessibilityHidden(!original)
      if !original {
        Ink.workspace(scheme)
        if d.loginScreen == .prompt {
          prompt
        } else {
          VStack(spacing: 16) {
            ProgressView().controlSize(.small)
            Text(d.loginProgress).multilineTextAlignment(.center).frame(maxWidth: 460)
            Button("查看原厂页面") { d.useOriginal() }.buttonStyle(.link)
          }
        }
      }
    }
  }
}
