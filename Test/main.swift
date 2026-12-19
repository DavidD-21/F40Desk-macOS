import Foundation
print("USB:",zteInterface() ?? "absent")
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
