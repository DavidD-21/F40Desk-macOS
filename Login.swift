import Foundation
import Security
import WebKit
import CryptoKit
import SystemConfiguration
import SwiftUI

enum Vault {
    static func identity(_ name:String)->String? {
        guard let interfaces=SCNetworkInterfaceCopyAll() as? [SCNetworkInterface],
              let card=interfaces.first(where:{ SCNetworkInterfaceGetBSDName($0) as String? == name }),
              let mac=SCNetworkInterfaceGetHardwareAddressString(card) as String?,!mac.isEmpty else{return nil}
        return SHA256.hash(data:Data(mac.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    static func key(_ id:String)->[String:Any]{
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"local.f40desk.client.modem",kSecAttrAccount as String:id]
    }
    static func put(_ id:String,_ pass:String)->Bool {
        var q=key(id)
        let data=Data(pass.utf8)
        q[kSecValueData as String]=data
        q[kSecAttrLabel as String]="F40 Desk · USB 管理页"
        q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let code=SecItemAdd(q as CFDictionary,nil)
        if code==errSecDuplicateItem {
            return SecItemUpdate(key(id) as CFDictionary,[kSecValueData as String:data] as CFDictionary)==errSecSuccess
        }
        return code==errSecSuccess
    }
    static func read(_ id:String)->String? {
        var q=key(id)
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item)==errSecSuccess,let data=item as? Data else{return nil}
        return String(data:data,encoding:.utf8)
    }
}
@MainActor extension Desk {
    func tryLogin() {
        guard !triedLogin, !changing, !logged, !paused, web.url?.fragment=="login",
              let id=Vault.identity(device),UserDefaults.standard.string(forKey:"F40.trusted")==id else{return}
        triedLogin=true
        let gen=generation
        Task { [self] in
            try? await Task.sleep(nanoseconds:1_200_000_000)
            guard gen==generation,!logged,!paused,web.url?.fragment=="login",
                  zteInterface()==device,web.title?.contains("RedCap")==true,
                  let pass=Vault.read(id),!pass.isEmpty,zteInterface()==device else{return}
            let script="""
            if(location.origin!=='http://192.168.0.1'||location.hash!=='#login'||location.pathname!=='/index.html')return false;
            const p=Array.from(document.querySelectorAll('input[type=password]')).filter(x=>x.getClientRects().length&&!x.disabled);
            const b=Array.from(document.querySelectorAll('button,input[type=submit]')).filter(x=>x.getClientRects().length&&['登录','Login','Log in'].includes((x.innerText||x.value||'').trim()));
            if(p.length!==1||b.length!==1||p[0].value.length)return false;
            const input=p[0];
            Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(input,password);
            for (const t of ['input','change'])input.dispatchEvent(new Event(t,{bubbles:true}));
            if(b[0].disabled)return false;
            b[0].click();return true;
            """
            web.callAsyncJavaScript(script,arguments:["password":pass],in:nil,in:.defaultClient){[weak self] _ in
                guard let self,self.generation==gen,!self.logged else{return}
                self.status="本次只尝试一次，若未通过请手动登录"
            }
        }
    }
    func rememberLogin(){
        guard logged,zteInterface()==device,let id=Vault.identity(device),!keyInput.isEmpty else {keyNote="未能匹配本机 USB 网卡或密码为空";return}
        defer{keyInput=""}
        if Vault.put(id,keyInput) {
            UserDefaults.standard.set(id,forKey:"F40.trusted");remembered=true;keyNote="已启用，下次插入时尝试一次"
        }else{keyNote="钥匙串未授权，未启用"}
    }
    func forgetLogin(){
        if let id=UserDefaults.standard.string(forKey:"F40.trusted"){
            let code=SecItemDelete(Vault.key(id) as CFDictionary)
            if code != errSecSuccess && code != errSecItemNotFound {keyNote="移除失败，请检查钥匙串权限";return}
        }
        UserDefaults.standard.removeObject(forKey:"F40.trusted")
        keyInput="";remembered=false;keyNote="已停用，仅移除本应用保存的副本"
    }
    func captureSlot(_ gen:Int) async {
        let js="""
        if(location.hash!=='#home'&&location.hash!=='#login')return '';
        const row=Array.from(document.querySelectorAll('input[type=radio]:checked')).find(r=>r.getClientRects().length);
        if(!row)return '';
        const label=(row.labels?.[0]?.innerText||row.parentElement?.innerText||'').trim();
        if(label.includes('插拔卡'))return '外插 SIM';
        if(label.includes('内置卡'))return label.slice(0,14);
        return '';
        """
        let slot:String = await withCheckedContinuation { cont in
            web.callAsyncJavaScript(js,arguments:[:],in:nil,in:.defaultClient){ result in cont.resume(returning:(try? result.get()) as? String ?? "") }
        }
        if gen==generation,!slot.isEmpty {selectedSIM=slot}
    }
    func gotoDevice(_ route:String) {
        guard ["home","network_info","diagnosis","mobile_network","sms","traffic_alert"].contains(route), canControl,zteInterface()==device else{return}
        show=false;admin=true
        web.callAsyncJavaScript("location.hash=page",arguments:["page":route],in:nil,in:.defaultClient){_ in}
    }
}
