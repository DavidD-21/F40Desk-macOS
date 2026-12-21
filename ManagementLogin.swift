import Foundation

enum LoginScreen {
  case checking, prompt, filling, submitting, original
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
    const dialog = Array.from(document.querySelectorAll('#confirm,[role=dialog],.modal')).some(visible);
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
    if (visible(input) && !input.value.length) return 'returned';
    if (visible(input) && messages.trim()) return 'notice';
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
