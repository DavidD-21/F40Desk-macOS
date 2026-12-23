import Foundation

enum LoginScreen {
  case checking, unlocking, prompt, filling, submitting, original
}

// Read only the same lock and remaining-attempt indicators as the F40 login
// page. Unknown, reduced or locked budgets never authorize a saved password.
enum LoginAllowance: Equatable {
  case full, limited, locked, unknown

  static let query = "cmd=psw_fail_num_str,login_lock_time&multi_data=1"

  init(_ reply: ObjectMap?) {
    guard let reply else { self = .unknown; return }
    let maximum = 5
    guard let remaining = Int(str(reply["psw_fail_num_str"])), (0...maximum).contains(remaining)
    else { self = .unknown; return }
    if remaining == 0 { self = .locked; return }
    guard let seconds = Int(str(reply["login_lock_time"])), seconds >= -1
    else { self = .unknown; return }
    // The F40 starts a 300-second timer even on a successful login. Its own
    // page ends the lock when all five attempts are available. A running
    // countdown alone must not permanently block the next launch.
    self = remaining == maximum ? .full : .limited
  }
}

// This state is bound to the same device as the Keychain entry. It contains
// no credential, page text or device response. A pending attempt is distinct
// from a confirmed rejection and survives a relaunch without becoming a ban.
struct LoginRecovery: Codable, Equatable {
  enum Reason: String, Codable { case interrupted, rejected, locked }
  static let key = "F40.loginRecovery.v1"
  static let oldKey = "F40.pausedLogin"
  let device: String
  let reason: Reason
  let attempts: Int
  let time: Date

  var blocked: Bool { reason != .interrupted }
  var explanation: String {
    switch reason {
    case .rejected: return "中兴提示密码错误，已暂停自动登录。请核对后选择「登录并记住…」。"
    case .locked: return "中兴提示登录受限，已暂停自动登录。请等设备解除限制后再登录。"
    case .interrupted: return "上次登录未收到确认，正在核对设备状态。"
    }
  }

  static func load(_ id: String, defaults: UserDefaults = .standard) -> Self? {
    if let data = defaults.data(forKey: key),
      let state = try? JSONDecoder().decode(Self.self, from: data), state.device == id {
      return state
    }
    // 2.5.0 wrote the same flag before submitting and on rejection. Only
    // permit one controlled recovery when the live modem reports full attempts.
    if defaults.string(forKey: oldKey) == id {
      return Self(device: id, reason: .interrupted, attempts: 1, time: .distantPast)
    }
    return nil
  }

  static func clear(_ defaults: UserDefaults = .standard) {
    defaults.removeObject(forKey: key)
    defaults.removeObject(forKey: oldKey)
  }

  func save(_ defaults: UserDefaults = .standard) {
    guard defaults.string(forKey: "F40.trusted") == device,
      let data = try? JSONEncoder().encode(self) else { return }
    defaults.set(data, forKey: Self.key)
    if blocked { defaults.set(device, forKey: Self.oldKey) }
  }

  // Space one recovery attempt and bound ambiguous submissions across network
  // flaps and relaunches. Only a fresh connection can start another window.
  var retryDelay: TimeInterval { attempts < 2 ? 12 : 300 }
  func remaining(at now: Date) -> TimeInterval {
    max(0, min(retryDelay, retryDelay - now.timeIntervalSince(time)))
  }

  static func starting(_ id: String, previous: Self?, now: Date) -> Self {
    let retry = previous.map { $0.device == id && $0.attempts == 1
      && ($0.time == .distantPast || now.timeIntervalSince($0.time) < 300) } ?? false
    return Self(device: id, reason: .interrupted, attempts: retry ? 2 : 1, time: now)
  }
}

enum ManagementLogin {
  static func isPortal(_ url: URL?) -> Bool {
    guard let url else { return false }
    return url.scheme == "http" && url.host == "192.168.0.1" && (url.port ?? 80) == 80
      && url.path == "/index.html" && url.user == nil && url.password == nil
  }

  static func isLogin(_ url: URL?, title: String?) -> Bool {
    isPortal(url) && url?.fragment == "login" && title?.contains("RedCap") == true
  }

  static func mayRestore(device: String, saved: String?, paused: String?, tried: Bool) -> Bool {
    !tried && !device.isEmpty && saved == device && paused != device
  }

  // Readiness checks never fetch the contents of the password field into Swift.
  // Use the vendor's login button so the firmware always controls authentication.
  static let script = #"""
    if (location.origin !== 'http://192.168.0.1' || location.pathname !== '/index.html' ||
        location.hash !== '#login' || !document.title.includes('RedCap')) return 'foreign';
    const visible = e => e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden';
    const fields = Array.from(document.querySelectorAll('input[type=password]')).filter(visible);
    const buttons = Array.from(document.querySelectorAll('button,input[type=submit],input[type=button]'))
      .filter(e => visible(e) && ['登录','login'].includes((e.innerText||e.value||'').replace(/\s/g,'').toLowerCase()));
    if (fields.length !== 1 || buttons.length !== 1) return 'wait';
    const input = fields[0], button = buttons[0];
    if (input.id !== 'txtPwd' || button.id !== 'btnLogin' || input.form?.id !== 'frmLogin' ||
        input.form !== button.form || input.disabled || input.readOnly) return 'wait';
    const dialog = Array.from(document.querySelectorAll('#confirm,#result-overlay,[role=alert],[role=dialog],.modal,.error'))
      .some(e=>visible(e) && !e.closest('#modalLoading,#progress') &&
        (e.matches('#confirm,[role=dialog],.modal') || (e.innerText||'').trim()));
    if (dialog) return 'notice';
    if (input.value.length) return 'occupied';
    if (password === null) return 'ready';
    if (typeof password !== 'string' || !password.length) return 'empty';
    if ((input.maxLength >= 0 && password.length > input.maxLength) || /[\r\n]/.test(password)) return 'length';
    const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
    input.focus();
    set.call(input, password);
    for (const event of ['input','change']) input.dispatchEvent(new Event(event,{bubbles:true}));
    input.blur();
    if (input.value !== password || !visible(input) || !visible(button) ||
        button.disabled || button.getAttribute('aria-disabled') === 'true') {
      const reason = input.value !== password ? 'changed' : 'disabled';
      set.call(input,'');
      for (const event of ['input','change']) input.dispatchEvent(new Event(event,{bubbles:true}));
      return reason;
    }
    button.click();
    return 'submitted';
    """#

  // Return only a category. The user sees the device's own message and remaining attempts.
  static let feedback = #"""
    if (location.origin !== 'http://192.168.0.1' || location.pathname !== '/index.html' ||
        location.hash !== '#login') return 'waiting';
    const visible = e => e && e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden';
    const messages = Array.from(document.querySelectorAll('#confirm,#result-overlay,[role=alert],[role=dialog],.modal,.error'))
      .filter(e=>visible(e) && !e.closest('#modalLoading,#progress')).map(e=>e.innerText || '').join(' ');
    if (/已.{0,5}锁[住定]|锁定中|解锁倒计时|\b(?:is|been) locked|too many attempts/i.test(messages)) return 'locked';
    if (/密码.{0,10}(错误|不正确|不对)|incorrect password|wrong password|invalid password/i.test(messages)) return 'rejected';
    if (/锁定|锁住|\blocked\b/i.test(messages)) return 'locked';
    const input = document.querySelector('#frmLogin #txtPwd');
    if (messages.trim()) return 'notice';
    if (visible(input) && !input.value.length) return 'returned';
    return 'waiting';
    """#
}

// A single proposed credential belongs to exactly one paired device and one web session.
// It can be consumed only after a normal authenticated response has been parsed.
struct LoginEnrollment {
  let device: String
  let generation: Int
  let expires: Date
  private let password: String

  init(device: String, generation: Int, password: String, now: Date) {
    self.device = device
    self.generation = generation
    self.password = password
    expires = now.addingTimeInterval(30)
  }

  func verifiedPassword(device: String?, generation: Int, url: URL?, now: Date) -> String? {
    guard device == self.device, generation == self.generation, now < expires,
      !password.isEmpty, ManagementLogin.isPortal(url), let route = url?.fragment,
      !route.isEmpty, route != "login", !route.contains("wizard")
    else { return nil }
    return password
  }
}
