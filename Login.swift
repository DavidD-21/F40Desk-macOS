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
  private var recovery: LoginRecovery? { savedLoginID.flatMap { LoginRecovery.load($0) } }
  var otherLoginSaved: Bool {
    savedLoginID.map { $0 != (loginDevice ?? link?.deviceID) } ?? false
  }
  var loginPaused: Bool { remembered && recovery != nil && restoringDevice == nil }
  var loginSettingsStatus: String {
    if let recovery, recovery.blocked { return recovery.explanation }
    if restoringDevice != nil { return "正在确认本次自动登录" }
    if recovery != nil { return "上次登录未确认，下次连接时会先核对剩余登录次数。" }
    return "已为指定设备启用"
  }

  private func loginIdentity() -> String? {
    guard !paused, !logged, !changing, !web.isLoading,
      ManagementLogin.isLogin(web.url, title: web.title)
    else { return nil }
    return currentDeviceID
  }

  func clearLogin() {
    loginScreen = .checking
    sessionConfirmed = false
    loginProgress = "正在核对 F40 和登录页…"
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
    guard !logged, !busy, !readingKeychain, Date() >= loginDeadline else { return }
    switch loginScreen {
    case .checking:
      if !retryUnloadedPage() { useOriginal("暂未识别登录表单，可使用原厂页面或重新连接。") }
    case .filling, .submitting:
      // A late navigation can already have left the form when the timer fires.
      if ManagementLogin.isPortal(web.url), let route = web.url?.fragment,
        !route.isEmpty, route != "login", !route.contains("wizard") { return }
      if !retryInterruptedLogin() {
        useOriginal("未收到登录确认，已停止本次尝试。请查看原厂页面的提示。")
      }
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
          if let id = self.loginDevice { self.recordRefusal(.locked, id: id) }
          self.useOriginal("设备限制了登录，请等原厂提示的时间结束后再试。")
        } else if feedback == "rejected" {
          if let id = self.loginDevice { self.recordRefusal(.rejected, id: id) }
          self.useOriginal("中兴提示密码错误，已停止尝试。请核对管理密码和剩余次数。")
        } else if self.restoringDevice == nil {
          self.useOriginal("设备返回登录页，本次未保存。请先核对管理密码和原厂提示。")
        }
      case "notice": self.useOriginal("请按原厂页面提示处理。本次未保存密码。")
      default: break
      }
    }
  }

  private func recordRefusal(_ reason: LoginRecovery.Reason, id: String) {
    guard savedLoginID == id, reason == .locked || restoringDevice == id else { return }
    LoginRecovery(device: id, reason: reason, attempts: 0, time: Date()).save()
  }

  private func inspectPortal(_ script: String) async -> String? {
    await withCheckedContinuation { cont in
      web.callAsyncJavaScript(script, arguments: ["password": NSNull()], in: nil, in: .defaultClient) { result in
        cont.resume(returning: (try? result.get()) as? String)
      }
    }
  }

  // Query the official page's lock/attempt budget without submitting anything.
  // A transport failure can retry this GET, never the login POST itself.
  private func readyForCredential(_ id: String, gen: Int) async -> Bool {
    let response = await get(LoginAllowance.query)
    guard gen == generation, loginIdentity() == id, savedLoginID == id,
      loginScreen == .checking || loginScreen == .unlocking else { return false }
    switch LoginAllowance(response) {
    case .full: return true
    case .locked:
      recordRefusal(.locked, id: id)
      useOriginal("设备已限制登录，未提交密码。请等限制解除后再登录。")
    case .limited:
      useOriginal("设备剩余登录次数已减少，未自动提交。请先核对密码和原厂提示。")
    case .unknown:
      if response == nil {
        loginScreen = .checking
        triedLogin = false
        loginProgress = "管理页暂时不可用，正在重新核对登录状态…"
        next = Date().addingTimeInterval(4)
        loginDeadline = next.addingTimeInterval(12)
      } else {
        useOriginal("无法确认设备的剩余登录次数，未自动提交。请查看原厂页面。")
      }
    }
    return false
  }

  private func prepareRestore(_ id: String, gen: Int) async {
    let form = await inspectPortal(ManagementLogin.script)
    guard gen == generation, loginScreen == .checking, loginIdentity() == id else { return }
    if form == "occupied" || form == "notice" {
      useOriginal("请先处理原厂页已有的输入或提示，本次未自动提交。")
      return
    }
    guard form == "ready" else { return }
    loginDevice = id
    let prior = LoginRecovery.load(id)
    guard ManagementLogin.mayRestore(
      device: id, saved: savedLoginID, paused: prior?.blocked == true ? id : nil, tried: triedLogin)
    else {
      if let prior, prior.blocked { useOriginal(prior.explanation) }
      else { useOriginal() }
      return
    }
    if let prior {
      let delay = prior.remaining(at: Date())
      if delay > 0 {
        if prior.attempts >= 2 {
          useOriginal("连续两次未收到登录确认，未再提交。请在几分钟后重新连接，或在下方手动登录。")
        } else {
          loginProgress = "连接已恢复，约 \(Int(ceil(delay))) 秒后重新核对登录状态。"
          loginDeadline = Date().addingTimeInterval(delay + 12)
        }
        return
      }
    }
    guard !readingKeychain else {
      loginProgress = "正在等待上次钥匙串授权结束…"
      loginDeadline = Date().addingTimeInterval(12)
      return
    }
    guard await readyForCredential(id, gen: gen) else { return }
    // The system prompt can outlive a page or a connection. Keep the UI
    // responsive and discard the result if the user or network moved on.
    loginScreen = .unlocking
    loginProgress = "正在读取本机钥匙串，请留意 macOS 的授权提示。"
    readingKeychain = true
    let password = await Task.detached(priority: .userInitiated) { Vault.read(id) }.value
    readingKeychain = false
    guard gen == generation, loginScreen == .unlocking else { return }
    guard let password, !password.isEmpty else {
      useOriginal("无法读取本机钥匙串，未提交密码。请核对钥匙串权限后重新连接。")
      return
    }
    guard loginIdentity() == id, savedLoginID == id, LoginRecovery.load(id) == prior else {
      useOriginal("设备或登录状态已变化，未提交密码。")
      return
    }
    guard await readyForCredential(id, gen: gen) else {
      if gen == generation && loginScreen == .unlocking {
        useOriginal("登录页已变化，未提交密码。请重新连接。")
      }
      return
    }
    loginScreen = .prompt
    submitLogin(password, remember: false, restoring: true)
  }

  func tryLogin() {
    if loginScreen == .submitting {
      checkLoginFeedback()
      return
    }
    guard loginScreen == .checking, let id = loginIdentity() else { return }
    let gen = generation
    busy = true
    Task {
      defer { if generation == gen { busy = false } }
      await prepareRestore(id, gen: gen)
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
    loginProgress = "正在提交登录…"
    status = "正在登录中兴管理页"
    loginDeadline = Date().addingTimeInterval(12)
    let prior = LoginRecovery.load(id)
    if restoring {
      guard savedLoginID == id, prior?.blocked != true, (prior?.remaining(at: Date()) ?? 0) <= 0 else {
        useOriginal("登录状态已变化，未提交密码。")
        return
      }
      LoginRecovery.starting(id, previous: prior, now: Date()).save()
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
      let result = (try? result.get()) as? String
      // These outcomes occur before the vendor button is clicked. They do not
      // consume an attempt and must not leave a new interruption record.
      if restoring, let result, ["foreign", "wait", "occupied", "notice", "empty", "length", "changed", "disabled"].contains(result) {
        if let prior { prior.save() } else { LoginRecovery.clear() }
      }
      switch result {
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

  // Called only for a signed-in loginfo response or a verified inbox. Neither
  // reaching #home nor finding a network signal proves authentication.
  func confirmRestoration() {
    guard logged, !paused, let id = currentDeviceID, ManagementLogin.isPortal(web.url),
      let route = web.url?.fragment, !route.isEmpty, route != "login", !route.contains("wizard")
    else { return }
    sessionConfirmed = true
    guard restoringDevice == id, savedLoginID == id, recovery?.blocked != true else { return }
    restoringDevice = nil
    LoginRecovery.clear()
  }

  // Saving a NEW password, pairing and SMS forwarding still require the inbox.
  func finishEnrollment() {
    confirmRestoration()
    defer { pairHotspotIfReady() }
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
    LoginRecovery.clear()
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
    LoginRecovery.clear()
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
