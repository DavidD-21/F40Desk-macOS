import SwiftUI

enum Ink {
  static let ocean = Color(red: 0.015, green: 0.51, blue: 0.49)
  static let mint = Color(red: 0.34, green: 0.94, blue: 0.81)
  static let sky = Color(red: 0.33, green: 0.50, blue: 0.94)
  static let night = Color(red: 0.055, green: 0.105, blue: 0.17)
  static func workspace(_ scheme: ColorScheme) -> Color {
    scheme == .dark
      ? Color(red: 0.076, green: 0.093, blue: 0.12) : Color(red: 0.956, green: 0.967, blue: 0.981)
  }
}
struct Tile<Content: View>: View {
  @Environment(\.colorScheme) private var scheme
  @ViewBuilder var content: () -> Content
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    VStack(alignment: .leading, spacing: 12, content: content)
      .frame(maxWidth: .infinity, alignment: .leading).padding(17)
      .background(scheme == .dark ? Color.white.opacity(0.06) : Color.white, in: shape)
      .overlay(shape.strokeBorder(Color.primary.opacity(0.065)))
      .shadow(color: .black.opacity(0.025), radius: 4, y: 2)
  }
}
struct SectionLabel: View {
  var title: String
  var symbol: String
  init(_ title: String, _ symbol: String) {
    self.title = title
    self.symbol = symbol
  }
  var body: some View {
    Label {
      Text(title).font(.system(size: 14, weight: .semibold))
    } icon: {
      Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 18)
    }
  }
}
struct Emblem: View {
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 11, style: .continuous)
        .fill(
          LinearGradient(
            colors: [Ink.mint, Color(red: 0.11, green: 0.72, blue: 0.77)], startPoint: .topLeading,
            endPoint: .bottomTrailing))
      HStack(alignment: .bottom, spacing: 2.5) {
        ForEach(0..<4) { i in
          Capsule().fill(Ink.night).frame(width: 3.5, height: CGFloat(6 + i * 5))
        }
      }
    }.frame(width: 37, height: 37).accessibilityHidden(true)
  }
}
struct Rail: View {
  @ObservedObject var d: Desk
  static let names = ["概览", "短信", "流量", "网络工具", "位置对比", "设置"]
  static let symbols = [
    "square.grid.2x2.fill", "bubble.left.and.bubble.right.fill", "chart.bar.fill", "network",
    "location.north.circle.fill", "gearshape.fill",
  ]
  func item(_ i: Int) -> some View {
    let selected = d.selection == i
    return Button {
      d.selection = i
    } label: {
      HStack(spacing: 12) {
        Image(systemName: Self.symbols[i]).font(.system(size: 15)).frame(width: 19)
        Text(Self.names[i]).font(.system(size: 14, weight: selected ? .semibold : .medium))
        Spacer(minLength: 0)
        if i == 1 && d.count > 0 {
          Text(String(d.count)).font(.caption.bold()).foregroundStyle(Ink.night)
            .padding(.horizontal, 6).padding(.vertical, 2).background(Ink.mint, in: Capsule())
        }
      }.foregroundStyle(selected ? Ink.mint : Color.white.opacity(0.78))
        .padding(.horizontal, 13).frame(height: 41)
        .background(
          selected ? Ink.mint.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 10)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack(spacing: 9) {
        Emblem()
        Text("F40 Desk").font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(
          .white)
      }.padding(.leading, 7).padding(.bottom, 28)
      ForEach(0...2, id: \.self) { i in item(i) }
      Rectangle().fill(Color.white.opacity(0.11)).frame(height: 1).padding(.vertical, 13).padding(
        .horizontal, 10)
      ForEach(3...5, id: \.self) { i in item(i) }
      Spacer()
      VStack(alignment: .leading, spacing: 8) {
        Label(d.connectionName, systemImage: d.wifiOnly ? "wifi" : "cable.connector")
          .font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
          .foregroundStyle(Ink.mint)
        Text(d.wifiOnly ? "已配对 · " + d.device : ("F40 / " + d.device + (d.power.latest.map { String(format:" · %.2f W",$0.watts) } ?? "")))
          .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.white.opacity(0.72))
          .help(d.wifiOnly ? "管理页通过 Wi-Fi 连接，USB 功耗读取已停止" : "最近一次 USB 端口读数，详见「续航估算」")
      }.padding(.leading, 12)
    }.padding(.horizontal, 13).padding(.vertical, 24).frame(width: 178)
      .background(
        LinearGradient(
          colors: [Ink.night, Color(red: 0.035, green: 0.075, blue: 0.13)], startPoint: .top,
          endPoint: .bottom)
      )
      .environment(\.colorScheme, .dark)
  }
}

// The silhouette and radio contours scale independently of telemetry.
struct ModemArt: View {
  var body: some View {
    ZStack {
      Canvas { ctx, size in
        for i in 0..<19 {
          let r = CGFloat(i) * 10 + 53
          let rect = CGRect(
            x: size.width * 0.53 - r, y: size.height * 0.54 - r * 0.72, width: r * 2,
            height: r * 1.44)
          ctx.stroke(
            Path(ellipseIn: rect), with: .color(.white.opacity(0.16 - Double(i) * 0.007)),
            lineWidth: 0.8)
        }
      }.rotationEffect(.degrees(-16))
      ZStack {
        RoundedRectangle(cornerRadius: 3)
          .fill(
            LinearGradient(
              colors: [.white, .gray.opacity(0.7), .white], startPoint: .top, endPoint: .bottom)
          )
          .frame(width: 40, height: 32).offset(x: -87)
        VStack(spacing: 8) {
          ForEach(0..<2) { _ in Rectangle().fill(Ink.night).frame(width: 6, height: 5) }
        }.offset(x: -97)
        Capsule().fill(Color(white: 0.65)).frame(width: 172, height: 59).offset(y: 4)
        Capsule().fill(
          LinearGradient(
            colors: [.white, Color(white: 0.97), Color(white: 0.84)], startPoint: .top,
            endPoint: .bottom)
        )
        .frame(width: 172, height: 59)
        Rectangle().fill(.black.opacity(0.15)).frame(width: 1, height: 59).offset(x: -51)
        Text("F40").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(
          Ink.night.opacity(0.76)
        ).offset(x: 5)
        Capsule().fill(Ink.night).frame(width: 17, height: 5).offset(x: 58)
        Capsule().fill(Ink.mint).frame(width: 11, height: 2).offset(x: 58)
      }.rotationEffect(.degrees(-17)).shadow(color: .black.opacity(0.29), radius: 10, x: 2, y: 14)
    }.accessibilityHidden(true)
  }
}

struct UsageMeter: View {
  var value: Double
  var color: Color
  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.secondary.opacity(0.13))
        Capsule().fill(color.gradient).frame(width: geo.size.width * min(max(value, 0), 1))
      }
    }.frame(height: 8)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("占比")
      .accessibilityValue(value.formatted(.percent.precision(.fractionLength(1))))
  }
}
