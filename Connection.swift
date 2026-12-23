import CryptoKit
import Darwin
import Foundation
import SystemConfiguration

private func fingerprint(_ value: String) -> String {
  SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
}

// The keychain and relay keep their original USB device ID. The Mac's Wi-Fi
// adapter is shared by unrelated hotspots and must never be used as that ID.
struct HotspotPair: Codable, Equatable {
  static let key = "F40.hotspotPair.v1"
  let deviceID: String
  let gatewayID: String

  static func load(_ defaults: UserDefaults = .standard) -> Self? {
    guard let data = defaults.data(forKey: key),
      let pair = try? JSONDecoder().decode(Self.self, from: data),
      defaults.string(forKey: "F40.trusted") == pair.deviceID,
      !pair.deviceID.isEmpty, !pair.gatewayID.isEmpty
    else { return nil }
    return pair
  }

  // Called after the authenticated inbox has been verified and the device was remembered.
  @discardableResult
  static func enroll(_ link: F40Link, defaults: UserDefaults = .standard) -> Bool {
    guard link.usb != nil, let gateway = link.gatewayID, !gateway.isEmpty,
      defaults.string(forKey: "F40.trusted") == link.deviceID,
      LoginRecovery.load(link.deviceID, defaults: defaults) == nil
    else { return false }
    let pair = Self(deviceID: link.deviceID, gatewayID: gateway)
    if let saved = load(defaults) { return saved == pair }
    guard let data = try? JSONEncoder().encode(pair) else { return false }
    defaults.set(data, forKey: key)
    return true
  }
}

struct F40Link: Equatable {
  let usb: String?
  let wifi: String?
  let route: String
  let deviceID: String
  let gatewayID: String?

  var interface: String { usb ?? route }
  var wirelessOnly: Bool { usb == nil }
  var label: String {
    if wirelessOnly { return "Wi-Fi" }
    return wifi == nil ? "USB" : "USB + Wi-Fi"
  }

  // Adding/removing a second path to the same verified USB modem should not
  // interrupt the session. A new transport or device gets a fresh web session.
  func sameSession(as other: F40Link?) -> Bool {
    guard let other, interface == other.interface, deviceID == other.deviceID,
      wirelessOnly == other.wirelessOnly else { return false }
    if let a = gatewayID, let b = other.gatewayID { return a == b }
    return !wirelessOnly
  }

  static func current() -> F40Link? {
    F40Network.capture()?.resolve(pair: HotspotPair.load())
  }
}

func confirmedGateway(_ name: String, services: [ObjectMap]) -> String? {
  let matches = services.filter { $0["InterfaceName"] as? String == name }
  guard matches.count == 1, let entry = matches.first,
    entry["ConfirmedInterfaceName"] as? String == name,
    entry["Router"] as? String == "192.168.0.1",
    entry["ARPResolvedIPAddress"] == nil || entry["ARPResolvedIPAddress"] as? String == "192.168.0.1",
    let mac = entry["ARPResolvedHardwareAddress"] as? String,
    mac.range(of: #"^([a-fA-F0-9]{2}:){5}[a-fA-F0-9]{2}$"#, options: .regularExpression) != nil,
    mac != "00:00:00:00:00:00", let octet = UInt8(mac.prefix(2), radix: 16), octet & 1 == 0,
    entry["NetworkSignature"] as? String == "IPv4.Router=192.168.0.1;IPv4.RouterHardwareAddress=" + mac
  else { return nil }
  return fingerprint("F40LAN/v1/" + mac.lowercased())
}

func sameManagementGateway(usb: String, wifi: String, services: [ObjectMap]) -> Bool {
  guard usb != wifi, let a = confirmedGateway(usb, services: services) else { return false }
  return a == confirmedGateway(wifi, services: services)
}

struct F40Network {
  let names: Set<String>
  let wireless: Set<String>
  let usbIDs: [String: String]
  let services: [ObjectMap]
  let route: String

  func resolve(pair: HotspotPair?) -> F40Link? {
    guard names.contains(route), names.count <= 2,
      wireless.isSubset(of: names), wireless.count <= 1, usbIDs.count <= 1,
      Set(usbIDs.keys).isDisjoint(with: wireless), names == wireless.union(usbIDs.keys)
    else { return nil }
    if let (usb, id) = usbIDs.first, !id.isEmpty {
      if let wifi = wireless.first, !sameManagementGateway(usb: usb, wifi: wifi, services: services) {
        return nil
      }
      let gateway = confirmedGateway(usb, services: services)
      if let pair, pair.deviceID == id, let gateway, pair.gatewayID != gateway { return nil }
      return F40Link(usb: usb, wifi: wireless.first, route: route, deviceID: id, gatewayID: gateway)
    }
    guard names.count == 1, wireless.contains(route), let pair, !pair.deviceID.isEmpty,
      let gateway = confirmedGateway(route, services: services), pair.gatewayID == gateway
    else { return nil }
    return F40Link(usb: nil, wifi: route, route: route, deviceID: pair.deviceID, gatewayID: gateway)
  }

  static func localAddresses() -> [String: Set<UInt32>] {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let first = head else { return [:] }
    defer { freeifaddrs(first) }
    var result = [String: Set<UInt32>]()
    var cursor = head
    while let next = cursor {
      let adapter = next.pointee
      cursor = adapter.ifa_next
      guard let address = adapter.ifa_addr, address.pointee.sa_family == AF_INET,
        adapter.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
      let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
        $0.pointee.sin_addr.s_addr
      }
      if UInt32(bigEndian: ip) >> 8 == 0xc0a800 {
        result[String(cString: adapter.ifa_name), default: []].insert(ip)
      }
    }
    return result
  }

  // A UDP connect/getsockname pair asks the kernel which local address it
  // would use for this destination. No packet or credentials are sent.
  static func sourceAddress() -> UInt32? {
    let fd = socket(AF_INET, SOCK_DGRAM, 0)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var dest = sockaddr_in()
    dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    dest.sin_family = sa_family_t(AF_INET)
    dest.sin_port = UInt16(80).bigEndian
    dest.sin_addr.s_addr = inet_addr("192.168.0.1")
    let connected = withUnsafePointer(to: &dest) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard connected == 0 else { return nil }
    var local = sockaddr_in()
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let status = withUnsafeMutablePointer(to: &local) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
    }
    return status == 0 ? local.sin_addr.s_addr : nil
  }

  static func capture() -> F40Network? {
    let ips = localAddresses()
    guard (1...2).contains(ips.count), let source = sourceAddress() else { return nil }
    let matches = ips.filter { $0.value.contains(source) }
    guard matches.count == 1, let route = matches.keys.first,
      let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface],
      let store = SCDynamicStoreCreate(nil, "F40Desk" as CFString, nil, nil),
      let state = SCDynamicStoreCopyMultiple(store, nil,
        ["State:/Network/Service/[^/]+/IPv4"] as CFArray) as? [String: ObjectMap]
    else { return nil }
    var wifi = Set<String>(), ids = [String: String]()
    for iface in interfaces {
      guard let name = SCNetworkInterfaceGetBSDName(iface) as String?, ips[name] != nil else { continue }
      if SCNetworkInterfaceGetInterfaceType(iface) as String? == kSCNetworkInterfaceTypeIEEE80211 as String {
        wifi.insert(name)
      } else if withZTEDevice(name, physical: true, { _ in true }) == true,
        let address = SCNetworkInterfaceGetHardwareAddressString(iface) as String?, !address.isEmpty {
        // Keep the exact pre-2.5 representation for the existing Keychain account.
        ids[name] = fingerprint(address)
      }
    }
    let services = state.values.filter { row in
      guard let name = row["InterfaceName"] as? String, let live = ips[name],
        let addresses = row["Addresses"] as? [String] else { return false }
      return addresses.contains { live.contains(inet_addr($0)) }
    }
    return F40Network(names: Set(ips.keys), wireless: wifi, usbIDs: ids, services: services, route: route)
  }
}
