import SwiftUI
import WebKit
import UserNotifications

let baseURL=URL(string:"http://192.168.0.1/index.html")!
@MainActor final class Desk:NSObject,ObservableObject,WKNavigationDelegate,UNUserNotificationCenterDelegate {
    private(set) var web:WKWebView
    @Published private(set) var link: F40Link?
    @Published var pairedDeviceID = HotspotPair.load()?.deviceID
    var device: String { link?.interface ?? "" }
    var connectionName: String { link?.label ?? "F40" }
    var wifiOnly: Bool { link?.wirelessOnly == true }
    var paired: Bool { link != nil && pairedDeviceID == link?.deviceID }
    var currentDeviceID: String? {
        guard !paused, let link, link.sameSession(as: F40Link.current()) else { return nil }
        return link.deviceID
    }
    var waitingText: String {
        if paused { return "轮询已停止，可重新连接。" }
        return pairedDeviceID == nil
          ? "请用 USB 连接 F40，登录并记住这台设备后即可通过 Wi-Fi 自动连接。"
          : "正在等待已配对的 F40。请连接它的 Wi-Fi 或接入 USB。"
    }
    private var pageRetries = 0
    private var retryAfter = Date.distantPast
    @Published var hotspot:Hotspot?
    @Published var pendingMode:Hotspot?
    @Published var changing=false
    @Published var hotspotNote=""
    let lab=NetworkLab()
    @Published var flow=Stats()
    @Published var history:[Sample]=[]
    @Published var signalMetric=0
    @Published var selectedSIM=""
    @Published var book=UserDefaults.standard.data(forKey:"F40.usage").flatMap{try? JSONDecoder().decode(UsageBook.self,from:$0)} ?? UsageBook()
    @Published var calibration=""
    @Published var limitInput=""
    @Published var budgetStatus=""
    @Published var keyInput=""
    @Published var keyNote=""
    @Published var remembered=UserDefaults.standard.string(forKey:"F40.trusted") != nil
    @Published var compact=UserDefaults.standard.bool(forKey:"F40.compact") {didSet{UserDefaults.standard.set(compact,forKey:"F40.compact")}}
    @Published var search=""
    @Published var onlyNew=false
    @Published var copied=false
    @Published var confirmAction=""
    @Published var selection=0 {didSet{if selection != 1 {show=false;search=""};if selection != 5 {keyInput=""}}}
    @Published var loginScreen = LoginScreen.checking
    @Published var loginNotice = ""
    var loginDevice: String?
    var enrollment: LoginEnrollment?
    var restoringDevice: String?
    var sessionConfirmed=false
    var readingKeychain=false
    @Published var loginProgress="正在核对 F40 和登录页…"
    var loginDeadline = Date.distantPast
    var triedLogin=false
    var persistedAt=Date.distantPast
    var lastInspect=Date.distantPast
    var endObserver:NSObjectProtocol?
    var slotPending=false
    @Published var logged=false
    @Published var status="等待 F40"
    @Published var sms="登录后检查收件箱"
    @Published var inbox=Inbox()
    @Published var relayConfig=UserDefaults.standard.data(forKey:"F40.relay").flatMap{try? JSONDecoder().decode(RelayPreference.self,from:$0)}
    @Published var relayAddress=""
    @Published var relayMode=RelayMode.notice
    @Published var relayPanel=false
    @Published var powerPanel=false
    @Published private(set) var power=PowerWindow()
    private var nextPowerCheck=Date.distantPast, lastUnplugged=Date.distantPast
    @Published var relaySending=false
    @Published var relayTested:String?
    @Published var relayNote=""
    var relayWindow=RelayWindow()
    @Published var show=false
    @Published var admin=true
    @Published var busy=false
    @Published var count=0
    @Published var alerts=false {didSet{UserDefaults.standard.set(alerts,forKey:"F40.alerts")}}
    @Published var latest:Reading?
    @Published var sets=[[Reading](),[Reading]()]
    @Published var run:Int?
    @Published var lastCheck=""
    @Published var paused=false {
        didSet {
            if paused { power.record(nil);nextPowerCheck = .distantPast;enrollment=nil;keyInput="" }
        }
    }
    var tickTimer:Timer?
    var next=Date.distantPast, lastSMS=Date.distantPast
    var generation=0
    var errors=0
    var appObserver:NSObjectProtocol?
    private static func makePortal() -> WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically=false
        return WKWebView(frame:.zero,configuration:config)
    }
    override init(){
        web=Self.makePortal()
        super.init()
        web.navigationDelegate=self
        UNUserNotificationCenter.current().delegate=self
        appObserver=NotificationCenter.default.addObserver(forName:NSApplication.didResignActiveNotification,object:nil,queue:.main){ [weak self] _ in
            Task { @MainActor in self?.show=false;self?.search="" }
        }
        limitInput=String(book.budget)
        alerts=UserDefaults.standard.bool(forKey:"F40.alerts")
        endObserver=NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main){ [weak self] _ in
            MainActor.assumeIsolated { self?.cleanup() }
        }
        tickTimer=Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in Task { @MainActor in self?.tick() } }
        tick()
    }
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        guard let u=action.request.url else {decisionHandler(.cancel);return}
        decisionHandler((u.scheme=="http" && u.host=="192.168.0.1" && (u.port ?? 80)==80 && u.user==nil && u.password==nil && webView === web && currentDeviceID != nil) || u.absoluteString=="about:blank" ? .allow:.cancel)
    }
    func reset(handoff:Bool=false){
        clearLogin()
        busy=false
        lab.stopAuto();flow=Stats();selectedSIM="";history=[];search="";keyInput="";confirmAction="";slotPending=false
        hotspot=nil;pendingMode=nil;changing=false;hotspotNote=""
        if handoff {relayWindow.beginHandoff()} else {relayWindow=RelayWindow()}
        if relayConfig != nil {relayNote="已暂停，等待登录和首次收件箱刷新。"}
        generation+=1; logged=false;admin=true;show=false;inbox=Inbox();count=0;run=nil;latest=nil
        sms="等待管理页登录";lastCheck="";lastSMS = .distantPast;errors=0;next = .distantPast
    }
    func connect(){
        switchLink(to: F40Link.current(), automatic:false)
    }
    private func switchLink(to path:F40Link?, automatic:Bool){
        let old = link
        // Each new portal may check device status. The persistent recovery
        // record limits actual password submissions across portals and launches.
        triedLogin=false
        let keepWindow = automatic && relayConfig != nil
            && (old == nil || old?.deviceID == relayConfig?.deviceID)
            && (path == nil || path?.deviceID == relayConfig?.deviceID)
        reset(handoff:keepWindow)
        if old != nil {
            // Discard the entire ephemeral WebKit session. An asynchronous cookie
            // purge of a reused store could erase the next connection's login.
            web.navigationDelegate=nil
            web.stopLoading()
            web.loadHTMLString("",baseURL:nil)
            web=Self.makePortal()
            web.navigationDelegate=self
        }
        link=path
        pageRetries=0
        retryAfter = .distantPast
        if path?.usb == nil {checkPower("")}
        if let old,old.deviceID != path?.deviceID {sets=[[],[]]}
        guard let path else {
            status="等待 F40 连接"
            lab.inspect("")
            return
        }
        lab.inspect(path.usb ?? "")
        lastInspect=Date()
        loadPortal()
    }
    private func loadPortal(){
        guard currentDeviceID != nil else {return}
        status = pageRetries == 0 ? "正在通过 "+connectionName+" 连接中兴管理页" : "等待 F40 启动，正在重新连接…"
        loginDeadline=Date().addingTimeInterval(pageRetries == 0 ? 12 : min(30,12+Double(pageRetries)*3))
        web.load(URLRequest(url:baseURL,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:8))
    }
    func retryUnloadedPage() -> Bool {
        // Only retry opening a page that never became usable. Never replay a login.
        guard loginScreen == .checking, !triedLogin, !logged, !device.isEmpty,
              (web.url?.fragment ?? "").isEmpty || !ManagementLogin.isPortal(web.url) else{return false}
        pageRetries+=1
        loadPortal()
        return true
    }
    func retryInterruptedLogin() -> Bool {
        guard let id=restoringDevice, currentDeviceID==id, let link,
              let state=LoginRecovery.load(id), !state.blocked, state.attempts==1
        else {return false}
        switchLink(to:link,automatic:true)
        return true
    }
    func closeSession(){
        paused=true
        switchLink(to:nil,automatic:false)
        status="已停止读取"
    }
    private func checkPower(_ path:String) {
        let now=Date()
        if path.isEmpty {
            if power.latest != nil {power.record(nil)}
            lastUnplugged=now;nextPowerCheck = .distantPast
            return
        }
        guard now>=nextPowerCheck || path != device else{return}
        nextPowerCheck=now.addingTimeInterval(5)
        let reading=PortPower.read(path).flatMap { $0.date >= lastUnplugged ? $0 : nil }
        if reading != power.latest {power.record(reading)}
    }
    func tick(){
        if paused {lab.stopAuto();return}
        let observed=F40Link.current()
        checkPower(observed?.usb ?? "")
        if let observed, observed.sameSession(as:link) {
            if observed != link {link=observed}
        } else if observed != nil || link != nil {
            switchLink(to:observed,automatic:true)
            return
        }
        guard let link else {return}
        if Date().timeIntervalSince(lastInspect)>12 {lab.inspect(link.usb ?? "");lastInspect=Date()}
        let beforeTimeout=generation
        checkLoginTimeout()
        guard generation==beforeTimeout else{return}
        if logged && !wifiOnly {lab.tick()}
        guard !device.isEmpty,!changing,!busy,Date()>=next else{return}
        if web.isLoading || web.url?.host != baseURL.host {return}
        let route=web.url?.fragment ?? ""
        guard !route.isEmpty, route != "login", !route.contains("wizard") else {
            if logged {
                let recover = !admin && (sessionConfirmed || restoringDevice != nil || !lastCheck.isEmpty)
                reset(handoff:recover)
                if recover {
                    triedLogin=false
                    next=max(Date(),retryAfter)
                    if next>Date() {loginProgress="管理页会话已结束，稍后自动重新连接…"}
                    retryAfter=next.addingTimeInterval(60)
                    loginDeadline=next.addingTimeInterval(15)
                }
                status="管理页会话已结束"
            }
            if route=="login",Date()>=next {tryLogin()}
            return
        }
        if !logged {
            keyInput="";keyNote="";logged=true;triedLogin=true;admin=false;status="正在读取设备状态";busy=true
            let id=generation
            Task {
                try? await Task.sleep(nanoseconds:480_000_000)
                guard generation==id else{return}
                if restoringDevice != nil {
                    let authenticated=await get("cmd=loginfo&multi_data=1")
                    guard generation==id else{return}
                    if authenticated?["loginfo"] as? String=="ok" {confirmRestoration()}
                }
                await captureSlot(id)
                guard generation==id else{return}
                busy=false
                checkHotspot()
            }
            return
        }
        busy=true
        let gen=generation
        Task {
            await refresh(gen)
            guard generation==gen else{return}
            busy=false
            next=Date().addingTimeInterval(run != nil ? 2 : (errors>0 ? 15 : 3))
        }
    }
    func get(_ query:String) async ->ObjectMap? {
        let preflight = query == LoginAllowance.query
        guard !paused, currentDeviceID != nil, ManagementLogin.isPortal(web.url),
              preflight ? (!logged && ManagementLogin.isLogin(web.url, title:web.title)) : logged
        else {return nil}
        let js="""
        if(location.origin!=='http://192.168.0.1' || location.pathname!=='/index.html' ||
           (location.hash==='#login')!==preflight)return null;
        const c=new AbortController(),t=setTimeout(()=>c.abort(),5000);
        try{
          const r=await fetch('/goform/goform_get_cmd_process?isTest=false&'+query,
            {method:'GET',credentials:'same-origin',cache:'no-store',redirect:'error',signal:c.signal,headers:{'X-Requested-With':'XMLHttpRequest'}});
          if(!r.ok)return null;
          const s=await r.text();
          if(s.length>2500000)return null;
          return JSON.parse(s);
        }catch(e){return null}finally{clearTimeout(t)}
        """
        let obj:Any? = await withCheckedContinuation { continuation in
            web.callAsyncJavaScript(js,arguments:["query":query,"preflight":preflight],in:nil,in:.defaultClient) { result in continuation.resume(returning:try? result.get()) }
        }
        return obj as? ObjectMap
    }
    func refresh(_ gen:Int) async {
        let state=await get("cmd=network_type,ppp_status,wan_active_band,nr5g_action_band,Z5g_rsrp,Z5g_rsrq,Z5g_SINR,lte_rsrp,lte_snr,lte_rsrq,sms_unread_num&multi_data=1")
        guard generation==gen else{return}
        // The SIM and inbox may be available before cellular registration after a reboot.
        let extra=await get(Stats.query)
        guard generation==gen else{return}
        if web.url?.fragment=="home" {await captureSlot(gen)}
        guard generation==gen else{return}
        let value=Stats(extra ?? [:])
        updateFlow(value)
        if let state,Reading(state).rsrp != nil {
            let r=Reading(state)
            await appendSample(r,value)
            guard generation==gen else{return}
            latest=r;status=connectionName+" 已连接 · "+r.band
            if let i=run,r.sinr != nil {
                if let prev=sets[i].last,prev.band != r.band {sets[i]=[]}
                sets[i].append(r)
                if sets[i].count>=12 {run=nil}
            }
        } else {latest=nil;run=nil;status=connectionName+" · 等待蜂窝信号"}
        if Date().timeIntervalSince(lastSMS)<9{return}
        lastSMS=Date()
        var success=[String](),added=0
        var snapshots=[Int:[Letter]]()
        for store in [1,0] {
            let query="cmd=sms_data_total&page=0&data_per_page=100&mem_store=\(store)&tags=10&order_by=order%20by%20id%20desc"
            let obj=await get(query)
            guard generation==gen else{return}
            if let obj,let list=Letter.parse(obj,store:store){
                snapshots[store]=list
                added+=inbox.update(store,list)
                success.append(store==1 ? "设备":"SIM")
            }
        }
        if success.isEmpty {
            errors+=1;sms="未获得短信列表 · 请检查登录或固件支持"
            if errors>=3 {
                // SMS can be unavailable even after the login was confirmed.
                // Keep the authenticated session alive instead of resubmitting.
                let auth=await get("cmd=loginfo&multi_data=1")
                guard generation==gen else{return}
                if auth?["loginfo"] as? String=="ok" {
                    confirmRestoration()
                    status="已登录，等待设备收件箱恢复"
                    return
                }
                if !admin, sessionConfirmed || restoringDevice != nil || !lastCheck.isEmpty,
                   Date() >= retryAfter, let link, currentDeviceID != nil {
                    switchLink(to:link,automatic:true)
                    retryAfter=Date().addingTimeInterval(60)
                } else {
                    status="等待管理页恢复，可点重新连接"
                    show=false;run=nil
                }
            }
            return
        }
        guard currentDeviceID != nil else{return}
        finishEnrollment()
        errors=0
        lastCheck=Date().formatted(date:.omitted,time:.standard)
        sms=success.joined(separator:" + ")+" · 最近收信 \(inbox.list.count) 条"+(success.count<2 ? "（仅一个存储区可读）":"")
        await processRelay(snapshots)
        guard generation==gen else{return}
        if added>0 {
            count+=added
            if alerts {
                let note=UNMutableNotificationContent()
                note.title="F40 收到新短信";note.body="请在本机收件箱中查看。";note.sound = .default
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"f40.new",content:note,trigger:nil))
            }
        }
    }
    func toggleAlerts(){
        if alerts {alerts=false;return}
        Task {alerts=(try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])) ?? false}
    }
    nonisolated func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification) async ->UNNotificationPresentationOptions { [.banner,.sound] }
    func sample(_ i:Int) {
        if run==i {sets[i]=[];run=nil;return}
        sets[i]=[];run=i;next = .distantPast
    }
    var result:String {
        guard sets.allSatisfy({$0.count==12}),let a=median(sets[0].compactMap(\.sinr)),let b=median(sets[1].compactMap(\.sinr)) else{
            return "先测 A，再将网卡移到另一侧或远离金属遮挡后测 B。每组 12 次，约 30 秒。"
        }
        if sets[0].first?.band != sets[1].first?.band {return "频段发生变化，建议在相同频段下重测。"}
        let d=abs(a-b)
        return d<2 ? "两处 SINR 中位数相差不足 2 dB。建议复测，暂不判断优劣。" : "位置 \(a>b ? "A":"B") 的 SINR 中位数高 \(fmt(d)) dB。建议在这个位置复测。"
    }
}

@MainActor extension Desk {
    var visibleMessages:[Letter] {
        inbox.list.filter { m in
            (!onlyNew || m.unread) && (search.isEmpty || m.text.localizedCaseInsensitiveContains(search) || m.sender.contains(search))
        }
    }
    func copyCode(_ code:String){
        let board=NSPasteboard.general
        board.clearContents()
        board.setString(code,forType:.string)
        board.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
        let stamp=board.changeCount
        copied=true
        Task {try? await Task.sleep(nanoseconds:2_000_000_000);copied=false}
        Task {try? await Task.sleep(nanoseconds:60_000_000_000);if board.changeCount==stamp {board.clearContents()}}
    }
    func persist(){
        if let data=try? JSONEncoder().encode(book) {UserDefaults.standard.set(data,forKey:"F40.usage")}
    }
    func setBudget(){
        guard let n=Double(limitInput), n.isFinite,n>=0,n<=100000 else{budgetStatus="请输入有效的月预算";return}
        if !calibration.isEmpty {
            guard let m=Double(calibration),m.isFinite,m>=0,m<=100000 else{budgetStatus="请检查校准数值";return}
            book.calibrate(m*1e9,now:Date());calibration=""
        }
        book.budget=n;book.warned="";persist();budgetStatus="已保存到本机"
    }
    private func updateFlow(_ value:Stats) {
        if !flow.slot.isEmpty && !value.slot.isEmpty && flow.slot != value.slot {
            relayWindow=RelayWindow()
            inbox=Inbox();count=0;show=false;search="";selectedSIM="卡槽已变更";history=[]
        }
        flow=value
    }
    func appendSample(_ r:Reading,_ value:Stats) async {
        let now=Date()
        history.append(Sample(date:now,reading:r,flow:value))
        if history.count>240 {history.removeFirst(history.count-240)}
        if value.cumulative != nil {
            book.record(value,now:now)
            let level=alerts ? book.alert(now) : nil
            if now.timeIntervalSince(persistedAt)>30 || level != nil {persist();persistedAt=now}
            if let l=level {
                let content=UNMutableNotificationContent()
                content.title="F40 流量提醒";content.body="本机估算用量已达到本月预算的 \(l)%"
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"f40.budget",content:content,trigger:nil))
            }
        }
    }
    var menuTitle:String {
        let tag=count>0 ? " ✉ \(count)":""
        guard let r=latest, !paused else{return "F40"+tag}
        let mode=r.band.contains("RedCap") ? "5G":"4G"
        return mode+(compact ? "":" ↓"+throughput(flow.down))+tag
    }
    var bars:Int {
        if let b=flow.bars{return min(4,b)}
        guard let power=latest?.rsrp else{return 0}
        return power >= -85 ? 4 : (power >= -95 ? 3:(power >= -105 ? 2:1))
    }
    func cleanup(){
        enrollment=nil;keyInput="";lab.stopAuto(); persist()
    }
}
