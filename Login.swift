import Foundation
import Security
import SwiftUI
import WebKit

enum Vault {
  static func key(_ id: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.f40desk.client.modem", kSecAttrAccount as String: id,
    ]
  }
  static func put(_ id: String, _ pass: String) -> Bool {
    var q = key(id)
    let data = Data(pass.utf8)
    q[kSecValueData as String] = data
    q[kSecAttrLabel as String] = "F40 Desk · 设备管理页"
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let code = SecItemAdd(q as CFDictionary, nil)
    if code == errSecDuplicateItem {
      return SecItemUpdate(key(id) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        == errSecSuccess
    }
    return code == errSecSuccess
  }
  static func read(_ id: String) -> String? {
    var q = key(id)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }
}
@MainActor extension Desk {
  private var savedLoginID: String? { UserDefaults.standard.string(forKey: "F40.trusted") }
  private var pausedLoginID: String? { UserDefaults.standard.string(forKey: "F40.pausedLogin") }
  var otherLoginSaved: Bool {
    savedLoginID.map { $0 != (loginDevice ?? link?.deviceID) } ?? false
  }
  var loginPaused: Bool { remembered && savedLoginID == pausedLoginID }

  private func loginIdentity() -> String? {
    guard !paused, !logged, !changing, !web.isLoading,
      ManagementLogin.isLogin(web.url, title: web.title)
    else { return nil }
    return currentDeviceID
  }

  func clearLogin() {
    loginScreen = .checking
    keyInput = ""
    keyNote = ""
    loginDevice = nil
    enrollment = nil
    restoringDevice = nil
    loginDeadline = Date().addingTimeInterval(12)
    loginNotice = ""
  }

  func useOriginal(_ message: String = "") {
    triedLogin = true
    keyInput = ""
    enrollment = nil
    restoringDevice = nil
    loginScreen = .original
    keyNote = message
    status = "在中兴管理页登录"
  }

  func showLoginPrompt() {
    guard loginScreen == .original, let id = loginDevice, loginIdentity() == id else {
      keyNote = "登录页或设备已变化，请使用原厂页面。"
      return
    }
    triedLogin = true
    keyInput = ""
    keyNote = ""
    loginScreen = .prompt
    status = "中兴 F40  ·  " + connectionName + " 已连接"
  }

  func checkLoginTimeout() {
    if let enrollment, Date() >= enrollment.expires {
      self.enrollment = nil
      if logged { loginNotice = "登录验证超时，本次没有保存密码。" }
    }
    guard !logged, Date() >= loginDeadline else { return }
    switch loginScreen {
    case .checking:
      if !retryUnloadedPage() { useOriginal("暂未识别登录表单，可使用原厂页面或重新连接。") }
    case .filling, .submitting: useOriginal("登录超时，未保存密码。请先核对下方中兴页面的提示。")
    default: break
    }
  }

  private func checkLoginFeedback() {
    let gen = generation
    busy = true
    web.callAsyncJavaScript(ManagementLogin.feedback, arguments: [:], in: nil, in: .defaultClient) {
      [weak self] result in
      guard let self, gen == self.generation else { return }
      self.busy = false
      guard !self.logged, self.loginScreen == .submitting,
        self.web.url?.fragment == "login", let feedback = (try? result.get()) as? String
      else { return }
      switch feedback {
      case "locked", "rejected", "returned":
        if feedback == "locked" {
          self.useOriginal("设备限制了登录，请等原厂提示的时间结束后再试。")
        } else if feedback == "rejected" {
          self.useOriginal("中兴提示密码错误，已停止尝试。请核对管理密码和剩余次数。")
        } else {
          self.useOriginal("设备返回登录页，本次未保存。请先核对管理密码和原厂提示。")
        }
      case "notice": self.useOriginal("请按原厂页面提示处理。本次未保存密码。")
      default: break
      }
    }
  }

  func tryLogin() {
    if loginScreen == .submitting {
      checkLoginFeedback()
      return
    }
    guard loginScreen == .checking, let id = loginIdentity() else { return }
    let gen = generation
    busy = true
    web.callAsyncJavaScript(
      ManagementLogin.script, arguments: ["password": NSNull()],
      in: nil, in: .defaultClient
    ) { [weak self] result in
      guard let self, gen == self.generation else { return }
      self.busy = false
      guard self.loginScreen == .checking, self.loginIdentity() == id
      else { return }
      let form = (try? result.get()) as? String
      if form == "occupied" || form == "notice" {
        self.useOriginal()
        return
      }
      guard form == "ready" else { return }
      self.loginDevice = id
      guard ManagementLogin.mayRestore(
        device: id, saved: self.savedLoginID, paused: self.pausedLoginID, tried: self.triedLogin)
      else {
        self.useOriginal(self.pausedLoginID == id
          ? "上次自动登录未确认成功，已暂停。请在下方登录后，到设置中更新管理密码。" : "")
        return
      }
      self.triedLogin = true
      guard let password = Vault.read(id), !password.isEmpty else {
        self.useOriginal("无法读取本机钥匙串。可以手动登录，或移除旧的登录信息。")
        return
      }
      self.loginScreen = .prompt
      self.submitLogin(password, remember: false, restoring: true)
    }
  }

  func submitLogin(_ password: String, remember: Bool, restoring: Bool = false) {
    guard loginScreen == .prompt, !password.isEmpty, let id = loginDevice,
      loginIdentity() == id, !remember || !otherLoginSaved
    else {
      keyInput = ""
      keyNote = "登录页或设备已变化，请重新连接。"
      return
    }
    let gen = generation
    triedLogin = true
    keyInput = ""
    keyNote = ""
    loginScreen = .filling
    status = "正在登录中兴管理页"
    loginDeadline = Date().addingTimeInterval(12)
    if restoring {
      // A disconnect or quit between submission and confirmation must not cause a retry loop.
      UserDefaults.standard.set(id, forKey: "F40.pausedLogin")
      restoringDevice = id
    }
    if remember {
      enrollment = LoginEnrollment(device: id, generation: gen, password: password, now: Date())
    }
    web.callAsyncJavaScript(
      ManagementLogin.script, arguments: ["password": password],
      in: nil, in: .defaultClient
    ) { [weak self] result in
      guard let self, self.generation == gen, !self.logged, self.loginScreen == .filling
      else { return }
      switch (try? result.get()) as? String {
      case "submitted":
        self.loginScreen = .submitting
        self.status = "已提交一次，等待中兴确认"
      case "length":
        self.useOriginal("密码超出输入长度限制或含换行，未提交。请检查后再登录。")
      case "changed":
        self.useOriginal("原厂输入框的内容发生变化，未提交。请直接在下方登录。")
      case "occupied", "notice":
        self.useOriginal("原厂页面已有输入或提示，未提交。请直接在下方处理。")
      default:
        self.useOriginal("未能确认提交，请核对原厂登录页。本次没有保存密码。")
      }
    }
  }

  // Called only after the normal signed-in inbox refresh succeeds, never on a URL change alone.
  func finishEnrollment() {
    defer { pairHotspotIfReady() }
    if let id = restoringDevice {
      restoringDevice = nil
      if logged, !paused, currentDeviceID == id,
        savedLoginID == id, pausedLoginID == id, ManagementLogin.isPortal(web.url),
        let route = web.url?.fragment, !route.isEmpty, route != "login", !route.contains("wizard")
      {
        UserDefaults.standard.removeObject(forKey: "F40.pausedLogin")
      }
    }
    guard let pending = enrollment else { return }
    enrollment = nil
    guard logged, !paused, let id = currentDeviceID,
      let password = pending.verifiedPassword(
        device: id, generation: generation,
        url: web.url, now: Date()),
      savedLoginID == nil || savedLoginID == id
    else {
      loginNotice = "无法核对本次登录，未保存密码。"
      return
    }
    loginNotice = storeLogin(id, password)
  }

  private func storeLogin(_ id: String, _ password: String) -> String {
    guard Vault.put(id, password) else { return "钥匙串未授权，本次没有保存密码。" }
    UserDefaults.standard.set(id, forKey: "F40.trusted")
    UserDefaults.standard.removeObject(forKey: "F40.pausedLogin")
    remembered = true
    return "已在这台 Mac 的钥匙串中记住登录，下次连接这台 F40 时会自动登录。"
  }

  func rememberLogin() {
    defer { keyInput = "" }
    guard logged, !paused, !lastCheck.isEmpty, let id = currentDeviceID, !keyInput.isEmpty,
      savedLoginID == nil || (loginPaused && savedLoginID == id)
    else {
      keyNote = "请确认是同一台 F40，等待收件箱刷新后再保存。"
      return
    }
    keyNote = storeLogin(id, keyInput)
    pairHotspotIfReady()
  }

  private func pairHotspotIfReady() {
    guard logged, !paused, !wifiOnly, !paired, let link, let verified = F40Link.current(),
      link.sameSession(as: verified), verified.usb != nil,
      HotspotPair.enroll(verified) else { return }
    pairedDeviceID = verified.deviceID
  }
  func forgetLogin() {
    triedLogin = true
    enrollment = nil
    restoringDevice = nil
    loginNotice = ""
    if let id = UserDefaults.standard.string(forKey: "F40.trusted") {
      let code = SecItemDelete(Vault.key(id) as CFDictionary)
      if code != errSecSuccess && code != errSecItemNotFound {
        keyNote = "移除失败，请检查钥匙串权限"
        return
      }
    }
    UserDefaults.standard.removeObject(forKey: "F40.trusted")
    UserDefaults.standard.removeObject(forKey: HotspotPair.key)
    pairedDeviceID = nil
    keyInput = ""
    UserDefaults.standard.removeObject(forKey: "F40.pausedLogin")
    remembered = false
    keyNote = "已停用，仅移除本应用保存的副本"
  }
  func captureSlot(_ gen: Int) async {
    let js = """
      if(location.hash!=='#home'&&location.hash!=='#login')return '';
      const row=Array.from(document.querySelectorAll('input[type=radio]:checked')).find(r=>r.getClientRects().length);
      if(!row)return '';
      const label=(row.labels?.[0]?.innerText||row.parentElement?.innerText||'').trim();
      if(label.includes('插拔卡'))return '外插 SIM';
      if(label.includes('内置卡'))return label.slice(0,14);
      return '';
      """
    let slot: String = await withCheckedContinuation { cont in
      web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .defaultClient) { result in
        cont.resume(returning: (try? result.get()) as? String ?? "")
      }
    }
    if gen == generation, !slot.isEmpty { selectedSIM = slot }
  }
  func gotoDevice(_ route: String) {
    guard
      ["home", "network_info", "diagnosis", "mobile_network", "sms", "traffic_alert"].contains(
        route), canControl, currentDeviceID != nil
    else { return }
    show = false
    admin = true
    web.callAsyncJavaScript(
      "location.hash=page", arguments: ["page": route], in: nil, in: .defaultClient
    ) { _ in }
  }
}
