import Foundation
import IOKit

// PowerOutDetails uses millivolts, milliamps and milliwatts on supported Macs.
// Never use the USB current limit, the Mac's charger or whole-system load.
struct PortPower: Equatable {
  let connection: UInt64
  let port: Int
  let date: Date
  let volts, milliamps, watts: Double
  private let total, count, errors: Double?

  static func read(_ interface: String) -> PortPower? {
    withZTEDevice(interface, physical: true) { device in
      var connection: UInt64 = 0
      var transport: io_registry_entry_t = 0
      guard IORegistryEntryGetRegistryEntryID(device, &connection) == KERN_SUCCESS,
        IORegistryEntryGetParentEntry(device, "IOPort", &transport) == KERN_SUCCESS
      else { return nil }
      defer { IOObjectRelease(transport) }
      // The immediate transport must describe the modem itself, not an upstream hub.
      func property(_ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(transport, key as CFString, kCFAllocatorDefault, 0)?
          .takeRetainedValue()
      }
      guard let index = directPort(property) else { return nil }

      let battery = IOServiceGetMatchingService(
        kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
      guard battery != 0 else { return nil }
      defer { IOObjectRelease(battery) }
      var properties: Unmanaged<CFMutableDictionary>?
      guard
        IORegistryEntryCreateCFProperties(battery, &properties, kCFAllocatorDefault, 0)
          == KERN_SUCCESS,
        let values = properties?.takeRetainedValue() as? ObjectMap
      else { return nil }
      return PortPower(values, port: index, connection: connection, now: Date())
    }
  }

  static func directPort(_ property: (String) -> Any?) -> Int? {
    guard property("Vendor ID") as? Int == zteVendor,
      property("Product ID") as? Int == zteProduct,
      property("ParentBuiltInPortTypeDescription") as? String == "USB-C",
      property("Tunneled") as? Bool != true, property("Active") as? Bool == true,
      let index = property("ParentBuiltInPortNumber") as? Int, index > 0
    else { return nil }
    return index
  }

  init?(_ values: ObjectMap, port: Int, connection: UInt64, now: Date) {
    guard let timestamp = (values["UpdateTime"] as? NSNumber)?.doubleValue,
      (-2...120).contains(now.timeIntervalSince1970 - timestamp),
      let rows = values["PowerOutDetails"] as? [ObjectMap]
    else { return nil }
    let matches = rows.filter { $0["PortIndex"] as? Int == port }
    guard matches.count == 1, let row = matches.first else { return nil }
    func value(_ key: String) -> Double? {
      guard let x = (row[key] as? NSNumber)?.doubleValue, x.isFinite, x >= 0 else { return nil }
      return x
    }
    guard let mv = value("AdapterVoltage"), (4000...5600).contains(mv),
      let ma = value("Current"), ma > 0, ma <= 3000
    else { return nil }
    let derived = mv * ma / 1_000_000
    let measured = value("Watts").map { $0 / 1000 } ?? derived
    guard Self.valid(measured), abs(measured - derived) <= max(0.04, derived * 0.1) else {
      return nil
    }
    self.port = port
    self.connection = connection
    date = Date(timeIntervalSince1970: timestamp)
    volts = mv / 1000
    milliamps = ma
    watts = measured
    total = value("AccumulatedPower")
    count = value("AccumulatorCount")
    errors = value("AccumulatorErrorCount")
  }

  static func valid(_ watts: Double) -> Bool { (0.05...16).contains(watts) }

  // Counters are cumulative across many minutes. Subtract only within the same
  // USB attachment, weighting the interval by the actual number of samples.
  func mean(since start: PortPower) -> Double? {
    guard connection == start.connection, port == start.port, date > start.date,
      errors == start.errors, let total, let count, let base = start.total, let n = start.count,
      count > n, total > base
    else { return nil }
    let result = (total - base) / (count - n) / 1000
    return Self.valid(result) ? result : nil
  }
}

struct PowerWindow {
  private var points: [PortPower] = []
  // Keep a labelled reference in memory when the modem moves to the power bank.
  private(set) var lastAverage: (date: Date, watts: Double)?
  var latest: PortPower? { points.last }
  var estimateWatts: Double? { average ?? latest?.watts ?? lastAverage?.watts }
  var average: Double? {
    guard let start = points.first else { return nil }
    return latest?.mean(since: start)
  }
  var duration: TimeInterval {
    guard let start = points.first, let latest else { return 0 }
    return latest.date.timeIntervalSince(start.date)
  }

  mutating func record(_ sample: PortPower?) {
    guard let sample else {
      points.removeAll()
      return
    }
    if let latest {
      if latest == sample { return }
      if sample.date.timeIntervalSince(latest.date) > 125 || sample.mean(since: latest) == nil {
        points.removeAll()
      }
    }
    points.removeAll { sample.date.timeIntervalSince($0.date) > 600 }
    points.append(sample)
    if let average { lastAverage = (sample.date, average) }
  }
}

struct PowerBank {
  let usableWh: Double

  // Some labels state delivered capacity at 5 V. The conversion loss is already included there.
  init?(capacity: Double, ratedAt5V: Bool = false, cellVolts: Double = 3.7, efficiency: Double = 85)
  {
    guard (1...1_000_000).contains(capacity) else { return nil }
    if ratedAt5V {
      usableWh = capacity / 1000 * 5
    } else {
      guard (2.5...4.5).contains(cellVolts), (1...100).contains(efficiency) else { return nil }
      usableWh = capacity / 1000 * cellVolts * efficiency / 100
    }
  }

  func hours(watts: Double, percent: Double = 100) -> Double? {
    guard PortPower.valid(watts), (0...100).contains(percent) else { return nil }
    return usableWh * percent / 100 / watts
  }
}
