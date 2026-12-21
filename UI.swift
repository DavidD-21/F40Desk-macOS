import SwiftUI
import WebKit

struct Portal: NSViewRepresentable {
  let web: WKWebView
  func makeNSView(context: Context) -> WKWebView { web }
  func updateNSView(_ view: WKWebView, context: Context) {}
}
struct InboxPanel: View {
  @ObservedObject var d: Desk
  var body: some View {
    HStack {
      SectionLabel("收件箱", "tray.full")
      Spacer()
      Button(d.alerts ? "关闭通知" : "开启通知") { d.toggleAlerts() }
      Button(d.show ? "隐藏短信" : "查看短信") {
        d.show.toggle()
        d.search = ""
        d.count = 0
      }.buttonStyle(.borderedProminent).disabled(d.inbox.list.isEmpty)
    }
    if d.show {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("搜索号码或内容", text: $d.search).textFieldStyle(.roundedBorder)
        Toggle("仅未读", isOn: $d.onlyNew)
        if d.copied { Text("已复制").foregroundStyle(.teal) }
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(d.visibleMessages) { m in
            Tile {
              HStack {
                if m.unread { Circle().fill(.teal).frame(width: 7, height: 7) }
                Text(verbatim: m.sender).bold()
                Spacer()
                Text(m.stamp).font(.caption).foregroundStyle(.secondary)
              }
              Text(verbatim: m.text).textSelection(.enabled)
              if let code = m.code { Button("复制验证码") { d.copyCode(code) } }
            }
          }
          if d.visibleMessages.isEmpty { Text("没有匹配短信") }
        }
      }
    } else {
      Spacer()
      VStack(spacing: 12) {
        Image(systemName: d.inbox.list.isEmpty ? "tray" : "lock").font(.system(size: 34))
          .foregroundStyle(Color.accentColor).frame(width: 86, height: 86).background(
            Color.accentColor.opacity(0.1), in: Circle())
        Text(
          d.errors > 0
            ? "收件箱暂不可用"
            : (d.lastCheck.isEmpty ? "正在检查短信支持情况" : (d.inbox.list.isEmpty ? "等待新短信" : "短信已隐藏"))
        ).font(.title3.bold())
        Text("不标记已读。验证码需手动复制，60 秒后按条件清空。").foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity)
      Spacer()
    }
  }
}
struct ComparePanel: View {
  @ObservedObject var d: Desk
  var body: some View {
    Tile {
      HStack {
        StatColumn(title: "当前 SINR", value: fmt(d.latest?.sinr), unit: "dB")
        StatColumn(title: "当前 RSRP", value: fmt(d.latest?.rsrp), unit: "dBm")
        StatColumn(title: "当前 RSRQ", value: fmt(d.latest?.rsrq), unit: "dB")
      }
    }
    ForEach([0, 1], id: \.self) { i in
      Tile {
        HStack {
          SectionLabel(
            "位置 " + (i == 0 ? "A" : "B") + "   ·   \(d.sets[i].count) / 12", "location.circle")
          Spacer()
          Text(d.sets[i].first?.band ?? "")
          Button(d.run == i ? "取消采样" : "开始采样") { d.sample(i) }.disabled(
            (d.run != nil && d.run != i) || d.latest?.sinr == nil)
        }
        Text(
          "中位数    SINR  " + fmt(median(d.sets[i].compactMap(\.sinr))) + " dB      RSRP  "
            + fmt(median(d.sets[i].compactMap(\.rsrp))) + " dBm")
        UsageMeter(value: Double(d.sets[i].count) / 12, color: i == 0 ? Color.accentColor : Ink.sky)
      }
    }
    Text(d.result).fixedSize(horizontal: false, vertical: true)
    Text("建议保持同一频段和小区，实际速度还取决于网络负载。").foregroundStyle(.secondary)
  }
}
struct Panel: View {
  @ObservedObject var d: Desk
  @Environment(\.colorScheme) private var scheme
  var active: Bool { !d.paused && !d.device.isEmpty }
  var header: some View {
    HStack(spacing: 10) {
      if !active || d.admin { Emblem() }
      VStack(alignment: .leading, spacing: 3) {
        Text(!active ? "F40 Desk" : (d.admin ? "设备管理" : Rail.names[d.selection]))
          .font(.system(size: 23, weight: .bold))
        if d.admin || !active || d.latest == nil {
          Text(d.status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
        }
      }
      Spacer()
      Button { d.show=false; d.powerPanel=true } label: {
        Label("续航估算", systemImage:"battery.75percent")
      }.help("查看 USB 端口功耗和充电宝续航")
      Button { d.relayPanel=true } label: {
        Label(d.relayConfig == nil ? "转到 iPhone":"转发已开",systemImage:"iphone")
      }.help(d.relayNote.isEmpty ? "通过 iMessage 转发新短信" : d.relayNote)
      if d.logged && active {
        Button {
          if d.admin {
            d.returnFromAdmin()
          } else {
            d.show = false
            d.admin = true
          }
        } label: {
          Label(
            d.admin ? (d.pendingMode == nil ? "返回面板" : "核对并返回") : "管理页",
            systemImage: d.admin ? "arrow.left" : "safari")
        }.disabled(d.changing)
      }
      if active { Button("停止") { d.closeSession() }.disabled(d.changing).help("停止轮询并结束当前会话") }
      Button {
        d.paused = false
        d.connect()
      } label: {
        Label("重新连接", systemImage: "arrow.triangle.2.circlepath")
      }.disabled(d.changing)
    }.controlSize(.large)
  }
  var pages: some View {
    VStack(spacing: 15) {
      header
      if !active {
        Spacer()
        Image(systemName: d.paused ? "pause.circle" : (d.pairedDeviceID == nil ? "cable.connector" : "wifi")).font(.system(size: 44))
          .foregroundStyle(Color.accentColor)
        Text(d.waitingText).font(.headline)
        if d.lab.hasBackup { Button("还原原顺序") { d.confirmAction = "还原原顺序" } }
        Spacer()
      } else if d.admin {
        LoginPanel(d:d)
      } else {
        if !d.loginNotice.isEmpty {
          HStack {
            Image(systemName:"key").foregroundStyle(Color.accentColor)
            Text(d.loginNotice).font(.callout)
            Spacer()
            Button { d.loginNotice = "" } label: { Image(systemName:"xmark.circle") }
              .buttonStyle(.plain).accessibilityLabel("关闭登录提示")
          }
        }
        if d.selection == 1 {
          InboxPanel(d: d)
        } else {
          ScrollView {
            VStack(alignment: .leading, spacing: 14) {
              switch d.selection {
              case 2: Traffic(d: d)
              case 3: ToolsPanel(lab: d.lab, d: d)
              case 4: ComparePanel(d: d)
              case 5: SettingsTab(d: d)
              default: Overview(d: d, lab: d.lab)
              }
            }.padding(2)
          }.id(d.selection)
        }
        HStack(spacing: 7) {
          Image(systemName: "tray")
          Text("收件箱  " + (d.lastCheck.isEmpty ? "—" : d.lastCheck) + "   ·   " + d.sms).lineLimit(1)
            .help(d.sms)
          Spacer()
          Button {
            d.next = .distantPast
            d.lastSMS = .distantPast
            d.tick()
          } label: {
            Label("刷新", systemImage: "arrow.clockwise")
          }.disabled(d.busy || d.changing)
        }.font(.caption).foregroundStyle(.secondary)
      }
    }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  var body: some View {
    HStack(spacing: 0) {
      if active && !d.admin { Rail(d: d) }
      pages
    }
    .frame(minWidth: 838, minHeight: 605)
    .background(Ink.workspace(scheme))
    .accentColor(scheme == .dark ? Ink.mint : Ink.ocean)
    .sheet(isPresented:$d.powerPanel){PowerSheet(d:d)}
    .sheet(isPresented:$d.relayPanel){RelayPanel(d:d)}
    .alert(
      d.confirmAction,
      isPresented: Binding(
        get: { !d.confirmAction.isEmpty }, set: { if !$0 { d.confirmAction = "" } }),
      presenting: d.confirmAction
    ) { action in
      Button("取消", role: .cancel) {}
      Button("确认") {
        switch action {
        case "启动断网保护": d.lab.toggleAuto()
        case "还原原顺序": d.lab.apply(nil)
        case "优先 F40", "优先 Wi-Fi": d.lab.apply(action == "优先 F40")
        case "移除登录副本": d.forgetLogin()
        default: break
        }
      }
    } message: { action in
      Text(
        action == "移除登录副本"
          ? "删除 F40 Desk 在这台 Mac 上保存的管理密码，关闭自动登录。设备的管理密码保持不变。"
          : (action == "启动断网保护"
            ? "将定期检测阿里公共 DNS 站点、Apple 或 Cloudflare。Wi-Fi 故障时会调整 Mac 网络服务顺序并消耗 SIM 流量，恢复后尝试还原。若异常退出，请重新打开应用手动还原。"
            : "即将修改 Mac 网络服务顺序。现有连接可能重连，F40 优先时会使用 SIM 流量。不会修改 VPN 配置。"))
    }
  }
}
struct StatusLabel: View {
  @ObservedObject var d: Desk
  var body: some View {
    HStack(spacing: 4) {
      Image(
        systemName: d.device.isEmpty ? "antenna.radiowaves.left.and.right.slash" : "cellularbars",
        variableValue: Double(d.bars) / 4)
      Text(d.menuTitle).monospacedDigit()
    }
  }
}
@main struct F40Desk: App {
  @StateObject private var desk = Desk()
  var body: some Scene {
    Window("F40 Desk", id: "main") { Panel(d: desk) }.defaultSize(width: 1010, height: 762)
    MenuBarExtra {
      Tray(d: desk)
    } label: {
      StatusLabel(d: desk)
    }
  }
}
struct Tray: View {
  @ObservedObject var d: Desk
  @Environment(\.openWindow) var openWindow
  var body: some View {
    Text(d.status)
    Text(d.sms)
    Button(d.relayConfig == nil ? "转到 iPhone…" : "管理 iMessage 转发…") {
      d.show=false
      openWindow(id:"main")
      NSApp.activate(ignoringOtherApps:true)
      d.relayPanel=true
    }.disabled(d.powerPanel)
    Text("↓ " + throughput(d.flow.down) + "    ↑ " + throughput(d.flow.up))
    Button("续航估算" + (d.power.latest.map { String(format:"  ·  %.2f W",$0.watts) } ?? "") + "…") {
      d.show=false
      openWindow(id:"main")
      NSApp.activate(ignoringOtherApps:true)
      d.powerPanel=true
    }.disabled(d.relayPanel)
    ForEach([0, 1, 3], id: \.self) { i in
      Button(i == 0 ? "打开概览" : (i == 1 ? "短信收件箱" : "网络工具")) {
        d.selection = i
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
      }
    }
    Divider()
    Menu("F40 热点 · " + (d.hotspot?.description ?? "待核对")) {
      ForEach(Hotspot.allCases) { mode in
        Button {
          openWindow(id: "main")
          NSApp.activate(ignoringOtherApps: true)
          d.checkHotspot(mode)
        } label: {
          Label(mode.title, systemImage: d.hotspot == mode ? "checkmark" : "wifi")
        }
        .disabled(d.wifiOnly || !d.canControl || d.hotspot == nil || d.hotspot == mode)
      }
      Divider()
      Button("刷新热点状态") { d.checkHotspot() }.disabled(!d.canControl)
    }
    Divider()

    Button("退出") { NSApp.terminate(nil) }
  }
}
