import SwiftUI
import WebKit

enum Hotspot: String, CaseIterable, Identifiable {
    case off, band24, band5
    var id: String {rawValue}
    var title: String {
        switch self {case .off: return "关闭"; case .band24: return "2.4 GHz"; case .band5: return "5 GHz"}
    }
    var description: String {self == .off ? "已关闭" : title}
}

// Only match the three radio controls in ZTE's main-SSID panel.
// No other form (password, SIM, SSID broadcast or cellular data) is touched.
enum HotspotPage {
    static let script = #"""
    if(location.origin!=='http://192.168.0.1' || location.pathname!=='/index.html')return 'foreign';
    if(location.hash==='#login'||!location.hash||location.hash.includes('wizard'))return 'login';
    if(action==='home'){location.hash='home';return 'home'}
    if(action==='open'){location.hash='wifi_main_ssid';return 'open'}
    if(location.hash!=='#wifi_main_ssid')return 'wait';
    const norm=s=>(s||'').toLowerCase().replace(/[\s\u00a0\u200b\-‐‑–]/g,'');
    const label=el=>norm(el.innerText||el.textContent||el.value);
    const active=el=>!el.disabled && el.getAttribute('aria-disabled')!=='true' &&
        !!el.getClientRects().length && getComputedStyle(el).visibility!=='hidden';
    const buttons=Array.from(document.querySelectorAll("button,input[type=button],input[type=submit],[role=button]")).filter(active);
    const dialog=Array.from(document.querySelectorAll('[role=dialog], .modal, dialog, .modal-content')).find(active);
    if(dialog || buttons.some(b=>['是','yes','确定','ok'].includes(label(b))))return 'dialog';
    const radio=Array.from(document.querySelectorAll('input[type=radio]'));
    const opts={};
    for(const r of radio){
        const lbl=Array.from(r.labels||[]);
        const strings=[...lbl.map(label),norm(r.getAttribute('aria-label')),r.parentElement?label(r.parentElement):''];
        const key=strings.some(x=>x==='2.4ghzwifi'||x==='2.4ghz')?'band24':
                  strings.some(x=>x==='5ghzwifi'||x==='5ghz')?'band5':
                  strings.some(x=>['关闭','off','disable'].includes(x))?'off':null;
        if(!key||(!active(r)&&!lbl.some(active)))continue;
        if(opts[key])return 'ambiguous';
        opts[key]=r;
    }
    const keys=Object.keys(opts);
    if(keys.length!==3||new Set(keys.map(k=>opts[k].name)).size!==1)return 'wait';
    const checked=keys.filter(k=>opts[k].checked);
    if(checked.length!==1)return 'wait';
    if(action==='read')return checked[0];
    if(!keys.includes(mode))return 'invalid';
    if(action==='select'){
        if(checked[0]!==expected||opts[mode].disabled)return 'stale';
        opts[mode].click();return 'selected';
    }
    if(action!=='apply'||checked[0]!==mode)return 'stale';
    const later=(a,b)=>!!(a.compareDocumentPosition(b)&Node.DOCUMENT_POSITION_FOLLOWING);
    const candidates=buttons.filter(b=>['应用','apply'].includes(label(b)) && keys.every(k=>later(opts[k],b)));
    // The band selector has its own Apply before all SSID/password fields.
    const first=candidates[0];
    if(!first)return 'missing';
    const fields=Array.from(document.querySelectorAll('input:not([type=radio]):not([type=hidden]):not([type=button]):not([type=submit]),select,textarea'));
    if(fields.some(f=>active(f)&&later(opts.off,f)&&later(f,first)))return 'ambiguous';
    if(candidates.length>1&&!fields.some(f=>later(first,f)&&later(f,candidates[1])))return 'ambiguous';
    first.click();return 'applied';
    """#
}

@MainActor extension Desk {
    var canControl:Bool {logged && !paused && !device.isEmpty && !admin && !changing}
    func portalCommand(_ command:String, mode:Hotspot?=nil, expected:Hotspot?=nil, gen:Int) async ->String {
        guard gen==generation, logged, !paused, currentDeviceID != nil,
              web.url?.host=="192.168.0.1", !web.isLoading else {return "unavailable"}
        guard !wifiOnly || (command != "apply" && command != "select") else {return "unavailable"}
        let args=["action":command,"mode":mode?.rawValue ?? "","expected":expected?.rawValue ?? ""]
        return await withCheckedContinuation { continuation in
            web.callAsyncJavaScript(HotspotPage.script,arguments:args,in:nil,in:.defaultClient){ res in
                continuation.resume(returning: (try? res.get()) as? String ?? "unavailable")
            }
        }
    }

    func readMode(_ gen:Int,fresh:Bool) async -> Hotspot? {
        if fresh && web.url?.fragment=="wifi_main_ssid" {
            guard await portalCommand("home",gen:gen)=="home" else{return nil}
            try? await Task.sleep(nanoseconds:550_000_000)
        }
        guard await portalCommand("open",gen:gen)=="open" else{return nil}
        var prev:Hotspot?
        for _ in 0..<16 {
            try? await Task.sleep(nanoseconds:320_000_000)
            let v=await portalCommand("read",gen:gen)
            if ["login","foreign","unavailable","dialog","ambiguous"].contains(v) {return nil}
            if let current=Hotspot(rawValue:v),prev==current {return current}
            prev=Hotspot(rawValue:v)
        }
        return nil
    }

    func checkHotspot(_ target:Hotspot?=nil) {
        guard canControl, target==nil || (!wifiOnly && hotspot != nil && target != hotspot) else{return}
        let gen=generation, previous=hotspot
        changing=true;show=false
        hotspotNote=target==nil ? "正在读取设备设置…" : "正在核对热点状态…"
        Task {
            defer {if gen==generation {changing=false;next = .distantPast}}
            // Serialize with the existing read loop and stop on a session change.
            while busy && gen==generation {try? await Task.sleep(nanoseconds:120_000_000)}
            let current=await readMode(gen,fresh:true)
            guard gen==generation else{return}
            hotspot=current
            guard let current else {hotspotNote="状态未知，请在管理页核对";return}
            guard let target else {hotspotNote="";return}
            guard previous==current, current != target else {hotspotNote="状态已更新，请重新选择";return}
            hotspotNote="正在切换至"+target.title+"…"
            guard await portalCommand("select",mode:target,expected:current,gen:gen)=="selected" else {
                if generation==gen {hotspot=nil;hotspotNote="未更改，请重新读取"}
                return
            }
            try? await Task.sleep(nanoseconds:350_000_000)
            let result=await portalCommand("apply",mode:target,gen:gen)
            guard gen==generation else{return}
            hotspot=nil
            guard result=="applied" || result=="dialog" else {hotspotNote="未提交，请在管理页核对";return}
            for _ in 0..<14 {
                try? await Task.sleep(nanoseconds:300_000_000)
                let state=await portalCommand("read",gen:gen)
                guard generation==gen else{return}
                if state=="dialog" {
                    pendingMode=target;admin=true
                    hotspotNote="请在下方确认热点设置，完成后点「核对并返回」。"
                    return
                }
            }
            await verifyMode(target,gen:gen)
        }
    }
    func verifyMode(_ requested:Hotspot,gen:Int) async {
        let value=await readMode(gen,fresh:true)
        guard generation==gen else{return}
        hotspot=value
        hotspotNote=value==requested ? "已核对设备设置" : (value==nil ? "尚未确认，请重新读取" : "未切换到所选状态")
    }
    func returnFromAdmin() {
        guard !changing else{return}
        if let target=pendingMode {
            let gen=generation
            changing=true
            Task {
                defer {if generation==gen {changing=false;next = .distantPast}}
                let state=await portalCommand("read",gen:gen)
                guard gen==generation else{return}
                if state=="dialog" {hotspotNote="请先完成或取消下方确认。";return}
                pendingMode=nil;admin=false;hotspotNote="正在核对设备设置…"
                await verifyMode(target,gen:gen)
            }
        }else{
            admin=false;checkHotspot()
        }
    }
}

struct HotspotControls:View {
    @ObservedObject var d:Desk
    var body:some View {
        Tile {
            HStack(spacing:12){
                Image(systemName:d.hotspot == .off ? "wifi.slash":"wifi").foregroundStyle(.teal).font(.title3)
                VStack(alignment:.leading,spacing:2){
                    Text("F40 热点").font(.headline)
                    Text((d.hotspot?.description ?? "待核对") + (d.flow.peers.map{"  ·  \($0) 台接入"} ?? "")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if d.changing {ProgressView().controlSize(.small)}
                HStack(spacing:4){
                    ForEach(Hotspot.allCases){mode in
                        Button {
                            d.checkHotspot(mode)
                        } label:{
                            Text(mode.title).font(.body.weight(d.hotspot==mode ? .semibold:.regular))
                                .frame(minWidth:64).padding(.horizontal,8).padding(.vertical,6)
                                .background(d.hotspot==mode ? Color.accentColor.opacity(0.20):Color.clear,in:RoundedRectangle(cornerRadius:7))
                        }.buttonStyle(.plain)
                         .disabled(d.wifiOnly || !d.canControl || d.hotspot==nil)
                         .accessibilityValue(d.hotspot==mode ? "已选中":"未选中")
                         .help("切换 F40 热点至"+mode.title+"，无线客户端可能断开")
                    }
                }.padding(3).background(Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:9))
                Button {d.checkHotspot()} label:{Image(systemName:"arrow.clockwise")}
                  .disabled(!d.canControl).help("重新读取 F40 热点状态").accessibilityLabel("刷新热点状态")
            }
            HStack {Text(d.wifiOnly ? "正通过此热点连接，切换频段或关闭热点请先接入 USB。" : (d.hotspotNote.isEmpty ? "仅控制 F40 热点，切换时已接入的设备可能断线。":d.hotspotNote)); Spacer(); Text("设备温度  "+fmt(d.flow.temp)+" °C")}
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
