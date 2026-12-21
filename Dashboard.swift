import SwiftUI

struct Spark: View {
  let data: [Double?]
  let color: Color
  var body: some View {
    Canvas { ctx, size in
      let samples = data.compactMap { $0 }
      guard let low = samples.min(), let high = samples.max() else { return }
      let pad = max(1, (high - low) * 0.15)
      let range = high - low + 2 * pad
      for row in 0...2 {
        let y = 4 + (size.height - 8) * CGFloat(row) / 2
        var guide = Path()
        guide.move(to: CGPoint(x: 0, y: y))
        guide.addLine(to: CGPoint(x: size.width, y: y))
        ctx.stroke(
          guide, with: .color(.secondary.opacity(0.22)),
          style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))
      }
      var line = Path()
      var first: CGPoint?
      var last: CGPoint?
      func drawSegment(_ context: inout GraphicsContext) {
        guard let a = first, let b = last else { return }
        var area = line
        area.addLine(to: CGPoint(x: b.x, y: size.height))
        area.addLine(to: CGPoint(x: a.x, y: size.height))
        area.closeSubpath()
        context.fill(
          area,
          with: .linearGradient(
            Gradient(colors: [color.opacity(0.27), color.opacity(0.012)]), startPoint: .zero,
            endPoint: CGPoint(x: 0, y: size.height)))
        context.stroke(
          line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        context.fill(
          Path(ellipseIn: CGRect(x: b.x - 3, y: b.y - 3, width: 6, height: 6)), with: .color(color))
      }
      for (i, v) in data.enumerated() {
        guard let v else {
          drawSegment(&ctx)
          line = Path()
          first = nil
          last = nil
          continue
        }
        let pt = CGPoint(
          x: 4 + Double(i) / Double(max(1, data.count - 1)) * (size.width - 8),
          y: 4 + (1 - (v - low + pad) / range) * (size.height - 8))
        if first == nil {
          first = pt
          line.move(to: pt)
        } else {
          line.addLine(to: pt)
        }
        last = pt
      }
      drawSegment(&ctx)
    }.frame(height: 46)
      .overlay {
        if data.compactMap({ $0 }).isEmpty {
          Text("等待读数").font(.caption).foregroundStyle(.secondary)
        }
      }
      .accessibilityHidden(true)
  }
}
struct StatColumn: View {
  let title: String, value: String, unit: String
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.callout).foregroundStyle(.secondary)
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
        if !unit.isEmpty { Text(unit).font(.caption).foregroundStyle(.secondary) }
      }.lineLimit(1).minimumScaleFactor(0.68)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
struct Overview: View {
  @ObservedObject var d: Desk
  @ObservedObject var lab: NetworkLab
  var metric: Int { d.signalMetric }
  var slot: String {
    d.selectedSIM.isEmpty ? (d.flow.slot.isEmpty ? "卡槽待确认" : "卡槽 " + d.flow.slot) : d.selectedSIM
  }
  var banner: some View {
    ZStack(alignment: .leading) {
      LinearGradient(
        colors: [Ink.night, Color(red: 0.04, green: 0.24, blue: 0.31), Ink.ocean],
        startPoint: .leading, endPoint: .trailing)
      ModemArt().frame(width: 310).frame(maxWidth: .infinity, alignment: .trailing)
      VStack(alignment: .leading, spacing: 9) {
        HStack(spacing: 7) {
          Image(systemName: "cellularbars", variableValue: Double(d.bars) / 4).foregroundStyle(
            Ink.mint)
          Text(
            d.latest?.band.replacingOccurrences(of: "NR BAND ", with: "n").replacingOccurrences(
              of: "RedCap", with: "5G RedCap") ?? "正在读取频段"
          ).font(.system(size: 12, weight: .semibold, design: .monospaced))
          Text("·   数据" + d.flow.state).font(.callout)
        }.foregroundStyle(.white.opacity(0.87))
        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text(d.flow.carrier).font(.system(size: 25, weight: .bold))
          Text(slot).font(.callout.weight(.medium)).foregroundStyle(.white.opacity(0.86))
        }
        HStack(spacing: 18) {
          Button {
            d.selection = 3
          } label: {
            Label(d.wifiOnly ? "Wi-Fi 已连接" : lab.label, systemImage: d.wifiOnly || !lab.cellFirst ? "wifi" : "cable.connector")
          }
          Button {
            d.gotoDevice("network_info")
          } label: {
            Label("设备信息", systemImage: "info.circle")
          }
        }.font(.callout.weight(.medium)).buttonStyle(.plain).foregroundStyle(Ink.mint)
      }.lineLimit(1).minimumScaleFactor(0.74).padding(.leading, 22).padding(.trailing, 264)
    }.frame(height: 128).foregroundStyle(.white).clipShape(
      RoundedRectangle(cornerRadius: 17, style: .continuous))
  }
  var speed: some View {
    Tile {
      HStack {
        SectionLabel("蜂窝速率", "arrow.up.arrow.down")
        Spacer()
        Text("下载趋势 · \(min(90,d.history.count)) 次").font(.caption).foregroundStyle(.secondary)
      }
      HStack {
        StatColumn(title: "下载", value: throughput(d.flow.down), unit: "")
        StatColumn(title: "上传", value: throughput(d.flow.up), unit: "")
      }
      Spark(data: d.history.suffix(90).map { $0.flow.down }, color: Color.accentColor)
    }
  }
  var traffic: some View {
    let used = d.book.total(Date())
    let budget = d.book.budget * 1e9
    return Tile {
      HStack {
        SectionLabel("流量统计", "chart.bar.fill")
        Spacer()
        Button("流量管理  ›") { d.selection = 2 }.buttonStyle(.link)
      }
      HStack {
        StatColumn(title: "今日记录", value: humanBytes(d.book.daily[UsageBook.day(Date())]), unit: "")
        StatColumn(title: "本月估算", value: d.book.stamp == nil ? "—" : humanBytes(used), unit: "")
      }
      VStack(alignment: .leading, spacing: 9) {
        if budget > 0 {
          UsageMeter(value: used / budget, color: used / budget >= 0.8 ? .orange : Ink.sky)
          Text("月预算 " + fmt(d.book.budget) + " GB   ·   已用 " + fmt(100 * used / budget) + "%")
            .font(.caption).foregroundStyle(.secondary)
        } else {
          Button {
            d.selection = 2
          } label: {
            Label("设置月预算与用量提醒", systemImage: "plus.circle").font(.callout)
              .frame(maxWidth: .infinity).frame(height: 37)
              .background(Ink.sky.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
          }.buttonStyle(.plain).foregroundStyle(Ink.sky)
        }
      }.frame(height: 46)
    }
  }
  var signal: some View {
    let keys: [KeyPath<Reading, Double?>] = [\.sinr, \.rsrp, \.rsrq]
    let values = d.history.map { $0.reading[keyPath: keys[metric]] }
    return Tile {
      HStack {
        SectionLabel("信号质量", "antenna.radiowaves.left.and.right")
        Spacer()
        Picker("趋势指标", selection: $d.signalMetric) {
          Text("SINR").tag(0)
          Text("RSRP").tag(1)
          Text("RSRQ").tag(2)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 190)
        Button("位置对比  ›") { d.selection = 4 }.buttonStyle(.link).padding(.leading, 8)
      }
      HStack {
        StatColumn(title: "SINR", value: fmt(d.latest?.sinr), unit: "dB")
        StatColumn(title: "RSRP", value: fmt(d.latest?.rsrp), unit: "dBm")
        StatColumn(title: "RSRQ", value: fmt(d.latest?.rsrq), unit: "dB")
        StatColumn(title: "PCI", value: d.flow.pci, unit: "")
        StatColumn(title: "频点", value: d.flow.channel, unit: "")
      }
      HStack(spacing: 18) {
        Spark(data: values, color: Ink.sky)
        VStack(alignment: .trailing, spacing: 4) {
          Text(["SINR", "RSRP", "RSRQ"][metric] + " 中位数").font(.caption).foregroundStyle(.secondary)
          Text(fmt(median(values.compactMap { $0 })) + (metric == 1 ? " dBm" : " dB"))
            .monospacedDigit().bold()
        }.fixedSize()
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      banner
      HStack(alignment: .top, spacing: 13) {
        speed
        traffic
      }
      signal
      HotspotControls(d: d)
    }
  }
}
struct Traffic: View {
  @ObservedObject var d: Desk
  var body: some View {
    let used = d.book.total(Date())
    let budget = d.book.budget * 1e9
    let seven = (0..<7).reversed().map {
      UsageBook.day(Calendar.current.date(byAdding: .day, value: -$0, to: Date())!)
    }
    let peak = max(1, seven.map { d.book.daily[$0] ?? 0 }.max() ?? 1)
    VStack(alignment: .leading, spacing: 14) {
      Tile {
        HStack {
          StatColumn(title: "本月估算", value: d.book.stamp == nil ? "—" : humanBytes(used), unit: "")
          StatColumn(title: "本月记录增量", value: humanBytes(d.book.tracked(Date())), unit: "")
          StatColumn(
            title: "预计剩余", value: budget > 0 ? humanBytes(max(0, budget - used)) : "未设置", unit: "")
        }
        if budget > 0 {
          UsageMeter(value: used / budget, color: used / budget >= 0.8 ? .orange : Ink.sky)
        }
        Text(
          "设备计数器  " + humanBytes(d.flow.cumulative) + "    ·    "
            + (d.flow.source == "realtime" ? "本次连接" : (d.flow.source.isEmpty ? "暂无计数器" : "设备月累计"))
        ).font(.caption).foregroundStyle(.secondary)
      }
      Tile {
        SectionLabel("近七日记录", "calendar")
        ForEach(seven, id: \.self) { day in
          HStack {
            Text(day.suffix(5)).monospacedDigit()
            UsageMeter(
              value: (d.book.daily[day] ?? 0) / peak,
              color: day == seven.last ? .accentColor : Ink.sky)
            Text(humanBytes(d.book.daily[day])).frame(width: 95, alignment: .trailing)
              .monospacedDigit()
          }
        }
      }
      Tile {
        SectionLabel("流量预算与校准", "slider.horizontal.3")
        HStack {
          Text("月预算 GB")
          TextField("0 表示关闭", text: $d.limitInput)
          Text("本月已用 GB")
          TextField("留空不调整", text: $d.calibration)
          Button("保存") { d.setBudget() }.buttonStyle(.borderedProminent)
        }
        Text("按自然月统计，1 GB = 10⁹ 字节。共享套餐可按运营商已用量校准，后续仅累加本机观察到的 F40 增量。跨日离线的增量计入重连日。").fixedSize(
          horizontal: false, vertical: true
        ).foregroundStyle(.secondary)
        HStack {
          Text(d.budgetStatus)
          Spacer()
          Button(d.alerts ? "关闭用量和短信通知" : "开启 80% / 100% 及短信通知") { d.toggleAlerts() }
        }
      }
    }
  }
}

struct ToolsPanel: View {
  @ObservedObject var lab: NetworkLab
  @ObservedObject var d: Desk
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if d.wifiOnly {
        Tile {
          SectionLabel("已通过 F40 热点连接", "wifi")
          Text("自动登录和短信监听可通过 Wi-Fi 运行。双网探测、独立 USB 测速、优先级和断网保护需接入 USB 网卡。")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      } else {
      Tile {
        HStack {
          SectionLabel("链路测试", "speedometer")
          Spacer()
          if lab.running { ProgressView().controlSize(.small) }
        }
        HStack {
          Text(lab.outcome)
          Spacer()
          Button("双网探测") { lab.measure(speed: false) }.disabled(lab.running)
        }
        HStack {
          Text(lab.transfer)
          Spacer()
          Button("F40 下载测速 · 4 MB") { lab.measure(speed: true) }.disabled(lab.running)
        }
        Text(
          "优先测阿里公共 DNS 站点的 TLS 握手，不改 DNS。备用 Apple 或 Cloudflare 测 HTTPS 首包。下载测速使用 Cloudflare，另有少量协议开销。无法绑定指定接口时不改用其他网络。"
        ).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
      }
      Tile {
        HStack {
          SectionLabel("Mac 网络优先级", "arrow.up.arrow.down")
          Spacer()
          Text(lab.label).foregroundStyle(.secondary)
        }
        HStack {
          Button("优先 Wi-Fi") { d.confirmAction = "优先 Wi-Fi" }.disabled(!lab.cellFirst)
          Button("优先 F40") { d.confirmAction = "优先 F40" }.disabled(
            lab.cellFirst || lab.wifi.isEmpty)
          Button("还原原顺序") { d.confirmAction = "还原原顺序" }.disabled(!lab.hasBackup)
        }.disabled(lab.running || lab.auto)
        Text("修改系统服务顺序可能需要管理员授权，也可能使现有连接短暂重连。VPN 和特定应用仍可能自行选路。").foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Divider()
        HStack {
          Text(lab.auto ? "断网保护运行中" : "断网保护 · 本次会话").bold()
          Spacer()
          Button(lab.auto ? "停止并还原" : "启动保护") {
            if lab.auto { lab.stopAuto() } else { d.confirmAction = "启动断网保护" }
          }
          .disabled(
            !lab.auto && (lab.running || lab.cellFirst || lab.hasBackup || lab.wifi.isEmpty))
        }
        Text("须先验证 Wi-Fi 正常。每轮间隔约 30 秒，连续 3 轮失败、系统复核也失败且 F40 可达才切网。Wi-Fi 连续 3 轮恢复后还原。可能消耗 SIM 流量。")
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if !lab.note.isEmpty { Text(lab.note).foregroundStyle(.teal) }
      }
      }
      if !lab.timeline.isEmpty {
        Tile {
          ForEach(Array(lab.timeline.prefix(4).enumerated()), id: \.offset) { entry in
            Text(entry.element).font(.callout)
          }
        }
      }
    }
  }
}
struct SettingsTab: View {
  @State private var directInput = true
  @ObservedObject var d: Desk
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Tile {
        SectionLabel("设备与 SIM", "simcard")
        Text(
          "当前  " + (d.selectedSIM.isEmpty ? "请在卡管理中核对" : d.selectedSIM) + "    ·    "
            + d.flow.carrier)
        Text("内置卡由设备的流量服务提供。切卡可能中断上网和当前号码收信，应用不会自动切卡。").foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
        HStack {
          Button("卡管理") { d.gotoDevice("home") }
          Button("移动网络") { d.gotoDevice("mobile_network") }
          Button("原厂诊断") { d.gotoDevice("diagnosis") }
          Button("设备信息") { d.gotoDevice("network_info") }
        }
      }
      Tile {
        SectionLabel("钥匙串自动登录", "key")
        if d.paired {
          Label("Wi-Fi 已配对 · 接入 USB 或连接这台 F40 的热点后自动切换", systemImage: "wifi")
            .font(.callout).foregroundStyle(.teal)
        } else if !d.otherLoginSaved {
          Text("通过 USB 登录并记住这台 F40，收件箱刷新后将自动配对 Wi-Fi。")
            .font(.callout).foregroundStyle(.secondary)
        }
        Text("管理页使用本地 HTTP，请只在可信设备和网络上启用。移除登录信息也会解除 Wi-Fi 配对。").foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        if d.remembered {
          HStack {
            Text(d.loginPaused ? "上次自动登录未确认成功，已暂停" : "已为指定设备启用")
            Spacer()
            Button("关闭并移除本应用副本") { d.confirmAction = "移除登录副本" }
          }
        }
        if !d.remembered || (d.loginPaused && !d.otherLoginSaved) {
          Text("请填写刚刚在中兴原厂页验证过的管理密码，保存时不会再向设备提交。")
            .font(.callout).foregroundStyle(.secondary)
          HStack {
            ManagementPassword(text: $d.keyInput, placeholder: "输入中兴后台管理密码", direct: directInput)
            Button(d.loginPaused ? "更新并恢复自动登录" : "存入钥匙串并启用") { d.rememberLogin() }
              .disabled(d.keyInput.isEmpty || d.lastCheck.isEmpty)
          }
          PasswordInputHint(count: d.keyInput.count, direct: $directInput)
        }
        if !d.keyNote.isEmpty { Text(d.keyNote) }
      }
      Tile {
        SectionLabel("显示与通知", "bell")
        Toggle("精简菜单栏，只显示网络与新信数量", isOn: $d.compact)
        HStack {
          Text("短信与预算提醒不含号码和正文。")
          Spacer()
          Button(d.alerts ? "关闭通知" : "开启通知") { d.toggleAlerts() }
        }
        Text("历史短信仅在内存中处理。信号趋势最多保留 240 次读数，流量日记录保留最近 70 个有数据的日期。").foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
