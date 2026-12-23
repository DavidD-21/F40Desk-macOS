import Foundation
print("Management:", F40Link.current()?.label ?? "offline", "dedicated USB:",zteInterface() ?? "not selected")
let original="你好，测试 🚲"
let b64=Data(original.utf8).base64EncodedString()
precondition(bodyText(b64)==original)
precondition(bodyText("4F60597DD83DDEB2")=="你好🚲")
precondition(bodyText("测试原文")=="测试原文")
var inbox=Inbox()
let m:ObjectMap=["number":"test","date":"26,12,19,10,00,00,+32","tag":"1","content":b64,"id":"42"]
var items=[m]
for tag in ["2","3","4","5"] { var alt=m; alt["tag"]=tag;items.append(alt) }
var alt=m;alt["received_all_concat_sms"]="0";items.append(alt)
let first=Letter.parse(["messages":items],store:1)!
precondition(first.count==1 && first[0].text==original)
precondition(Letter.parse(["error":1],store:1)==nil)
precondition(inbox.update(1, first)==0)
precondition(inbox.update(1, first)==0)
alt=m;alt["id"]="43"
let second=Letter.parse(["messages":[alt,m]],store:1)!
precondition(inbox.update(1,second)==1 && inbox.list.count==2)
precondition(inbox.update(1,second)==0)
precondition(median([2,5,4,9])==4.5)
let r=Reading(["Z5g_rsrp":"-81","Z5g_SINR":"4.5 dB","Z5g_rsrq":"-12"])
precondition(r.rsrp == -81 && r.sinr == 4.5 && r.rsrq == -12)
print("PASS")
var empty=Inbox()
for st in [0,1] {
    let blank=Letter.parse(["messages":[ObjectMap]()],store:st)!
    precondition(empty.update(st,blank)==0)
}
precondition(empty.update(1,first)==1)
var read=m; read["tag"]="0"
precondition(empty.update(1,Letter.parse(["messages":[read]],store:1)!)==0)
precondition(empty.list.first?.unread==false)
precondition(Letter.parse(["messages":"invalid"],store:0)==nil)
precondition(median([])==nil)
let bad=Reading(["Z5g_rsrp":"0","lte_rsrp":"--","lte_snr":"255"])
precondition(bad.rsrp==nil && bad.sinr==nil)
print("Inbox & signal regression checks passed")
let now=Date(timeIntervalSince1970:1788000000)
func stat(_ n:Int)->Stats { Stats(["monthly_rx_bytes":String(n),"monthly_tx_bytes":"0"]) }
var book=UsageBook()
book.record(stat(300),now:now);book.record(stat(400),now:now)
precondition(book.total(now)==400 && book.tracked(now)==100)
book.record(stat(13),now:now)
precondition(book.total(now)==413)
book.calibrate(800_000_000,now:now);book.budget=1
precondition(book.alert(now)==80 && book.alert(now)==nil)
book.record(stat(300_000_013),now:now)
precondition(book.alert(now)==100)
let later=now.addingTimeInterval(32*86400)
book.record(stat(50),now:later);precondition(book.total(later)==50)
let pair=ServicePair(wifi:"W",cell:"F")
precondition(pair.updated(["B","W","I","F","V"],preferCell:true)==["B","F","W","I","V"])
precondition(pair.updated(["F","A","W","V"],preferCell:false)==["A","W","F","V"])
precondition(pair.updated(["B","W"],preferCell:false)==nil)
var rules=FailoverRules()
for _ in 0..<3 {precondition(rules.check(wifi:false,cellular:false)==nil)}
precondition(rules.check(wifi:false,cellular:true)==true); rules.changed(to:true)
precondition(rules.check(wifi:true,cellular:true)==nil)
precondition(rules.check(wifi:true,cellular:true)==nil)
precondition(rules.check(wifi:true,cellular:true)==false)
func matchCode(_ t:String)->String? {Letter(sender:"",date:"",text:t,unread:false,id:"").code}
precondition(matchCode("您的验证码是 012345，五分钟有效")=="012345")
precondition(matchCode("123456 is your verification code")=="123456")
precondition(matchCode("本月剩余流量 123456 MB")==nil)
print("PASS ledger, limits, OTP, service order, failover")
let temp=Stats(["network_provider_fullname":"中国联通","flux_realtime_rx_thrpt":"1250000","flux_realtime_tx_thrpt":125000,"network_signalbar":"4","station_list":[],"cpu_temperature":"0","nr5g_pci":"0","ppp_status":"ppp_connected","flux_monthly_rx_bytes":"950000000","flux_monthly_tx_bytes":"50000000"])
precondition(temp.carrier=="中国联通" && temp.state=="已连接" && temp.bars==4)
precondition(temp.peers==0 && temp.temp==nil && temp.pci=="0" && temp.cumulative==1e9)
precondition(Stats(["monthly_rx_bytes":0]).cumulative==nil)
precondition(Stats(["monthly_rx_bytes":"NaN","monthly_tx_bytes":"0"]).cumulative==nil)
var counter=UsageBook()
counter.record(Stats(["realtime_rx_bytes":2000,"realtime_tx_bytes":1000]),now:now)
precondition(counter.total(now)==0)
counter.record(Stats(["realtime_rx_bytes":2500,"realtime_tx_bytes":1000]),now:now)
let copy=try JSONDecoder().decode(UsageBook.self,from:JSONEncoder().encode(counter))
precondition(copy.total(now)==500)
var alternating=FailoverRules()
for ok in [false,false,true,false,true,false,false] {precondition(alternating.check(wifi:ok,cellular:true)==nil)}
precondition(alternating.check(wifi:false,cellular:true)==true)
let cases=[["B","W","I","F","S","T"],["F","B","W"],["W","F"]]
for order in cases {
    for cell in [true,false] {
        let newOrder=pair.updated(order,preferCell:cell)!
        precondition(newOrder.filter{$0 != "F"}==order.filter{$0 != "F"})
        precondition((newOrder.firstIndex(of:"F")!<newOrder.firstIndex(of:"W")!)==cell)
        precondition(pair.updated(newOrder,preferCell:cell)==newOrder)
    }
}
print("PASS telemetry, ledger persistence, interrupted failures, service invariants")
let transitional=Reading(["network_type":"RedCap","wan_active_band":"LTE BAND 3","Z5g_rsrp":"-82","lte_rsrp":"-88"])
precondition(transitional.band.contains("4G") && !transitional.band.contains("RedCap") && transitional.rsrp == -88)
precondition(Stats(["nr5g_pci":"ba","network_provider_fullname":"CHN-UNICOM"]).pci=="186")
precondition(Stats(["network_provider_fullname":"CHN-UNICOM"]).carrier=="中国联通")
print("PASS observed LTE transition, carrier, PCI")

// Preserve raw numeric text without breaking encoded messages.
for digits in ["1234", "012345", "12345678"] { precondition(bodyText(digits) == digits) }
precondition(bodyText("003100320033003400350036") == "123456")
for order in [[0,1],[1,0]] {
    var mirrored = Inbox()
    for store in order { precondition(mirrored.update(store, []) == 0) }
    var badge = 0
    for store in order {
        let messages = Letter.parse(["messages":[m]],store:store)!
        badge += mirrored.update(store,messages)
        precondition(mirrored.update(store,messages) == 0)
    }
    precondition(badge == 1 && mirrored.list.count == 1)
    precondition(mirrored.update(order[0],[]) == 0)
    precondition(mirrored.update(order[0],Letter.parse(["messages":[m]],store:order[0])!) == 0)
    precondition(mirrored.update(order[1],Letter.parse(["messages":[m,alt]],store:order[1])!) == 1)
}
print("PASS numeric SMS and mirrored inbox counts")

// In-memory only. No Apple events, SIM or network traffic.
func relayLetter(_ id:String,_ stamp:String,_ message:String="测试来信") -> Letter {
    Letter(sender:"test-sender",date:stamp,text:message,unread:true,id:id)
}
let historical=relayLetter("1-0","26,12,10,09,10,00,+32")
let incoming=relayLetter("1-1","26,12,10,09,10,01,+32","验证码 123456")
let mirror=relayLetter("0-9","2026,12,10,9,10,1,+32","验证码 123456")
var relay=RelayWindow()
precondition(relay.receive([1:[historical],0:[]]).isEmpty)
precondition(relay.receive([1:[historical,incoming],0:[mirror]]).count==1)
precondition(relay.receive([1:[],0:[]]).isEmpty)
precondition(relay.receive([0:[mirror],1:[historical]]).isEmpty)
precondition(relay.receive([0:[relayLetter("0-27","26,12,09,09,10,00")]]).isEmpty)
precondition(relay.receive([0:[relayLetter("0-28","")]]).isEmpty)
var reconnected=RelayWindow()
precondition(reconnected.receive([1:[incoming]]).isEmpty)
precondition(reconnected.receive([0:[historical]]).isEmpty)
precondition(reconnected.receive([1:[relayLetter("1-5","26,12,10,09,10,03")]]).count==1)
precondition(RelayMode.full.message([incoming])!.hasSuffix(incoming.text))
precondition(RelayMode.full.message([incoming])!.contains(incoming.sender))
precondition(!RelayMode.filtered.message([incoming])!.contains("123456"))
precondition(RelayMode.filtered.message([historical])!.contains(historical.text))
precondition(!RelayMode.notice.message([incoming])!.contains(incoming.sender))
precondition(RelayMode.full.message(Array(repeating:incoming,count:9))!.contains("9 条"))
precondition(RelayMode.full.message([])==nil)
for invalid in ["", "+12345678", "a@example.invalid,b@example.invalid","a@b","a@c.invalid\nx", "a@@b.example"] {
    precondition(RelayPreference.email(invalid)==nil)
}
let pref=RelayPreference(destination:"test+me@example.invalid",mode:.full,deviceID:"fixture",slot:"slot:0")
precondition(pref.matches("fixture","slot:0"))
precondition(!pref.matches(nil,"slot:0") && !pref.matches("fixture","slot:1"))
precondition(try! JSONDecoder().decode(RelayPreference.self,from:JSONEncoder().encode(pref))==pref)
print("PASS iMessage relay baselines, duplicates, slot changes, content modes and recipients")

let testedMailbox = "test@example.invalid"
precondition(RelayPreference.testApplies(testedMailbox, to: testedMailbox))
precondition(RelayPreference.testApplies(testedMailbox, to: " " + testedMailbox + " "))
precondition(!RelayPreference.testApplies(testedMailbox, to: "other@example.invalid"))
precondition(!RelayPreference.testApplies(testedMailbox, to: ""))
precondition(!RelayPreference.testApplies(nil, to: ""))
print("PASS relay confirmation remains bound to exactly the tested address")

// Power-bank energy is specified on either the cell side or the 5 V output side.
let bank = PowerBank(capacity: 20000)!
precondition(abs(bank.usableWh - 62.9) < 0.0001)
precondition(abs(bank.hours(watts: 1.5)! - 41.9333333) < 0.0001)
precondition(abs(bank.hours(watts: 2.4, percent: 50)! - 13.1041667) < 0.0001)
precondition(bank.hours(watts: 1, percent: 0) == 0)
precondition(PowerBank(capacity: 12600, ratedAt5V: true, cellVolts: .nan, efficiency: 0)?.usableWh == 63)
for x in [0, -1, Double.nan, .infinity] {
    precondition(PowerBank(capacity: x) == nil && bank.hours(watts: x) == nil)
    precondition(PowerBank(capacity: 20000, efficiency: x) == nil)
}
precondition(PowerBank(capacity: 20000, efficiency: 101) == nil)
precondition(PowerBank(capacity: 20000, cellVolts: 5) == nil)
precondition(bank.hours(watts: 2, percent: 101) == nil)
print("PASS bank capacity, conversion losses, charge and invalid inputs")

var transport: ObjectMap = ["Vendor ID":zteVendor, "Product ID":zteProduct, "Active":true,
                           "ParentBuiltInPortNumber":2, "ParentBuiltInPortTypeDescription":"USB-C"]
precondition(PortPower.directPort { transport[$0] } == 2)
for (key, value) in ["Vendor ID":0x1234,"Product ID":0x9999,"Tunneled":true,
                     "Active":false,"ParentBuiltInPortNumber":0,"ParentBuiltInPortTypeDescription":"USB-A"] as ObjectMap {
    let other = transport.merging([key:value]) { _, new in new }
    precondition(PortPower.directPort { other[$0] } == nil)
}
let output: ObjectMap = ["PortIndex":2, "AdapterVoltage":5210,"Current":232,"Watts":1211,
                         "ConfiguredCurrent":3000, "AccumulatorErrorCount":0,
                         "AccumulatedPower":100_000, "AccumulatorCount":100]
func powerSample(_ seconds: Int, _ changes: ObjectMap = [:], connection: UInt64 = 1,
                 extras: [ObjectMap] = [], age: Double = 0) -> PortPower? {
    let date = now.addingTimeInterval(Double(seconds))
    let row = output.merging(changes) { _, new in new }
    let values: ObjectMap = ["UpdateTime":date.timeIntervalSince1970 - age, "PowerOutDetails":extras + [row]]
    return PortPower(values, port:2, connection:connection, now:date)
}
let startPower = powerSample(0, extras:[["PortIndex":1,"Watts":9000]])!
precondition(startPower.port == 2 && startPower.watts == 1.211 && startPower.volts == 5.21)
precondition(powerSample(0, ["PortIndex":1]) == nil)
precondition(powerSample(0, extras:[output]) == nil)
precondition(powerSample(0, age:121) == nil)
precondition(powerSample(0, ["Watts":5000]) == nil)
precondition(powerSample(0, ["Current":0]) == nil)
precondition(powerSample(0, ["AdapterVoltage":9000]) == nil)
precondition(abs(powerSample(0, ["Watts":NSNull()])!.watts - 1.20872) < 0.00001)
print("PASS direct port matching, competing outputs, timestamps and electrical units")

var window = PowerWindow()
window.record(startPower)
window.record(startPower)
precondition(window.estimateWatts == 1.211 && window.average == nil && window.duration == 0)
let minute = powerSample(60, ["AccumulatedPower":190_000, "AccumulatorCount":160])!
window.record(minute)
precondition(window.average == 1.5 && window.duration == 60)
window.record(powerSample(90, ["AccumulatedPower":250_000, "AccumulatorCount":190]))
precondition(abs(window.average! - 1.66666667) < 0.00001)
window.record(nil)
precondition(window.latest == nil && window.average == nil && window.estimateWatts == window.lastAverage?.watts)
for invalid in [powerSample(120,connection:2), powerSample(120), powerSample(300,["AccumulatedPower":300_000,"AccumulatorCount":220]),
                powerSample(120,["AccumulatedPower":250_000,"AccumulatorCount":220,"AccumulatorErrorCount":1]),
                powerSample(120,["AccumulatedPower":250_000,"AccumulatorCount":160])] {
    window = PowerWindow()
    window.record(minute)
    window.record(invalid)
    precondition(window.average == nil && window.latest != nil)
}
window = PowerWindow()
for k in 0...12 {
    window.record(powerSample(k*60, ["AccumulatedPower":100_000 + k*90_000, "AccumulatorCount":100 + k*60]))
}
precondition(window.duration == 600 && window.average == 1.5)
print("PASS timer duplicates, weighted counter deltas, unplug, reset, gaps and 10-minute window")

// Local login policy, binding and expiry fixtures. No live Keychain or credentials.
let portal = URL(string:"http://192.168.0.1/index.html#login")!
let home = URL(string:"http://192.168.0.1/index.html#home")!
let heading = "RedCap Mobile Hotspot"
precondition(ManagementLogin.isLogin(portal,title:heading))
for path in ["http://192.168.0.10/index.html#login", "http://192.168.0.1:8080/index.html#login",
             "http://other@192.168.0.1/index.html#login","http://192.168.0.1/else#login",
             "http://192.168.0.1/index.html#home"] {
    precondition(!ManagementLogin.isLogin(URL(string:path),title:heading))
}
precondition(!ManagementLogin.isLogin(portal,title:"other brand"))
precondition(ManagementLogin.mayRestore(device:"a",saved:"a",paused:nil,tried:false))
precondition(!ManagementLogin.mayRestore(device:"a",saved:"a",paused:nil,tried:true))
precondition(!ManagementLogin.mayRestore(device:"b",saved:"a",paused:nil,tried:false))
precondition(!ManagementLogin.mayRestore(device:"a",saved:nil,paused:nil,tried:false))
precondition(!ManagementLogin.mayRestore(device:"a",saved:"a",paused:"a",tried:false))
precondition(ManagementLogin.mayRestore(device:"a",saved:"a",paused:"b",tried:false))
let proposal=LoginEnrollment(device:"a",generation:42,password:"offline-only",now:now)
precondition(proposal.verifiedPassword(device:"a",generation:42,url:home,now:now)=="offline-only")
precondition(proposal.verifiedPassword(device:"a",generation:43,url:home,now:now)==nil)
precondition(proposal.verifiedPassword(device:"b",generation:42,url:home,now:now)==nil)
precondition(proposal.verifiedPassword(device:"a",generation:42,url:portal,now:now)==nil)
precondition(proposal.verifiedPassword(device:"a",generation:42,url:home,now:now.addingTimeInterval(30))==nil)
print("PASS local login, portal checks, device binding, single attempt and expiry")
func localIP(_ name:String, _ mac:String="02:00:00:00:00:01") -> ObjectMap {
    ["InterfaceName":name, "ConfirmedInterfaceName":name, "Router":"192.168.0.1",
     "ARPResolvedHardwareAddress":mac, "NetworkSignature":"IPv4.Router=192.168.0.1;IPv4.RouterHardwareAddress="+mac]
}
let usbIP = localIP("u"), wirelessIP = localIP("w")
func accepts(_ records:[ObjectMap]) -> Bool { sameManagementGateway(usb:"u",wifi:"w",services:records) }
precondition(accepts([usbIP,wirelessIP]))
precondition(!accepts([usbIP,localIP("w","02:00:00:00:00:02")]))
precondition(!accepts([usbIP]) && !accepts([usbIP,wirelessIP,wirelessIP]))
for field in ["NetworkSignature","ConfirmedInterfaceName","Router","ARPResolvedHardwareAddress"] {
    var missing = wirelessIP
    missing[field] = nil
    precondition(!accepts([usbIP,missing]))
}
precondition(!accepts([localIP("u","00:00:00:00:00:00"),localIP("w","00:00:00:00:00:00")]))
print("PASS matched, mismatched, ambiguous and unconfirmed Wi-Fi/USB gateways")

// Simulated transport changes. Isolate preferences from F40Desk and the Keychain.
func checkHotspotHandoff() {
    let domain="local.f40desk.offline."+UUID().uuidString
    let defaults=UserDefaults(suiteName:domain)!
    defer {defaults.removePersistentDomain(forName:domain)}
    let usb=F40Network(names:["u"],wireless:[],usbIDs:["u":"fixture"],services:[usbIP],route:"u")
    let dual=F40Network(names:["u","w"],wireless:["w"],usbIDs:["u":"fixture"],
                        services:[usbIP,wirelessIP],route:"w")
    let wireless=F40Network(names:["w"],wireless:["w"],usbIDs:[:],services:[wirelessIP],route:"w")
    let cable=usb.resolve(pair:nil)!
    precondition(!cable.wirelessOnly && cable.usb=="u")
    precondition(!HotspotPair.enroll(cable,defaults:defaults))
    defaults.set("fixture",forKey:"F40.trusted")
    defaults.set("fixture",forKey:"F40.pausedLogin")
    precondition(!HotspotPair.enroll(cable,defaults:defaults))
    defaults.removeObject(forKey:"F40.pausedLogin")
    precondition(wireless.resolve(pair:nil)==nil && HotspotPair.enroll(cable,defaults:defaults))
    let savedPair=HotspotPair.load(defaults)!
    let both=dual.resolve(pair:savedPair)!
    let wifi=wireless.resolve(pair:savedPair)!
    precondition(cable.sameSession(as:both) && !wifi.sameSession(as:cable))
    precondition(wifi.wirelessOnly && wifi.usb==nil && wifi.deviceID==cable.deviceID)
    precondition(wifi.interface=="w" && !HotspotPair.enroll(wifi,defaults:defaults))
    for active in [cable,both,wifi,cable] {
        precondition(ManagementLogin.mayRestore(device:active.deviceID,saved:"fixture",paused:nil,tried:false))
        precondition(pref.matches(active.deviceID,"slot:0"))
        precondition(!pref.matches(active.deviceID,"slot:1"))
    }
    defaults.set("other",forKey:"F40.trusted")
    precondition(HotspotPair.load(defaults)==nil)
    defaults.removeObject(forKey:"F40.trusted")
    precondition(HotspotPair.load(defaults)==nil)
    let stranger=localIP("w","02:00:00:00:00:ff")
    var badARP=wirelessIP
    badARP["ARPResolvedIPAddress"]="192.168.0.254"
    for states in [[stranger], [badARP], [], [wirelessIP,wirelessIP]] {
        precondition(F40Network(names:["w"],wireless:["w"],usbIDs:[:],
                                services:states,route:"w").resolve(pair:savedPair)==nil)
    }
    precondition(F40Network(names:["u","w"],wireless:["w"],usbIDs:["u":"fixture"],
                            services:[usbIP,stranger],route:"u").resolve(pair:savedPair)==nil)
    for net in [
        F40Network(names:["w"],wireless:["w"],usbIDs:[:],services:[wirelessIP],route:"other"),
        F40Network(names:["w"],wireless:[],usbIDs:[:],services:[wirelessIP],route:"w"),
        F40Network(names:["w","v"],wireless:["w"],usbIDs:[:],services:[wirelessIP],route:"w"),
        F40Network(names:["w","u","v"],wireless:["w"],usbIDs:["u":"fixture"],services:[usbIP,wirelessIP],route:"w"),
        F40Network(names:["w"],wireless:["w"],usbIDs:["w":"fixture"],services:[wirelessIP],route:"w")
    ] { precondition(net.resolve(pair:savedPair)==nil) }
    print("PASS USB -> dual -> Wi-Fi -> USB, device and slot preserved, untrusted/ambiguous paths refused")
}
checkHotspotHandoff()
var handoff=RelayWindow()
precondition(handoff.receive([1:[historical],0:[]],now:now).isEmpty)
handoff.beginHandoff()
handoff.beginHandoff()
precondition(handoff.receive([1:[historical,incoming],0:[mirror]],now:now.addingTimeInterval(40)).count==1)
handoff.beginHandoff()
precondition(handoff.receive([0:[mirror],1:[incoming,historical]],now:now.addingTimeInterval(75)).isEmpty)
handoff.beginHandoff()
let late=relayLetter("1-99","26,12,10,09,15,00")
precondition(handoff.receive([1:[late]],now:now.addingTimeInterval(260)).isEmpty)
print("PASS short handoff relays new items once, mirrors and long-disconnect backlog suppressed")

// Recovery has to survive relaunch, but never infer a password error from a
// broken transport. No Keychain access or live login is made by these tests.
func checkLoginRecovery() {
    let suite="local.f40desk.recovery.tests."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer {defaults.removePersistentDomain(forName:suite)}
    let id="recovery-fixture"
    defaults.set(id,forKey:"F40.trusted")
    func read()->LoginRecovery? { LoginRecovery.load(id,defaults:defaults) }
    precondition(read()==nil)
    defaults.set(id,forKey:"F40.pausedLogin")
    let legacy=read()!
    precondition(!legacy.blocked && legacy.remaining(at:now)==0)
    precondition(LoginRecovery.load("other",defaults:defaults)==nil)
    let migration=LoginRecovery.starting(id,previous:legacy,now:now)
    precondition(migration.attempts==2)
    migration.save(defaults)
    precondition(read()==migration && read()!.remaining(at:now.addingTimeInterval(2))>0)
    LoginRecovery.clear(defaults)
    precondition(read()==nil && defaults.string(forKey:"F40.pausedLogin")==nil)
    let interrupted=LoginRecovery.starting(id,previous:nil,now:now)
    interrupted.save(defaults)
    precondition(defaults.string(forKey:"F40.pausedLogin")==nil)
    precondition(!read()!.blocked && read()!.remaining(at:now)==12)
    precondition(read()!.remaining(at:now.addingTimeInterval(12))==0)
    let retry=LoginRecovery.starting(id,previous:read(),now:now.addingTimeInterval(12))
    retry.save(defaults)
    precondition(read()!.attempts==2 && read()!.remaining(at:now.addingTimeInterval(24))>0)
    precondition(read()!.remaining(at:now.addingTimeInterval(312))==0)
    for reason in [LoginRecovery.Reason.rejected,.locked] {
        LoginRecovery(device:id,reason:reason,attempts:0,time:now).save(defaults)
        precondition(read()!.blocked && read()!.reason==reason && defaults.string(forKey:"F40.pausedLogin")==id)
        LoginRecovery.starting("other",previous:nil,now:now).save(defaults)
        precondition(read()!.reason==reason)
        LoginRecovery.clear(defaults)
        precondition(read()==nil)
    }
    func allowance(_ left:Any, _ lock:Any) -> LoginAllowance {
        LoginAllowance(["psw_fail_num_str":left,"login_lock_time":lock])
    }
    precondition(allowance("5","-1") == .full && allowance(5,0) == .full)
    for left in 1...4 {precondition(allowance(left,"-1") == .limited)}
    precondition(allowance(0,0) == .locked && allowance(0,"120") == .locked)
    precondition(allowance(4,"120") == .limited && allowance("5","294") == .full)
    precondition(allowance("5","300") == .full && allowance("5","1") == .full)
    precondition(LoginAllowance(nil) == .unknown && LoginAllowance([:]) == .unknown)
    precondition(allowance(6,0) == .unknown && allowance(5,"") == .unknown)
    precondition(allowance("invalid",0) == .unknown && allowance(5,-2) == .unknown)
    print("PASS legacy pause, bounded recovery, explicit refusals, device binding and lock indicators")
}
checkLoginRecovery()
