import SwiftUI

struct PowerSheet: View {
  @ObservedObject var d: Desk
  var body: some View { PowerPanel(power: d.power, paused: d.paused) }
}

struct PowerPanel: View {
  let power: PowerWindow
  let paused: Bool
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var scheme
  @AppStorage("F40.power.capacity") private var capacity = "20000"
  @AppStorage("F40.power.rated") private var rated = ""
  @AppStorage("F40.power.ratedAt5V") private var ratedAt5V = false
  @AppStorage("F40.power.voltage") private var voltage = "3.7"
  @AppStorage("F40.power.efficiency") private var efficiency = "85"
  @AppStorage("F40.power.manual") private var manual = "1.50"
  @State private var manualMode = false
  @State private var level = 100.0

  private func number(_ text: String) -> Double {
    Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .nan
  }
  private var bank: PowerBank? {
    PowerBank(
      capacity: number(ratedAt5V ? rated : capacity), ratedAt5V: ratedAt5V,
      cellVolts: number(voltage), efficiency: number(efficiency))
  }
  private var watts: Double? {
    if !manualMode { return power.estimateWatts }
    let value = number(manual)
    return PortPower.valid(value) ? value : nil
  }
  private var source: String {
    if manualMode { return "手动功耗" }
    if power.average != nil {
      return power.duration < 60 ? "区间平均" : "近 \(Int(power.duration / 60)) 分钟平均"
    }
    if power.latest != nil { return "单次读数" }
    return power.lastAverage == nil ? "等待功耗" : "上次平均"
  }
  private var status: String {
    if paused { return "USB 读取已停止" }
    guard let p = power.latest else {
      return power.lastAverage == nil ? "未取得独立端口读数，请直连 F40 或手动输入功耗。" : "当前没有新的 USB 端口读数"
    }
    return "USB-C 端口 \(p.port)   ·   " + String(format: "%.2f V × %.0f mA", p.volts, p.milliamps)
      + "   ·   " + p.date.formatted(date: .omitted, time: .standard) + " 更新"
  }
  private var hero: some View {
    HStack(spacing: 20) {
      VStack(alignment: .leading, spacing: 6) {
        Text(level == 100 ? "满电预计续航" : "剩余 \(Int(level))% 预计续航").foregroundStyle(Ink.mint)
        HStack(alignment: .firstTextBaseline, spacing: 7) {
          let hours = watts.flatMap { bank?.hours(watts: $0, percent: level) }
          Text(fmt(hours)).font(.system(size: 38, weight: .bold, design: .rounded))
          Text("小时").font(.headline)
        }
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 9) {
        Text(source + "   " + (watts.map { String(format: "%.2f W", $0) } ?? "—"))
          .font(.headline)
        Text("可用电量   " + fmt(bank.map { $0.usableWh * level / 100 }) + " Wh").opacity(0.86)
      }
    }.monospacedDigit().foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 15)
      .background(
        LinearGradient(
          colors: [Ink.night, Color(red: 0.02, green: 0.35, blue: 0.38)],
          startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16)
      )
      .accessibilityElement(children: .combine)
  }

  private var load: some View {
    Tile {
      HStack {
        SectionLabel("F40 功耗", "bolt.fill")
        Spacer()
        Picker("功耗来源", selection: $manualMode) {
          Text("自动读取").tag(false)
          Text("手动输入").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 194)
      }
      if manualMode {
        HStack {
          Text("平均功耗")
          input("平均功耗", $manual, unit: "W")
          Spacer()
          if watts == nil {
            Text("请输入 0.05–16 W").foregroundStyle(.orange)
          } else {
            Text("可填写 USB 功率计的平均值").foregroundStyle(.secondary)
          }
        }
      } else {
        HStack {
          Text(status).foregroundStyle(.secondary)
          Spacer()
          if let p = power.latest {
            Text(String(format: "最近一次  %.2f W", p.watts)).bold().monospacedDigit()
          }
        }
        if power.latest != nil {
          Text(
            power.average == nil
              ? "暂按单次读数估算。系统通常每分钟更新一次，取得区间数据后自动改用均值。"
              : "按最近最多 10 分钟的 USB 平均功耗估算。开热点、弱信号或持续传输都会影响续航。"
          )
          .font(.caption).foregroundStyle(.secondary)
        } else if let last = power.lastAverage {
          Text(
            "沿用 " + last.date.formatted(date: .abbreviated, time: .shortened) + " 的均值，无法读取充电宝的实时输出。"
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private func input(_ title: String, _ text: Binding<String>, unit: String) -> some View {
    HStack(spacing: 5) {
      TextField(title, text: text).textFieldStyle(.roundedBorder)
        .frame(width: unit == "mAh" ? 80 : 59).multilineTextAlignment(.trailing)
        .accessibilityLabel(title + " " + unit)
      Text(unit).foregroundStyle(.secondary).fixedSize()
    }
  }
  private var settings: some View {
    Tile {
      HStack {
        SectionLabel("充电宝", "battery.100percent")
        Spacer()
        Picker("容量标注", selection: $ratedAt5V) {
          Text("电芯标称容量").tag(false)
          Text("5 V 额定容量").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 246)
      }
      if ratedAt5V {
        HStack {
          input("额定容量", $rated, unit: "mAh")
          Text("按铭牌上的 5 V 输出容量计算，已含转换损耗。").foregroundStyle(.secondary)
        }
      } else {
        HStack(spacing: 7) {
          input("标称容量", $capacity, unit: "mAh")
          Spacer()
          Text("电芯电压")
          input("电芯电压", $voltage, unit: "V")
          Spacer()
          Text("转换效率")
          input("转换效率", $efficiency, unit: "%")
        }
      }
      if bank == nil {
        Text(ratedAt5V ? "请填写 5 V 额定容量，例如 12600 mAh。" : "请检查容量、电芯电压（2.5–4.5 V）及转换效率（1–100%）。")
          .foregroundStyle(.orange)
      }
      HStack {
        Text("剩余电量")
        Slider(value: Binding(get: { level }, set: { level = $0.rounded() }), in: 0...100)
          .accessibilityLabel("充电宝剩余电量")
        Text("\(Int(level))%").monospacedDigit().frame(width: 44, alignment: .trailing)
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("充电宝续航估算").font(.title2.bold())
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
      }
      hero
      load
      settings
      HStack(spacing: 9) {
        ForEach([0.9, 1.5, 2.4], id: \.self) { value in
          Button {
            manual = String(format: "%.2f", value)
            manualMode = true
          } label: {
            HStack {
              Text(fmt(value) + " W").foregroundStyle(.secondary)
              Spacer()
              Text(fmt(bank?.hours(watts: value, percent: level)) + " 小时").fontWeight(.semibold)
            }.monospacedDigit().padding(.horizontal, 12).frame(height: 37)
              .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
              .contentShape(Rectangle())
          }.buttonStyle(.plain).help("按示例功耗估算")
        }
      }
      Text("点选示例功耗可比较续航。按充电宝仅给 F40 供电估算，剩余电量需手动设置。")
        .font(.caption).foregroundStyle(.secondary)
    }.padding(21).frame(width: 574).background(Ink.workspace(scheme))
      .accentColor(scheme == .dark ? Ink.mint : Ink.ocean)
  }
}
