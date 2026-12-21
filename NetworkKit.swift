import Foundation
import Network
import SystemConfiguration
import Security
import Foundation
import SwiftUI

// Each measurement uses a fresh, interface-scoped TLS connection. No default-path fallback.
final class LinkRequest: @unchecked Sendable {
    let q=DispatchQueue(label:"local.f40desk.test")
    var connection:NWConnection?
    var started=0.0, first=0.0, total=0
    var header=Data(), statusOK=false
    var callback:((Double?)->Void)?
    let name:String, kind:Int
    var now:Double{ProcessInfo.processInfo.systemUptime}
    init(_ name:String,kind:Int){self.name=name;self.kind=kind}
    func finish(_ n:Double?){
        let cb=callback;callback=nil;connection?.stateUpdateHandler=nil;connection?.cancel();connection=nil;cb?(n)
    }
    static func ip(_ name:String)->String? {
        var a:UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&a)==0,let head=a else{return nil}
        defer{freeifaddrs(head)}
        while let p=a {
            a=p.pointee.ifa_next
            if String(cString:p.pointee.ifa_name)==name, let addr=p.pointee.ifa_addr,addr.pointee.sa_family==AF_INET {
                var v=addr.withMemoryRebound(to:sockaddr_in.self,capacity:1){$0.pointee.sin_addr}
                var b=[CChar](repeating:0,count:Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET,&v,&b,socklen_t(b.count)) != nil{return String(cString:b)}
            }
        }
        return nil
    }
    func run(_ iface:NWInterface) async -> Double? {
        guard iface.name==name, let ip=Self.ip(name),let address=IPv4Address(ip) else{return nil}
        let host=kind==0 ? "www.apple.com":"speed.cloudflare.com"
        let url=kind==0 ? "/library/test/success.html" : "/__down?bytes="+(kind==2 ? "4000000":"128")
        return await withCheckedContinuation { cont in
            q.async { [self] in
                callback={cont.resume(returning:$0)}
                let tls=NWProtocolTLS.Options()
                if kind==3 {sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions,"dns.alidns.com")}
                let params=NWParameters(tls:tls,tcp:NWProtocolTCP.Options())
                params.requiredInterface=iface
                params.requiredLocalEndpoint = .hostPort(host:.ipv4(address),port:.any)
                let c=NWConnection(host:NWEndpoint.Host(kind==3 ? "223.5.5.5":host),port:443,using:params)
                connection=c;started=now
                q.asyncAfter(deadline:.now()+(kind==2 ? 20:6)){[weak self] in self?.finish(nil)}
                c.stateUpdateHandler={ [self] state in
                    switch state {
                    case .ready:
                        guard let path=c.currentPath, path.usesInterfaceType(iface.type),
                              path.availableInterfaces.contains(where:{$0.name==self.name}),
                              case let .hostPort(local,_)?=path.localEndpoint,
                              String(describing:local).split(separator:"%").first.map(String.init)==ip else {finish(nil);return}
                        if kind==3 {finish((now-started)*1000);return}
                        let request="GET \(url) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nAccept-Encoding: identity\r\nCache-Control: no-cache\r\n\r\n"
                        c.send(content:Data(request.utf8),completion:.contentProcessed{[self] err in
                            if err != nil {finish(nil)}else{receive()}
                        })
                    case .failed,.cancelled: finish(nil)
                    default:break
                    }
                }
                c.start(queue:q)
            }
        }
    }
    func receive(){
        connection?.receive(minimumIncompleteLength:1,maximumLength:65536){[self] data,_,done,err in
            guard callback != nil else{return}
            if let data {
                if !statusOK {
                    header.append(data)
                    if let sep=header.range(of:Data("\r\n\r\n".utf8)) {
                        let firstLine=String(decoding:header.prefix(64),as:UTF8.self)
                        guard firstLine.hasPrefix("HTTP/1.1 200 ") || firstLine.hasPrefix("HTTP/1.0 200 ") else {finish(nil);return}
                        statusOK=true;first=now;total=header.count-sep.upperBound
                        if kind != 2 {finish((now-started)*1000);return}
                    }else if header.count>32768 {finish(nil);return}
                }else {total+=data.count}
            }
            if total>=4_000_000,kind==2 {
                finish(32.0/max(now-first,0.001));return
            }
            if done || err != nil {finish(nil);return}
            receive()
        }
    }
}
struct ServicePlan:Codable {
    var original:[String],applied:[String],location:String
}
enum Priority {
    static let saved="F40.savedOrder"
    static var restore:ServicePlan? {
        guard let data=UserDefaults.standard.data(forKey:saved) else{return nil}
        return try? JSONDecoder().decode(ServicePlan.self,from:data)
    }
    static func services(_ set:SCNetworkSet,_ name:String)->(ServicePair,String)?{
        guard let list=SCNetworkSetCopyServices(set) as? [SCNetworkService] else{return nil}
        var wifi="",cell="",wifiName=""
        for service in list where SCNetworkServiceGetEnabled(service) {
            guard let iface=SCNetworkServiceGetInterface(service),let dev=SCNetworkInterfaceGetBSDName(iface) as String?,
                  let id=SCNetworkServiceGetServiceID(service) as String? else{continue}
            if dev==name {cell=id}
            if SCNetworkInterfaceGetInterfaceType(iface) as String? == kSCNetworkInterfaceTypeIEEE80211 as String {wifi=id;wifiName=dev}
        }
        if cell.isEmpty || wifi.isEmpty || cell == wifi {return nil}
        return (ServicePair(wifi:wifi,cell:cell),wifiName)
    }
    static func inspect(_ name:String)->(String,Bool)?{
        guard let prefs=SCPreferencesCreate(nil,"F40Desk" as CFString,nil),let set=SCNetworkSetCopyCurrent(prefs),
              let (pair,dev)=services(set,name),let order=SCNetworkSetGetServiceOrder(set) as? [String],
              let i=order.firstIndex(of:pair.wifi),let j=order.firstIndex(of:pair.cell) else{return nil}
        return (dev,j<i)
    }
    static func change(_ name:String, prefer:Bool?) -> (Bool,String) {
        var ref:AuthorizationRef?
        guard AuthorizationCreate(nil,nil,[],&ref)==errAuthorizationSuccess,let ref else{return(false,"无法请求管理员授权")}
        defer{AuthorizationFree(ref,[])}
        guard let p=SCPreferencesCreateWithAuthorization(nil,"F40Desk" as CFString,nil,ref),
              SCPreferencesLock(p,false) else{return(false,"系统未授权或网络设置忙，未改动")}
        defer{SCPreferencesUnlock(p)}
        guard let set=SCNetworkSetCopyCurrent(p),let loc=SCNetworkSetGetSetID(set) as String?,
              let order=SCNetworkSetGetServiceOrder(set) as? [String] else{return(false,"未能读取服务顺序")}
        let old=restore
        if let old,old.location != loc || (old.applied != order && old.original != order) {
            return(false,"网络位置或顺序已由外部修改，已停止以免覆盖")
        }
        let target:[String]
        if let prefer {
            guard zteInterface()==name,let (pair,_)=services(set,name),
                  let list=pair.updated(order,preferCell:prefer) else{return(false,"找不到当前 Wi-Fi 和 F40 服务")}
            target=list
        }else{
            guard let old else{return(false,"没有待还原的记录")}
            target=old.original
        }
        let defaults=UserDefaults.standard
        if order==target {
            if old?.original==target {defaults.removeObject(forKey:saved)}
            return(true,"当前顺序已符合选择")
        }
        let plan=ServicePlan(original:old?.original ?? order,applied:target,location:loc)
        guard let encoded=try? JSONEncoder().encode(plan),SCNetworkSetSetServiceOrder(set,target as CFArray) else{return(false,"无法设置顺序")}
        defaults.set(encoded,forKey:saved)
        guard SCPreferencesCommitChanges(p) else {
            if let old {defaults.set(try? JSONEncoder().encode(old),forKey:saved)}else{defaults.removeObject(forKey:saved)}
            return(false,"提交失败，原顺序未改动")
        }
        guard SCPreferencesApplyChanges(p) else {
            return(false,"已保存但未确认生效，请检查系统设置或还原")
        }
        if target==plan.original {defaults.removeObject(forKey:saved)}
        return(true,"已应用网络服务顺序")
    }
}

@MainActor final class NetworkLab:ObservableObject {
    @Published var label="读取中"; @Published var transfer="尚未测速"; @Published var outcome="尚未探测"
    @Published var note=""; @Published var running=false; @Published var auto=false; @Published var cellFirst=false
    @Published var timeline:[String]=[]
    @Published var hasBackup=Priority.restore != nil
    var iface:[String:NWInterface]=[:], monitors:[NWPathMonitor]=[]
    var wifi="",cell="",session=0
    var rules=FailoverRules()
    var next=Date.distantPast
    var armed=false
    func systemOnline() async ->Bool {
        let cfg=URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest=5;cfg.timeoutIntervalForResource=7
        cfg.urlCache=nil;cfg.httpCookieStorage=nil
        let client=URLSession(configuration:cfg)
        defer{client.invalidateAndCancel()}
        guard let url=URL(string:"https://www.apple.com/library/test/success.html"),
              let (data,res)=try? await client.data(from:url),let http=res as? HTTPURLResponse,http.statusCode==200 else{return false}
        return String(decoding:data.prefix(2048),as:UTF8.self).lowercased().contains("success")
    }
    init(){
        for type:NWInterface.InterfaceType in [.wifi,.wiredEthernet] {
            let m=NWPathMonitor(requiredInterfaceType:type)
            m.pathUpdateHandler={ [weak self] path in
                let items=path.availableInterfaces.filter{$0.type==type}
                Task { @MainActor in
                    guard let self else{return}
                    self.iface=self.iface.filter{$0.value.type != type}
                    for item in items {self.iface[item.name]=item}
                }
            }
            m.start(queue:DispatchQueue(label:"local.f40desk.path"));monitors.append(m)
        }
    }
    func inspect(_ dev:String){
        if cell != dev {
            if auto {stopAuto()}
            cell=dev;session+=1;transfer="尚未测速";outcome="尚未探测"
        }
        guard !dev.isEmpty else {wifi="";cellFirst=false;label="未连接 USB";return}
        if let (w,f)=Priority.inspect(dev) {
            wifi=w;cellFirst=f;label=f ? "F40 优先":"Wi-Fi 优先"
        }else{wifi="";label="服务顺序未知"}
    }
    func log(_ s:String){
        note=s;timeline.insert(Date().formatted(date:.omitted,time:.standard)+"  "+s,at:0)
        timeline=Array(timeline.prefix(12))
    }
    func probe(_ dev:String,_ kind:Int)async->Double? {
        guard let i=iface[dev],!dev.isEmpty,dev==wifi || zteInterface()==dev else{return nil}
        return await LinkRequest(dev,kind:kind).run(i)
    }
    func live(_ dev:String)async->Double? {
        if let t=await probe(dev,3){return t}
        if let t=await probe(dev,0){return t}
        return await probe(dev,1)
    }
    func timed(_ dev:String)async->String? {
        if let n=await probe(dev,3){return "TLS "+fmt(n)+" ms"}
        if let n=await probe(dev,0){return "Apple "+fmt(n)+" ms"}
        if let n=await probe(dev,1){return "Cloudflare "+fmt(n)+" ms"}
        return nil
    }
    func measure(speed:Bool) {
        guard !running,!cell.isEmpty else{return}
        running=true;let id=session
        Task {
            defer{running=false}
            if speed {
                transfer="测试中…"
                let mb=await probe(cell,2)
                guard session==id else{return}
                transfer=mb.map{String(format:"%.1f Mbps · 4 MB 单连接",$0)} ?? "未能验证 F40 测速路径或服务器响应"
            }else{
                outcome="正在分别检查两条链路…"
                async let aRun=timed(wifi)
                async let bRun=timed(cell)
                let (a,b)=await (aRun,bRun)
                var sys=""
                if a==nil {sys=await systemOnline() ? " · 系统可达":" · 系统未确认"}
                guard session==id else{return}
                outcome="Wi-Fi "+(a ?? "未确认")+"   ·   F40 "+(b ?? "未确认")+sys
            }
        }
    }
    func apply(_ prefer:Bool?) {
        let r=Priority.change(cell,prefer:prefer)
        hasBackup=Priority.restore != nil
        inspect(cell);log(r.1+" · "+label)
    }
    func toggleAuto() {
        if auto {stopAuto();return}
        guard !cellFirst,!hasBackup,!wifi.isEmpty,!cell.isEmpty else{log("请先还原并设为 Wi-Fi 优先");return}
        rules=FailoverRules();armed=false;session+=1;auto=true;next = .distantPast
        log("已启动本次会话的断网保护")
    }
    func stopAuto(){
        guard auto else{return}
        auto=false;session+=1
        if rules.switched {apply(nil)}else{log("断网保护已关闭")}
        rules=FailoverRules()
    }
    func tick(){
        guard auto,!running,Date()>=next else{return}
        let id=session;running=true
        Task {
            defer{running=false;next=Date().addingTimeInterval(30)}
            guard let (w,c)=Priority.inspect(cell),w==wifi,c==rules.switched else{
                auto=false;log("服务顺序变化，已暂停保护");return
            }
            let ok=await live(wifi) != nil
            guard auto,id==session else{return}
            if !armed {
                guard ok else {auto=false;log("无法验证 Wi-Fi 基线，保护已停止，未切网");return}
                armed=true
            }
            var usable=false
            if !ok && !rules.switched && rules.bad>=2 {
                if await systemOnline(){
                    guard id==session else{return}
                    rules.bad=0;log("系统联网正常，忽略接口超时");return
                }
                usable=await live(cell) != nil
            }
            guard auto,id==session else{return}
            if let desired=rules.check(wifi:ok,cellular:usable){
                let result=Priority.change(cell,prefer:desired ? true:nil)
                hasBackup=Priority.restore != nil
                inspect(cell)
                guard result.0,cellFirst==desired else {auto=false;log(result.1+"，保护已暂停");return}
                rules.changed(to:desired);log("自动调整 · "+label)
            }else{note=ok ? "Wi-Fi 探测成功 · 连续 \(rules.good) 次":"Wi-Fi 未通过 · 连续 \(rules.bad) 次"}
        }
    }
}
