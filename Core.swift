import Foundation
import Darwin
import IOKit

// Only allow the local web UI when the directly connected subnet belongs
// to a ZTE USB Ethernet interface. Refuse a competing Wi-Fi subnet.
func zteInterface() -> String? {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let start = head else { return nil }
    defer { freeifaddrs(head) }
    var names = Set<String>()
    var it: UnsafeMutablePointer<ifaddrs>? = start
    while let e = it {
        defer { it = e.pointee.ifa_next }
        guard let a = e.pointee.ifa_addr, a.pointee.sa_family == AF_INET,
              e.pointee.ifa_flags & UInt32(IFF_UP) != 0 else { continue }
        let addr = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian:$0.pointee.sin_addr.s_addr) }
        if addr >> 8 == 0xc0a800 { names.insert(String(cString:e.pointee.ifa_name)) }
    }
    guard names.count == 1, let name = names.first,
          let match = IOBSDNameMatching(kIOMainPortDefault, 0, name) else { return nil }
    var obj = IOServiceGetMatchingService(kIOMainPortDefault, match)
    while obj != 0 {
        let vendor = IORegistryEntryCreateCFProperty(obj,"idVendor" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber
        let product = IORegistryEntryCreateCFProperty(obj,"idProduct" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber
        if vendor?.intValue == 0x19d2 && product?.intValue == 0x1405 {
            IOObjectRelease(obj); return name
        }
        var parent:io_registry_entry_t = 0
        IORegistryEntryGetParentEntry(obj,kIOServicePlane,&parent)
        IOObjectRelease(obj); obj = parent
    }
    return nil
}
typealias ObjectMap = [String:Any]
func str(_ val:Any?) -> String {
    if let v = val as? String { return v }
    if let v = val as? NSNumber { return v.stringValue }
    return ""
}
func bodyText(_ raw:String) -> String {
    let s=raw.trimmingCharacters(in:.whitespacesAndNewlines)
    // Preserve short numeric messages before trying the modem's encoded formats.
    if (4...8).contains(s.count), s.utf8.allSatisfy({ (48...57).contains($0) }) { return raw }
    if s.count >= 8 && s.count % 4 == 0 && s.allSatisfy({$0.isHexDigit}) {
        var u:[UInt16] = []
        var i=s.startIndex
        while i < s.endIndex {
            let j=s.index(i,offsetBy:4)
            guard let h=UInt16(s[i..<j],radix:16) else {return raw}
            u.append(h); i=j
        }
        if let t=String(validating:u,as:UTF16.self), !t.contains("\0") {return t}
    }
    if s.count >= 4, let d=Data(base64Encoded:s+String(repeating:"=",count:(4-s.count%4)%4)),
       let txt=String(data:d,encoding:.utf8), !txt.unicodeScalars.contains(where:{$0.value<32 && ![9,10,13].contains($0.value)}) {return txt}
    return raw
}
struct Letter:Identifiable {
    let sender:String, date:String, text:String, unread:Bool, id:String
    // parse() prefixes the device/SIM store. Mirrored records share the remainder.
    var recordKey:String { id.split(separator:"-",maxSplits:1).last.map(String.init) ?? id }
    var stamp:String {
        let parts = date.split(separator:",").map(String.init)
        guard parts.count>=6 else {return date}
        return parts[0...2].joined(separator:"-")+"  "+parts[3...5].joined(separator:":")
    }
    static func parse(_ data:ObjectMap, store:Int)->[Letter]? {
        guard let items=data["messages"] as? [ObjectMap] else {return nil}
        var out:[Letter]=[]
        for row in items {
            let tag=str(row["tag"])
            guard ["0","1"].contains(tag),str(row["received_all_concat_sms"]) != "0" else {continue}
            guard let content=row["content"] as? String else {return nil}
            let number=str(row["number"]), date=str(row["date"]), key=str(row["id"])
            out.append(Letter(sender:number,date:date,text:bodyText(content),unread:tag=="1",id:"\(store)-\(key)-\(date)-\(number)-\(content.hashValue)"))
        }
        return out
    }
}
struct Inbox {
    private var rows:[Int:[Letter]] = [:]
    var snapshots:[Int:[Letter]] {rows}
    var list:[Letter] {
        var seen=Set<String>()
        return (rows[1,default:[]]+rows[0,default:[]]).sorted{$0.date>$1.date}.filter{ seen.insert($0.recordKey).inserted }
    }
    mutating func update(_ store:Int,_ letters:[Letter])->Int {
        // Use the same key for the new-message badge as for the displayed list.
        let initial = rows[store] == nil
        let known = Set(rows.values.joined().map(\.recordKey))
        rows[store] = letters
        return initial ? 0 : Set(letters.map(\.recordKey)).subtracting(known).count
    }
}
struct Reading {
    let band:String
    let rsrp:Double?, sinr:Double?, rsrq:Double?
    init(_ obj:ObjectMap){
        func val(_ key:String,_ range:ClosedRange<Double>)->Double? {
            let raw=str(obj[key]).trimmingCharacters(in:.whitespacesAndNewlines)
            guard let x=Double(raw.prefix(while:{"0123456789.-+".contains($0)})),range.contains(x) else{return nil}
            return x
        }
        let reported=str(obj["wan_active_band"]).uppercased()
        let rawType=str(obj["network_type"]).uppercased()
        let nbText=str(obj["nr5g_action_band"]).uppercased()
        let lteOnly=(reported.contains("LTE") && !nbText.contains("NR")) || (rawType=="LTE" && !nbText.contains("NR"))
        let nr=lteOnly ? nil:val("Z5g_rsrp",-155 ... -30)
        let nb=str(obj["nr5g_action_band"])
        let b=nr != nil && !nb.isEmpty ? nb : str(obj["wan_active_band"])
        let tech=lteOnly ? "4G" : (nr == nil ? str(obj["network_type"]) : "RedCap")
        band=tech+"  "+b
        rsrp=nr ?? val("lte_rsrp",-155 ... -30) ?? val("Z5g_rsrp",-155 ... -30)
        sinr=val(nr == nil ? "lte_snr":"Z5g_SINR",-30 ... 60) ?? val("Z5g_SINR",-30 ... 60)
        rsrq=val(nr == nil ? "lte_rsrq":"Z5g_rsrq",-40 ... 5) ?? val("Z5g_rsrq",-40 ... 5)
    }
}
func median(_ data:[Double])->Double? {
    guard !data.isEmpty else{return nil}
    let d=data.sorted();return (d[(d.count-1)/2]+d[d.count/2])/2
}
func fmt(_ n:Double?) -> String { n.map{String(format:"%.1f",$0)} ?? "—" }
