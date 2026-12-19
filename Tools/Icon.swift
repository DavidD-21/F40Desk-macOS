// Draw the same four-bar mark used in the sidebar, at each macOS icon scale.
import AppKit

// ICNS stores each PNG behind a four-character type and big-endian chunk size.
func chunk(_ type: String, _ bytes: Data) -> Data {
  var length = UInt32(bytes.count + 8).bigEndian
  return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + bytes
}
var entries = Data()
for (pixels, type) in [
  (16, "icp4"), (32, "icp5"), (64, "icp6"), (128, "ic07"), (256, "ic08"), (512, "ic09"),
  (1024, "ic10"),
] {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
  let factor = CGFloat(pixels) / 100
  NSGraphicsContext.current?.cgContext.scaleBy(x: factor, y: factor)
  let mark = NSBezierPath(
    roundedRect: NSRect(x: 9, y: 9, width: 82, height: 82), xRadius: 20, yRadius: 20)
  let top = NSColor(srgbRed: 0.34, green: 0.95, blue: 0.81, alpha: 1)
  let bottom = NSColor(srgbRed: 0.07, green: 0.68, blue: 0.75, alpha: 1)
  NSGradient(starting: top, ending: bottom)?.draw(in: mark, angle: -60)
  NSColor(srgbRed: 0.05, green: 0.10, blue: 0.17, alpha: 1).setFill()
  for i in 0..<4 {
    let bar = NSRect(x: 26 + i * 13, y: 27, width: 9, height: 13 + 11 * i)
    NSBezierPath(roundedRect: bar, xRadius: 4.5, yRadius: 4.5).fill()
  }
  NSGraphicsContext.restoreGraphicsState()

  let png = rep.representation(using: .png, properties: [:])!
  entries.append(chunk(type, png))
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])
try chunk("icns", entries).write(to: url)
guard let image = NSImage(contentsOf: url), image.isValid else { fatalError("Invalid icon") }
