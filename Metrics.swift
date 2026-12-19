import Foundation

func humanBytes(_ n:Double?) -> String {
    guard let n, n >= 0 else {return "—"}
    if n>=1e9 {return String(format:"%.2f GB",n/1e9)}
    if n>=1e6 {return String(format:"%.1f MB",n/1e6)}
    return String(format:"%.0f KB",n/1000)
}
func throughput(_ n:Double?) -> String {
    guard let n else{return "—"}
    return n>=125000 ? String(format:"%.1f MB/s",n/1e6) : String(format:"%.0f KB/s",n/1000)
}
struct Stats {
    static let query="cmd=network_provider_fullname,network_signalbar,network_type,ppp_status,flux_realtime_rx_thrpt,flux_realtime_tx_thrpt,realtime_rx_thrpt,realtime_tx_thrpt,flux_monthly_rx_bytes,flux_monthly_tx_bytes,monthly_rx_bytes,monthly_tx_bytes,realtime_rx_bytes,realtime_tx_bytes,nr5g_pci,nr5g_action_channel,lte_pci,wan_active_channel,cpu_temperature,sim_slot,station_list&multi_data=1"
    var carrier="—", slot="", pci="—", channel="—", state="—", source=""
    var down:Double?,up:Double?, cumulative:Double?, temp:Double?,bars:Int?,peers:Int?
    init(_ obj:ObjectMap=[:]) {
        func num(_ k:String)->Double? {
            guard let v=Double(str(obj[k])), v.isFinite, v>=0, v<1e16 else{return nil};return v
        }
        func field(_ k:String)->String? {
            let s=str(obj[k]).trimmingCharacters(in:.whitespacesAndNewlines)
            return s.isEmpty || s=="--" || s.count>36 ? nil:s
        }
        carrier=field("network_provider_fullname") ?? "—"
        carrier=["CHN-UNICOM":"中国联通","CHN-CT":"中国电信","CMCC":"中国移动"][carrier.uppercased()] ?? carrier
        if let s=field("sim_slot"),s.count<=4 {slot=s}
        pci=field("nr5g_pci") ?? field("lte_pci") ?? "—"
        if pci.lowercased().contains(where:{"abcdef".contains($0)}), let code=Int(pci,radix:16), (0...1007).contains(code) {pci=String(code)}
        channel=field("nr5g_action_channel") ?? field("wan_active_channel") ?? "—"
        if let t=num("cpu_temperature"), (1...115).contains(t){temp=t}
        if let b=num("network_signalbar"), b<=5 {bars=Int(b)}
        switch field("ppp_status")?.lowercased() {
        case "ppp_connected","connected","ipv4_connected","ipv6_connected","ipv4_ipv6_connected":state="已连接"
        case "ppp_disconnected","disconnected":state="未连接"
        default:state=field("ppp_status") ?? "—"
        }
        down=num("flux_realtime_rx_thrpt") ?? num("realtime_rx_thrpt")
        up=num("flux_realtime_tx_thrpt") ?? num("realtime_tx_thrpt")
        for prefix in ["flux_monthly","monthly","realtime"] {
            if let a=num(prefix+"_rx_bytes"),let b=num(prefix+"_tx_bytes") {source=prefix;cumulative=a+b;break}
        }
        if let list=obj["station_list"] as? [Any] {peers=list.count}
    }
}
struct Sample {
    var date:Date, reading:Reading, flow:Stats
}
struct UsageBook:Codable {
    var daily:[String:Double]=[:]
    var previous:Double?
    var stamp:Date?
    var source=""
    var budget:Double=0, adjustment:Double=0
    var calibrationMonth="", warned=""
    static func day(_ date:Date)->String {
        let f=Calendar(identifier:.gregorian).dateComponents([.year,.month,.day],from:date)
        return String(format:"%04d-%02d-%02d",f.year!,f.month!,f.day!)
    }
    static func month(_ date:Date)->String {String(day(date).prefix(7))}
    mutating func record(_ stats:Stats,now:Date) {
        guard let raw=stats.cumulative else{return}
        let day=Self.day(now), month=Self.month(now)
        let key=stats.source+":"+stats.slot
        var delta=0.0
        if source==key,let prev=previous,let last=stamp, now>=last {
            if raw>=prev {delta=raw-prev}
            else if Self.day(last)==day || (Self.month(last) != month && stats.source != "realtime") {
                delta=raw
            }
        } else if previous==nil && stats.source != "realtime" {
            adjustment=raw;calibrationMonth=month
        }
        if calibrationMonth != month { adjustment=0;calibrationMonth=month }
        daily[day,default:0]+=delta
        if daily.count>70 {for k in daily.keys.sorted().dropLast(70){daily.removeValue(forKey:k)}}
        previous=raw;source=key;stamp=now
    }
    func tracked(_ date:Date)->Double {
        let month=Self.month(date)
        return daily.filter{$0.key.hasPrefix(month)}.values.reduce(0,+)
    }
    func total(_ date:Date)->Double {
        max(0,tracked(date)+(calibrationMonth==Self.month(date) ? adjustment:0))
    }
    mutating func calibrate(_ value:Double, now:Date) {
        calibrationMonth=Self.month(now); adjustment=value-tracked(now);warned=""
    }
    mutating func alert(_ now:Date)->Int? {
        guard budget>0 else{return nil}
        let pct=total(now)/(budget*1e9)
        let stage=pct>=1 ? 100:(pct>=0.8 ? 80:0)
        let key=Self.month(now)+"-"+String(stage)
        guard stage>0, warned != key else{return nil}
        warned=key;return stage
    }
}
extension Letter {
    var code:String? {
        let pattern = #"(?i)(?:验证码|校验码|动态码|动态密码|一次性密码|verification code|security code|\bOTP\b|\bcode\b)[^\d]{0,18}(?<!\d)([0-9]{4,8})(?!\d)|(?<!\d)([0-9]{4,8})(?!\d)[^\d]{0,24}(?:验证码|校验码|动态码|verification code|security code|\bOTP\b|\bcode\b)"#
        guard let re=try? NSRegularExpression(pattern:pattern),
              let match=re.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else{return nil}
        for n in [1,2] {
            if let r=Range(match.range(at:n),in:text) {return String(text[r])}
        }
        return nil
    }
}

struct FailoverRules {
    var bad=0,good=0
    var switched=false
    mutating func check(wifi:Bool,cellular:Bool)->Bool? {
        if wifi {good+=1;bad=0} else {bad+=1;good=0}
        if !switched && bad>=3 && cellular {return true}
        if switched && good>=3 {return false}
        return nil
    }
    mutating func changed(to cell:Bool){switched=cell;bad=0;good=0}
}
struct ServicePair {
    let wifi:String,cell:String
    func updated(_ list:[String],preferCell:Bool)->[String]?{
        guard Set(list).count==list.count, wifi != cell,
              let wi=list.firstIndex(of:wifi),let ci=list.firstIndex(of:cell) else{return nil}
        if (ci<wi)==preferCell{return list}
        var result=list
        result.remove(at:ci)
        let pos=result.firstIndex(of:wifi)!
        result.insert(cell,at:preferCell ? pos:pos+1)
        return result
    }
}
