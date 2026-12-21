import SwiftUI

@MainActor extension Desk {
  var relaySlot: String {
    if !flow.slot.isEmpty { return "slot:" + flow.slot }
    if selectedSIM == "外插 SIM" || selectedSIM.hasPrefix("内置卡") { return selectedSIM }
    return ""
  }
  func relayIdentity() -> String? {
    guard !paused, logged else { return nil }
    return currentDeviceID
  }
  func checkRelayAccess() {
    guard !relaySending else { return }
    relaySending = true
    Task {
      defer { relaySending = false }
      relayNote = await MessagesBridge.prepare(ask: false) ?? "已获自动化权限，尚未验证手机送达。"
    }
  }
  func sendRelayTest() {
    guard relayConfig == nil, !relaySending,
      let target = RelayPreference.email(relayAddress)
    else { return }
    relayTested = nil
    relaySending = true
    relayNote = "正在检查自动化权限，请留意系统提示。"
    Task {
      defer { relaySending = false }
      if let problem = await MessagesBridge.prepare(ask: true) {
        relayNote = problem
        return
      }
      guard relayPanel, RelayPreference.email(relayAddress) == target else {
        relayNote = "已取消，未发送测试信息。"
        return
      }
      if let problem = MessagesBridge.submit(to: target, body: MessagesBridge.testBody) {
        relayNote = problem
      } else {
        relayTested = target
        relayNote = "测试请求已交给“信息”。请先在 iPhone 的对话中核对。"
      }
    }
  }
  func enableRelay() {
    guard !relaySending, relayConfig == nil, let address = RelayPreference.email(relayAddress),
      relayTested == address
    else { return }
    guard let id = relayIdentity(), !relaySlot.isEmpty, !lastCheck.isEmpty, errors == 0 else {
      relayNote = "请先连接 F40、登录，并等收件箱完成刷新。"
      return
    }
    let config = RelayPreference(
      destination: address, mode: relayMode, deviceID: id, slot: relaySlot)
    guard let data = try? JSONEncoder().encode(config) else { return }
    UserDefaults.standard.set(data, forKey: "F40.relay")
    relayConfig = config
    relayTested = nil
    relayAddress = ""
    relayWindow = RelayWindow()
    _ = relayWindow.receive(inbox.snapshots)
    relayNote = "已开启。只转发此后检测到的新短信。"
  }
  func disableRelay() {
    UserDefaults.standard.removeObject(forKey: "F40.relay")
    relayConfig = nil
    relayTested = nil
    relayAddress = ""
    relayWindow = RelayWindow()
    relayNote = "已关闭并清除接收邮箱。此前发出的副本仍在“信息”中。"
  }
  func processRelay(_ snapshots: [Int: [Letter]]) async {
    guard let config = relayConfig, !relaySending else { return }
    guard let id = relayIdentity(), !relaySlot.isEmpty else {
      relayWindow.beginHandoff()
      relayNote = "已暂停，等待核对 F40 和卡槽。"
      return
    }
    guard config.matches(id, relaySlot) else {
      relayWindow = RelayWindow()
      relayNote = "已暂停，等待已配对的 F40 与原卡槽。"
      return
    }
    // Commit new fingerprints only once this session is still eligible to send.
    var updated = relayWindow
    let items = updated.receive(snapshots)
    if relayNote.isEmpty || relayNote.hasPrefix("已暂停") {
      relayNote = "正在监听新短信。"
    }
    guard let text = config.mode.message(items) else {
      relayWindow = updated
      return
    }
    relaySending = true
    defer { relaySending = false }
    let session = generation
    let permissionError = await MessagesBridge.prepare(ask: false)
    guard session == generation, relayConfig == config, config.matches(relayIdentity(), relaySlot)
    else { return }
    relayWindow = updated
    if let problem = permissionError ?? MessagesBridge.submit(to: config.destination, body: text) {
      disableRelay()
      relayNote = "转发已关闭。" + problem + " 未自动重发，请在本机收件箱核对。"
    } else {
      relayNote = Date().formatted(date: .omitted, time: .standard) + " 已交给“信息”处理，未核实送达。"
    }
  }
}

struct RelayPanel: View {
  @ObservedObject var d: Desk
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      HStack(spacing: 12) {
        Image(systemName: "iphone.radiowaves.left.and.right").font(.system(size: 24))
          .foregroundStyle(Color.accentColor).frame(width: 44, height: 44)
          .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
        VStack(alignment: .leading, spacing: 3) {
          Text("转到自己的 iMessage").font(.title2.bold())
          Text("通过 Mac 的“信息”发送副本").foregroundStyle(.secondary)
        }
        Spacer()
        Button("完成") { d.relayPanel = false }.keyboardShortcut(.cancelAction)
      }
      if let config = d.relayConfig {
        Tile {
          SectionLabel("已开启 · " + config.mode.title, "checkmark.circle.fill")
          Text(verbatim: config.destination).font(.headline)
          Text(config.mode.detail).foregroundStyle(.secondary)
          Button("关闭转发并清除邮箱", role: .destructive) { d.disableRelay() }
        }
      } else {
        Tile {
          HStack {
            SectionLabel("1   测试接收地址", "message.fill")
            Spacer()
            Button("检查权限") { d.checkRelayAccess() }.disabled(d.relaySending)
          }
          Text("填写 iPhone「设置 → App → 信息 → 发送与接收」中已勾选的本人邮箱。首次使用需要允许控制“信息”。")
            .foregroundStyle(.secondary)
          HStack {
            TextField(
              "本人 iMessage 邮箱",
              text: Binding(
                get: { d.relayAddress },
                set: {
                  // SwiftUI can write the same field value back when the sheet reopens.
                  guard d.relayAddress != $0 else { return }
                  d.relayAddress = $0
                  if RelayPreference.testApplies(d.relayTested, to: $0) { return }
                  d.relayTested = nil
                  d.relayNote = ""
                })
            ).textFieldStyle(.roundedBorder).disabled(d.relaySending)
            Button("发送测试信息") { d.sendRelayTest() }
              .disabled(
                RelayPreference.email(d.relayAddress) == nil || d.relaySending
                  || d.relayTested != nil)
          }
          if d.relayTested != nil {
            Button("没有收到？重新核对地址") {
              d.relayTested = nil
              d.relayNote = ""
            }.buttonStyle(.link)
          }
        }
        Tile {
          SectionLabel("2   选择转发内容", "text.bubble")
          Picker("内容", selection: $d.relayMode) {
            ForEach(RelayMode.allCases, id: \.self) { m in Text(m.title).tag(m) }
          }.labelsHidden().pickerStyle(.segmented)
          Text(d.relayMode.detail).foregroundStyle(.secondary)
          Button("已在本人 iPhone 收到测试，开启转发") { d.enableRelay() }
            .buttonStyle(.borderedProminent)
            .disabled(
              !RelayPreference.testApplies(d.relayTested, to: d.relayAddress) || d.relaySending
                || !d.logged || d.lastCheck.isEmpty
                || d.relaySlot.isEmpty || d.errors > 0)
          if !d.logged || d.lastCheck.isEmpty || d.relaySlot.isEmpty || d.errors > 0 {
            Text("开启前需登录 F40，确认卡槽并完成收件箱刷新。").font(.caption)
          }
        }
      }
      if !d.relayNote.isEmpty {
        Text(d.relayNote).foregroundStyle(.primary).font(.callout.weight(.medium))
      }
      Text("开启后在本机保存邮箱和设置，按 F40 和卡槽匹配。换实体卡前请关闭。短时切换连接会保留去重记录，重启应用不补发历史。请勿在副本对话中回复原发件人。")
        .font(.caption).foregroundStyle(.secondary)
    }.fixedSize(horizontal: false, vertical: true).padding(22).frame(width: 510)
  }
}
