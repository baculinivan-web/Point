import BrowserCore
import Foundation

public enum PointMCPAutoConnectStatus: Equatable, Sendable {
    case connected(verified: Bool)
    case alreadyConnected
    case awaitingConfirmation
    case signInRequired
    case fallbackNeeded(reason: String)
}

/// Live-verified provider adapters for one-click Remote MCP connector setup inside a Side App `WKWebView`.
public enum PointMCPAutoConnectAdapter {
    public struct Config: Sendable {
        public let providerID: String
        public let connectorName: String
        public let connectorDescription: String
        public let triggerSelectors: [String]
        public let triggerKeywords: [String]
        public let menuItemSelectors: [String]
        public let menuItemKeywords: [String]
        public let nameInputSelectors: [String]
        public let nameInputKeywords: [String]
        public let descriptionInputSelectors: [String]
        public let urlInputSelectors: [String]
        public let urlInputKeywords: [String]
        public let continueButtonSelectors: [String]
        public let submitButtonKeywords: [String]
        public let followUpConfirmKeywords: [String]
        public let connectedIndicatorKeywords: [String]
        public let authNoneSelectValues: [String]
        public let authNoneKeywords: [String]

        public var jsDictionary: [String: Any] {
            [
                "providerID": providerID,
                "connectorName": connectorName,
                "connectorDescription": connectorDescription,
                "triggerSelectors": triggerSelectors,
                "triggerKeywords": triggerKeywords,
                "menuItemSelectors": menuItemSelectors,
                "menuItemKeywords": menuItemKeywords,
                "nameInputSelectors": nameInputSelectors,
                "nameInputKeywords": nameInputKeywords,
                "descriptionInputSelectors": descriptionInputSelectors,
                "urlInputSelectors": urlInputSelectors,
                "urlInputKeywords": urlInputKeywords,
                "continueButtonSelectors": continueButtonSelectors,
                "submitButtonKeywords": submitButtonKeywords,
                "followUpConfirmKeywords": followUpConfirmKeywords,
                "connectedIndicatorKeywords": connectedIndicatorKeywords,
                "authNoneSelectValues": authNoneSelectValues,
                "authNoneKeywords": authNoneKeywords
            ]
        }
    }

    public static func config(
        for provider: SideAppAIProvider,
        connectorName: String = "Point"
    ) -> Config {
        let description = "Point provides access to the user's current browsing context (active tab, page content, tabs, folders, and Spaces)."
        let connectedKeywords = [
            "disconnect",
            "connected",
            "start chat",
            "use in chat",
            "open chat",
            "disable",
            "отключить",
            "подключено",
            "начать чат",
            "использовать в чате"
        ]
        switch provider {
        case .claude:
            return Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                connectorDescription: description,
                triggerSelectors: [
                    "[data-testid='list-add']",
                    "button[aria-label='Add']"
                ],
                triggerKeywords: ["add", "добавить"],
                menuItemSelectors: [
                    "[data-testid='plugins-add-connector']"
                ],
                menuItemKeywords: [
                    "add custom connector",
                    "custom connector",
                    "добавить пользовательский коннектор",
                    "пользовательский коннектор"
                ],
                nameInputSelectors: [
                    "[data-testid='custom-connector-name']"
                ],
                nameInputKeywords: ["name", "connector name", "название", "имя"],
                descriptionInputSelectors: [],
                urlInputSelectors: [
                    "[data-testid='custom-connector-url']",
                    "input[type='url']"
                ],
                urlInputKeywords: ["server url", "remote mcp", "mcp", "url", "https://"],
                continueButtonSelectors: [
                    "[data-testid='custom-connector-continue']"
                ],
                submitButtonKeywords: ["add", "connect", "save", "добавить", "подключить", "сохранить"],
                followUpConfirmKeywords: ["connect", "add", "confirm", "continue", "allow", "enable", "save", "done", "подключить", "добавить", "подтвердить", "продолжить", "разрешить", "сохранить", "готово"],
                connectedIndicatorKeywords: connectedKeywords,
                authNoneSelectValues: ["NONE", "none", "no_auth"],
                authNoneKeywords: ["no sign-in", "no authentication", "none", "без входа"]
            )
        case .chatgpt:
            return Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                connectorDescription: description,
                triggerSelectors: [
                    "button[aria-label='Add']",
                    "button[aria-label='Добавить']"
                ],
                triggerKeywords: ["add", "добавить"],
                menuItemSelectors: [],
                menuItemKeywords: [
                    "add custom mcp server",
                    "custom mcp server",
                    "create an mcp app",
                    "добавить пользовательский mcp",
                    "добавить mcp"
                ],
                nameInputSelectors: [
                    "input[placeholder='Custom Tool']"
                ],
                nameInputKeywords: ["name", "custom tool", "app name", "название"],
                descriptionInputSelectors: [
                    "textarea[placeholder*='Explain']",
                    "textarea"
                ],
                urlInputSelectors: [
                    "input[aria-label='Server URL']",
                    "input[type='url']"
                ],
                urlInputKeywords: ["server url", "mcp server url", "url", "https://"],
                continueButtonSelectors: [],
                submitButtonKeywords: ["create as a plugin", "create", "connect", "add", "save", "создать как плагин", "создать", "подключить", "добавить"],
                followUpConfirmKeywords: ["connect", "confirm", "continue", "enable", "allow", "install", "add", "save", "done", "подключить", "подтвердить", "продолжить", "включить", "разрешить", "установить", "добавить", "сохранить", "готово"],
                connectedIndicatorKeywords: connectedKeywords,
                authNoneSelectValues: ["NONE", "none", "no_auth"],
                authNoneKeywords: ["no authentication", "no auth", "none", "без аутентификации"]
            )
        case .gemini:
            return Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                connectorDescription: description,
                triggerSelectors: [],
                triggerKeywords: [
                    "+ custom",
                    "add a custom app",
                    "add custom app",
                    "add custom",
                    "добавить приложение",
                    "свой mcp"
                ],
                menuItemSelectors: [],
                menuItemKeywords: [
                    "add custom",
                    "custom mcp",
                    "свой mcp"
                ],
                nameInputSelectors: [],
                nameInputKeywords: ["name", "app name", "название"],
                descriptionInputSelectors: [],
                urlInputSelectors: [
                    "input[type='url']"
                ],
                urlInputKeywords: ["mcp server url", "url mcp", "server url", "url", "https://"],
                continueButtonSelectors: [],
                submitButtonKeywords: ["add", "connect", "save", "добавить", "подключить", "сохранить"],
                followUpConfirmKeywords: ["connect", "add", "confirm", "continue", "allow", "enable", "save", "done", "подключить", "добавить", "подтвердить", "продолжить", "разрешить", "сохранить", "готово"],
                connectedIndicatorKeywords: connectedKeywords,
                authNoneSelectValues: ["NONE", "none", "no_auth"],
                authNoneKeywords: ["no auth", "no authentication", "none", "public"]
            )
        }
    }

    public static func parseResult(_ raw: Any?) -> PointMCPAutoConnectStatus {
        guard let dict = raw as? [String: Any],
              let status = dict["status"] as? String
        else {
            return .fallbackNeeded(reason: "evaluation_failed")
        }
        switch status {
        case "connected":
            let verified = (dict["verified"] as? Bool) ?? false
            return .connected(verified: verified)
        case "already_connected":
            return .alreadyConnected
        case "awaiting_confirmation":
            return .awaitingConfirmation
        case "sign_in_required":
            return .signInRequired
        default:
            return .fallbackNeeded(reason: (dict["reason"] as? String) ?? status)
        }
    }

    /// Returns `true` when `url` is a known login/auth page rather than an authenticated app view.
    public static func isAuthURL(_ url: URL, for provider: SideAppAIProvider) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let path = url.path.lowercased()

        let sharedAuthHosts = [
            "accounts.google.com",
            "accounts.youtube.com",
            "appleid.apple.com",
            "login.microsoftonline.com",
            "login.live.com",
            "auth0.openai.com",
            "auth.openai.com"
        ]
        if sharedAuthHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
            return true
        }
        if host == "myaccount.google.com" && path.hasPrefix("/intro") {
            return true
        }

        let authPathPrefixes = ["/login", "/signin", "/sign-in", "/auth/", "/auth", "/oauth", "/sso"]
        let isAuthPath = authPathPrefixes.contains { prefix in
            if prefix == "/auth" { return path == "/auth" }
            return path == prefix || path.hasPrefix(prefix.hasSuffix("/") ? prefix : "\(prefix)/")
        }
        if isAuthPath {
            return true
        }

        switch provider {
        case .claude:
            return host == "claude.ai" && (path == "/logout" || path.hasPrefix("/magic-link"))
        case .chatgpt:
            return host == "chatgpt.com" && path.hasPrefix("/auth")
        case .gemini:
            return host == "gemini.google.com" && path.hasPrefix("/signin")
        }
    }

    /// Returns `true` when `url` is on the provider's own web app host and not on a login/auth route.
    public static func isProviderAppURL(_ url: URL, for provider: SideAppAIProvider) -> Bool {
        guard let host = url.host?.lowercased(), !isAuthURL(url, for: provider) else {
            return false
        }
        switch provider {
        case .claude:
            return host == "claude.ai" || host.hasSuffix(".claude.ai")
        case .chatgpt:
            return host == "chatgpt.com" || host.hasSuffix(".chatgpt.com")
        case .gemini:
            return host == "gemini.google.com"
        }
    }

    /// Shared JS snippet returning `{ signInRequired: boolean }` for the currently loaded page.
    public static let signInCheckScript: String = """
    const norm = (value) => String(value || '').replace(/\\s+/g, ' ').trim().toLowerCase();
    const isRendered = (el) => {
      if (!el || !el.isConnected) return false;
      const style = window.getComputedStyle(el);
      if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
        return false;
      }
      const rect = el.getBoundingClientRect();
      return rect.width > 12 && rect.height > 12;
    };

    const isVisible = (el) => {
      if (!isRendered(el)) return false;
      if (el.disabled || el.getAttribute('aria-disabled') === 'true') return false;
      return true;
    };

    const queryFirstVisible = (selectors) => {
      for (const selector of selectors || []) {
        if (!selector) continue;
        try {
          for (const el of document.querySelectorAll(selector)) {
            if (isVisible(el)) return el;
          }
        } catch (_) {}
      }
      return null;
    };

    const hasSignInUI = () => {
      const host = (window.location.hostname || '').toLowerCase();
      const path = (window.location.pathname || '').toLowerCase();

      if (
        host === 'accounts.google.com' || host.endsWith('.accounts.google.com') ||
        host === 'accounts.youtube.com' ||
        host === 'appleid.apple.com' ||
        host === 'login.microsoftonline.com' ||
        host === 'login.live.com' ||
        host === 'auth.openai.com' ||
        host === 'auth0.openai.com' ||
        /^\\/(login|signin|sign-in|auth|oauth|sso)(\\/|$)/.test(path)
      ) {
        return true;
      }

      // If the provider's authenticated connector controls are already visible, the user is signed in.
      if (queryFirstVisible(config?.triggerSelectors)) {
        return false;
      }

      const inDialogOrCard = (el) => Boolean(el.closest('[role="dialog"], dialog, [aria-modal="true"], [role="listitem"], [data-card-id]'));

      // Explicit login inputs (email/password) outside any connector dialog.
      const authInputs = Array.from(
        document.querySelectorAll('input[type="password"], input[type="email"], input#identifierId, input[name="email"]')
      ).filter((el) => isVisible(el) && !inDialogOrCard(el));
      if (authInputs.length > 0) {
        return true;
      }

      // Explicit login buttons / links (ChatGPT, Claude, Google).
      const explicitAuthEl = queryFirstVisible([
        '[data-testid="login-button"]',
        '[data-testid="signup-button"]',
        'a[href*="accounts.google.com/ServiceLogin"]',
        'a[href*="ServiceLogin"]'
      ]);
      if (explicitAuthEl && !inDialogOrCard(explicitAuthEl)) {
        return true;
      }

      const oauthPhrases = [
        'continue with google',
        'continue with apple',
        'continue with microsoft',
        'continue with email',
        'sign in with google',
        'log in with google',
        'продолжить через google',
        'продолжить с google',
        'войти через google',
        'продолжить с email',
        'продолжить с электронной почтой'
      ];
      const exactAuthTexts = new Set([
        'log in',
        'sign in',
        'login',
        'sign up',
        'войти',
        'зарегистрироваться'
      ]);

      const controls = Array.from(document.querySelectorAll('button, [role="button"], a'))
        .filter((el) => isVisible(el) && !inDialogOrCard(el));

      for (const el of controls) {
        const text = norm(el.innerText || el.textContent || '');
        const aria = norm(el.getAttribute('aria-label') || '');
        const label = text || aria;
        if (!label || label.length > 80) continue;
        if (label.includes('sign out') || label.includes('log out') || label.includes('выйти') || label.includes('sign-in method') || label.includes('no sign-in')) {
          continue;
        }
        if (exactAuthTexts.has(text) || exactAuthTexts.has(aria)) {
          return true;
        }
        if (oauthPhrases.some((phrase) => label.includes(phrase))) {
          return true;
        }
      }

      return false;
    };

    return { signInRequired: hasSignInUI() };
    """

    public static let autoConnectScript: String = """
    const isSignInRequiredNow = () => {
      try {
        const result = (() => {
    \(signInCheckScript)
        })();
        return Boolean(result && result.signInRequired);
      } catch (_) {
        return false;
      }
    };
    const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
    const norm = (value) => String(value || '').replace(/\\s+/g, ' ').trim().toLowerCase();

    const isRendered = (el) => {
      if (!el || !el.isConnected) return false;
      const style = window.getComputedStyle(el);
      if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
        return false;
      }
      const rect = el.getBoundingClientRect();
      return rect.width > 12 && rect.height > 12;
    };

    const isVisible = (el) => {
      if (!isRendered(el)) return false;
      if (el.disabled || el.getAttribute('aria-disabled') === 'true') return false;
      return true;
    };

    const queryFirstRendered = (root, selectors) => {
      for (const selector of selectors || []) {
        if (!selector) continue;
        try {
          for (const el of root.querySelectorAll(selector)) {
            if (isRendered(el)) return el;
          }
        } catch (_) {}
      }
      return null;
    };

    const activateElement = (el) => {
      if (!el) return;
      try { el.scrollIntoView({ block: 'center', behavior: 'instant' }); } catch (_) {}
      try {
        el.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, cancelable: true, pointerType: 'mouse', button: 0 }));
        el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true, button: 0 }));
        el.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, cancelable: true, pointerType: 'mouse', button: 0 }));
        el.dispatchEvent(new MouseEvent('mouseup', { bubbles: true, cancelable: true, button: 0 }));
      } catch (_) {}
      el.click();
    };

    const labelTextForInput = (input) => {
      const parts = [
        input.getAttribute('aria-label'),
        input.getAttribute('placeholder'),
        input.getAttribute('name'),
        input.id
      ];
      if (input.id) {
        const label = document.querySelector(`label[for="${CSS.escape(input.id)}"]`);
        if (label) parts.push(label.textContent);
      }
      const wrappingLabel = input.closest('label');
      if (wrappingLabel) parts.push(wrappingLabel.textContent);
      const labelledBy = input.getAttribute('aria-labelledby');
      if (labelledBy) {
        for (const refId of labelledBy.split(/\\s+/)) {
          const ref = document.getElementById(refId);
          if (ref) parts.push(ref.textContent);
        }
      }
      const siblingCandidates = [input.previousElementSibling];
      const parent = input.parentElement;
      if (parent && !parent.matches('[role="dialog"], dialog, [aria-modal="true"], form, main, section, body')) {
        siblingCandidates.push(parent.previousElementSibling);
      }
      for (const sibling of siblingCandidates) {
        if (!sibling || sibling.querySelector?.('input, textarea, select, button, [role="menuitem"]')) continue;
        const txt = norm(sibling.textContent || '');
        if (txt && txt.length <= 40) parts.push(txt);
      }
      return norm(parts.filter(Boolean).join(' '));
    };

    const setReactInputValue = (input, value) => {
      input.focus();
      const proto = input.tagName === 'TEXTAREA'
        ? window.HTMLTextAreaElement?.prototype
        : window.HTMLInputElement?.prototype;
      const setter = proto ? Object.getOwnPropertyDescriptor(proto, 'value')?.set : null;
      const applyValue = (next) => {
        const previous = input.value;
        const tracker = input._valueTracker;
        if (tracker && typeof tracker.setValue === 'function') {
          tracker.setValue(previous === next ? '' : previous);
        }
        if (setter) setter.call(input, next);
        else input.value = next;
        input.dispatchEvent(new Event('input', { bubbles: true }));
        input.dispatchEvent(new Event('change', { bubbles: true }));
      };
      if (input.value && input.value !== value) {
        applyValue('');
      }
      applyValue(value);
      if (input.value !== value) {
        applyValue('');
        applyValue(value);
      }
    };

    const setReactSelectValue = (select, value) => {
      const setter = Object.getOwnPropertyDescriptor(window.HTMLSelectElement?.prototype, 'value')?.set;
      if (setter) setter.call(select, value);
      else select.value = value;
      select.dispatchEvent(new Event('input', { bubbles: true }));
      select.dispatchEvent(new Event('change', { bubbles: true }));
    };

    const isSearchInput = (el) => {
      const t = (el.type || '').toLowerCase();
      if (t === 'search' || t === 'file') return true;
      if (el.getAttribute('role') === 'searchbox' || el.getAttribute('role') === 'combobox') return true;
      if (el.closest('[role="search"]')) return true;
      const meta = labelTextForInput(el);
      if (meta.includes('mcp') || meta.includes('server url') || meta.includes('https://')) return false;
      return /\\b(search|filter|find)\\b|поиск|фильт|найти/i.test(meta);
    };

    const topVisibleDialog = () => {
      const dialogs = Array.from(
        document.querySelectorAll('[role="dialog"], dialog[open], [aria-modal="true"]')
      ).filter(isVisible);
      return dialogs.length > 0 ? dialogs[dialogs.length - 1] : null;
    };

    const queryFirstVisible = (root, selectors) => {
      for (const selector of selectors || []) {
        if (!selector) continue;
        try {
          for (const el of root.querySelectorAll(selector)) {
            if (isVisible(el)) return el;
          }
        } catch (_) {}
      }
      return null;
    };

    const findButtonByKeywords = (root, keywords, roleSelector = 'button, [role="button"], [role="menuitem"], [role="option"], [role="tab"], a') => {
      const normalizedKeywords = (keywords || []).map(norm).filter(Boolean);
      const candidates = Array.from(root.querySelectorAll(roleSelector)).filter(isVisible);
      for (const keyword of normalizedKeywords) {
        for (const el of candidates) {
          const text = norm(el.innerText || el.textContent || '');
          const aria = norm(el.getAttribute('aria-label') || '');
          if (text === keyword || aria === keyword) return el;
        }
      }
      for (const keyword of normalizedKeywords) {
        for (const el of candidates) {
          const haystack = norm((el.innerText || el.textContent || '') + ' ' + (el.getAttribute('aria-label') || ''));
          if (haystack && haystack.length <= 120 && haystack.includes(keyword)) return el;
        }
      }
      return null;
    };

    const isURLInputField = (el) => {
      if (!el) return false;
      if ((el.type || '').toLowerCase() === 'url') return true;
      for (const selector of config?.urlInputSelectors || []) {
        if (!selector) continue;
        try {
          if (el.matches(selector)) return true;
        } catch (_) {}
      }
      const meta = labelTextForInput(el);
      return meta.includes('server url') || meta.includes('mcp server') || meta.includes('https://') || /\\burl\\b/i.test(meta);
    };

    const findConnectorInputs = (root, allowPositionalFallback = false) => {
      const inputs = Array.from(
        root.querySelectorAll('input:not([type="hidden"]):not([type="checkbox"]):not([type="radio"]):not([type="submit"]):not([type="file"]), textarea')
      ).filter((el) => isVisible(el) && !el.readOnly && !isSearchInput(el));
      if (inputs.length === 0) return { nameInput: null, descriptionInput: null, urlInput: null };

      const matchByKeywords = (list, keywords) => {
        const norms = (keywords || []).map(norm).filter(Boolean);
        for (const input of list) {
          const meta = labelTextForInput(input);
          if (norms.some((kw) => meta.includes(kw))) return input;
        }
        return null;
      };

      let urlInput = queryFirstVisible(root, config?.urlInputSelectors)
        || inputs.find((el) => (el.type || '').toLowerCase() === 'url')
        || matchByKeywords(inputs, config?.urlInputKeywords);
      if (urlInput && isSearchInput(urlInput)) urlInput = null;

      const remaining = inputs.filter((el) => el !== urlInput && !isURLInputField(el));
      let descriptionInput = queryFirstVisible(root, config?.descriptionInputSelectors);
      if (descriptionInput === urlInput || isURLInputField(descriptionInput) || (descriptionInput && isSearchInput(descriptionInput))) {
        descriptionInput = null;
      }

      const namePool = remaining.filter((el) => el !== descriptionInput && el.tagName !== 'TEXTAREA');
      let nameInput = queryFirstVisible(root, config?.nameInputSelectors)
        || matchByKeywords(namePool, config?.nameInputKeywords);
      if (nameInput === urlInput || isURLInputField(nameInput) || (nameInput && isSearchInput(nameInput))) nameInput = null;

      if (!urlInput && allowPositionalFallback && namePool.length >= 2) {
        nameInput = nameInput || namePool[0];
        urlInput = namePool.find((el) => el !== nameInput) || null;
      }
      return { nameInput, descriptionInput, urlInput };
    };

    const selectNoAuthIfPresent = (container) => {
      const selects = Array.from(container.querySelectorAll('select'));
      for (const select of selects) {
        const options = Array.from(select.options || []);
        const target = options.find((opt) => {
          const val = norm(opt.value);
          const txt = norm(opt.textContent);
          return (config?.authNoneSelectValues || []).some((v) => val === norm(v))
            || (config?.authNoneKeywords || []).some((kw) => txt === norm(kw) || txt.includes(norm(kw)));
        });
        if (target && select.value !== target.value) {
          setReactSelectValue(select, target.value);
          return true;
        }
      }
      const btn = findButtonByKeywords(container, config?.authNoneKeywords, 'button, [role="radio"], [role="option"]');
      if (btn) {
        const isDropdownTrigger = btn.hasAttribute('aria-haspopup') || btn.hasAttribute('aria-expanded');
        const txt = norm(btn.innerText || btn.textContent || '');
        if (isDropdownTrigger && (txt.includes('detected') || (config?.authNoneKeywords || []).some((kw) => txt.includes(norm(kw))))) {
          return false;
        }
        activateElement(btn);
        return true;
      }
      return false;
    };

    const hasExistingConnector = (connectorName, targetURL) => {
      const targetName = norm(connectorName);
      const targetNormURL = norm(targetURL);
      const items = document.querySelectorAll('[role="listitem"], li, tr, [data-testid="list-row-open"], [data-card-id], [class*="card"], a');
      for (const el of items) {
        if (el.closest('[role="dialog"], form, nav, header')) continue;
        const text = norm(el.innerText || el.textContent || '');
        const aria = norm(el.getAttribute('aria-label') || '');
        if (targetNormURL && text.includes(targetNormURL)) return true;
        if (text === targetName || aria === `view ${targetName}` || aria === targetName) return true;
        if (el.matches('[role="listitem"], li, tr, [data-card-id]') && text.length <= 160) {
          const lines = String(el.innerText || '').split(/\\n+/).map(norm).filter(Boolean);
          if (lines.includes(targetName)) return true;
        }
      }
      return false;
    };

    const isCheckboxChecked = (box) => {
      return box.checked === true
        || box.getAttribute('aria-checked') === 'true'
        || box.getAttribute('data-state') === 'checked';
    };

    const isCheckboxInteractable = (box) => {
      if (!box || !box.isConnected) return false;
      if (box.disabled || box.getAttribute('aria-disabled') === 'true') return false;
      const style = window.getComputedStyle(box);
      if (style && style.display !== 'none' && style.visibility !== 'hidden') {
        const rect = box.getBoundingClientRect();
        if (rect.width > 6 && rect.height > 6) return true;
      }
      const label = box.closest('label');
      return Boolean(label && isVisible(label));
    };

    const checkConsentCheckboxes = async (root) => {
      const boxes = Array.from(root.querySelectorAll('input[type="checkbox"], [role="checkbox"]'))
        .filter(isCheckboxInteractable);
      for (const box of boxes) {
        if (isCheckboxChecked(box)) continue;
        const clickTarget = (box.getBoundingClientRect().width <= 6 && box.closest('label')) || box;
        try { clickTarget.scrollIntoView({ block: 'center', behavior: 'instant' }); } catch (_) {}
        clickTarget.click();
        await delay(100);
        if (!isCheckboxChecked(box)) {
          activateElement(clickTarget);
          await delay(100);
        }
      }
      return boxes.every(isCheckboxChecked);
    };

    const isNegativeActionButton = (el) => {
      const haystack = norm((el.innerText || el.textContent || '') + ' ' + (el.getAttribute('aria-label') || ''));
      if (!haystack) return true;
      return /\\b(cancel|close|back|dismiss|delete|remove|disconnect|disable|learn more|revoke|edit|settings|extra header|add header)\\b|отмен|закрыт|назад|удалит|отключ|подробнее|редактир|заголов/i.test(haystack);
    };

    const findActionButton = (root, keywords, { allowSubmitFallback = true, exactOnly = false } = {}) => {
      const normalizedKeywords = (keywords || []).map(norm).filter(Boolean);
      const candidates = Array.from(root.querySelectorAll('button, [role="button"]'))
        .filter((el) => isVisible(el) && !isNegativeActionButton(el));
      for (const keyword of normalizedKeywords) {
        for (const el of candidates) {
          const text = norm(el.innerText || el.textContent || '');
          const aria = norm(el.getAttribute('aria-label') || '');
          if (text === keyword || aria === keyword) return el;
        }
      }
      if (!exactOnly) {
        for (const keyword of normalizedKeywords) {
          for (const el of candidates) {
            const haystack = norm((el.innerText || el.textContent || '') + ' ' + (el.getAttribute('aria-label') || ''));
            if (haystack && haystack.length <= 80 && haystack.includes(keyword)) return el;
          }
        }
      }
      if (allowSubmitFallback) {
        const submit = root.querySelector('button[type="submit"]');
        if (submit && isVisible(submit) && !isNegativeActionButton(submit)) return submit;
      }
      return null;
    };

    const hasVisibleError = (root) => {
      const errorPattern = /url must start with https|failed to connect|unable to connect|could not connect|connection failed|error creating|invalid url|invalid mcp|cannot connect|failed to fetch|timed out|something went wrong|не удалось подключ|ошибка подключ|ошибка создан|неверный url|некорректный url|произошла ошибка/i;
      const targets = [];
      if (root) {
        targets.push(...Array.from(root.querySelectorAll('[role="alert"], [aria-live="assertive"], [class*="error"], [class*="danger"], [class*="destructive"], p, span, div')));
      }
      targets.push(...Array.from(document.querySelectorAll('[role="alert"]')));
      for (const el of targets) {
        if (!isVisible(el)) continue;
        if (el.children.length > 3) continue;
        const text = norm(el.innerText || el.textContent || '');
        if (text && text.length <= 240 && errorPattern.test(text)) return true;
      }
      return false;
    };

    const hasConnectedConfirmation = (connectorName, targetURL) => {
      if (hasExistingConnector(connectorName, targetURL)) return true;
      const connectedKeywords = (config?.connectedIndicatorKeywords || []).map(norm).filter(Boolean);
      const controls = Array.from(document.querySelectorAll('button, [role="button"], [role="status"], [data-sonner-toast], [class*="badge"], [class*="status"]'))
        .filter(isVisible);
      for (const el of controls) {
        if (el.closest('[role="dialog"]') && findConnectorInputs(el.closest('[role="dialog"]'), false).urlInput) {
          continue;
        }
        const text = norm(el.innerText || el.textContent || '');
        if (!text || text.length > 80) continue;
        if (connectedKeywords.some((kw) => text === kw || text.includes(kw))) {
          return true;
        }
      }
      const successPattern = /(connector|plugin|app|server|коннектор|плагин|приложение).*(connected|created|added|enabled|подключ|создан|добавлен)/i;
      const toasts = Array.from(document.querySelectorAll('[role="status"], [aria-live="polite"], [data-sonner-toast], [class*="toast"]'))
        .filter(isVisible);
      for (const toast of toasts) {
        const text = norm(toast.innerText || toast.textContent || '');
        if (text && text.length <= 200 && successPattern.test(text)) return true;
      }
      return false;
    };

    const waitUntil = async (fn, timeoutMs) => {
      const start = Date.now();
      while (Date.now() - start < timeoutMs) {
        const result = fn();
        if (result) return result;
        await delay(200);
      }
      return null;
    };

    const connectorName = config?.connectorName || 'Point';
    const connectorDescription = config?.connectorDescription || '';
    const maxWait = typeof timeoutMs === 'number' ? timeoutMs : 10000;

    const installAutoFillWatcher = () => {
      try { window.__pointMCPAutoFillCleanup?.(); } catch (_) {}
      let done = false;
      const tryFill = () => {
        if (done) return;
        const container = topVisibleDialog() || document;
        const pair = findConnectorInputs(container, false);
        if (!pair.urlInput) return;
        if ((pair.urlInput.value || '').trim() === mcpURL) { done = true; cleanup(); return; }
        if (pair.nameInput && !isURLInputField(pair.nameInput) && !(pair.nameInput.value || '').trim()) {
          setReactInputValue(pair.nameInput, connectorName);
        }
        if (pair.descriptionInput && !isURLInputField(pair.descriptionInput) && !(pair.descriptionInput.value || '').trim() && connectorDescription) {
          setReactInputValue(pair.descriptionInput, connectorDescription);
        }
        setReactInputValue(pair.urlInput, mcpURL);
        selectNoAuthIfPresent(container);
        done = true;
        cleanup();
      };
      const observer = new MutationObserver(() => tryFill());
      const timer = window.setTimeout(() => cleanup(), 90000);
      const cleanup = () => {
        observer.disconnect();
        window.clearTimeout(timer);
        delete window.__pointMCPAutoFillCleanup;
      };
      window.__pointMCPAutoFillCleanup = cleanup;
      if (document.body) observer.observe(document.body, { childList: true, subtree: true });
    };

    await waitUntil(
      () => (document.readyState === 'complete' || document.readyState === 'interactive')
        && document.querySelectorAll('button, [role="button"], input').length > 0,
      maxWait
    );

    if (isSignInRequiredNow()) {
      return { status: 'sign_in_required' };
    }

    if (hasExistingConnector(connectorName, mcpURL)) {
      return { status: 'already_connected' };
    }

    let formContainer = topVisibleDialog() || document;
    let inputs = findConnectorInputs(formContainer, false);

    if (!inputs.urlInput) {
      const trigger = await waitUntil(() => {
        if (isSignInRequiredNow()) return { __signInRequired: true };
        const dialog = topVisibleDialog();
        return (dialog && (queryFirstVisible(dialog, config?.triggerSelectors) || findButtonByKeywords(dialog, config?.triggerKeywords)))
          || queryFirstVisible(document, config?.triggerSelectors)
          || findButtonByKeywords(document, config?.triggerKeywords);
      }, Math.min(maxWait, 8000));

      if (trigger && trigger.__signInRequired) {
        return { status: 'sign_in_required' };
      }

      if (!trigger) {
        if (isSignInRequiredNow()) {
          return { status: 'sign_in_required' };
        }
        installAutoFillWatcher();
        return { status: 'fallback', reason: 'trigger_not_found' };
      }

      activateElement(trigger);
      await delay(300);

      // Check if trigger opened a dropdown menu (Claude "Add" -> "Add custom connector", ChatGPT "Add" -> "Add custom MCP server").
      const directForm = findConnectorInputs(topVisibleDialog() || document, false);
      if (!directForm.urlInput) {
        const menuItem = await waitUntil(
          () => queryFirstVisible(document, config?.menuItemSelectors)
            || findButtonByKeywords(document, config?.menuItemKeywords, '[role="menuitem"], [role="option"], button, [role="button"]'),
          Math.min(maxWait, 4000)
        );
        if (menuItem) {
          activateElement(menuItem);
          await delay(350);
        }
      }

      const found = await waitUntil(() => {
        const container = topVisibleDialog() || document;
        const pair = findConnectorInputs(container, true);
        return pair.urlInput ? { container, pair } : null;
      }, Math.min(maxWait, 6000));

      if (!found) {
        installAutoFillWatcher();
        return { status: 'fallback', reason: 'connector_form_not_found' };
      }
      formContainer = found.container;
      inputs = found.pair;
    }

    const findContinueButtonRendered = (root) => {
      const bySelector = queryFirstRendered(root, config?.continueButtonSelectors);
      if (bySelector) return bySelector;
      if (config?.providerID !== 'claude') return null;
      return Array.from(root.querySelectorAll('button')).find((el) => {
        if (!isRendered(el)) return false;
        const txt = norm(el.innerText || el.textContent || '');
        return txt === 'continue' || txt === 'продолжить';
      }) || null;
    };

    const renderedContinueBtn = findContinueButtonRendered(formContainer);
    const isURLOnlyStep = Boolean(renderedContinueBtn);

    if (!isURLOnlyStep && inputs.nameInput && !isURLInputField(inputs.nameInput)) {
      setReactInputValue(inputs.nameInput, connectorName);
    }
    if (!isURLOnlyStep && inputs.descriptionInput && !isURLInputField(inputs.descriptionInput) && connectorDescription) {
      setReactInputValue(inputs.descriptionInput, connectorDescription);
    }
    setReactInputValue(inputs.urlInput, mcpURL);
    await delay(150);
    if ((inputs.urlInput.value || '').trim() !== mcpURL) {
      setReactInputValue(inputs.urlInput, mcpURL);
      await delay(100);
    }
    if (!isURLOnlyStep) {
      selectNoAuthIfPresent(formContainer);
      await delay(150);
    }

    // Claude 2-step wizard: Step 1 only has URL + Continue ("Checking the server…") -> wait for Step 2.
    if (renderedContinueBtn) {
      const enabledContinueBtn = await waitUntil(() => {
        const candidate = findContinueButtonRendered(formContainer);
        return candidate && isVisible(candidate) ? candidate : null;
      }, 3000);
      if (!enabledContinueBtn) {
        return { status: 'awaiting_confirmation' };
      }
      // Final guard right before Continue: ensure URL input holds only the clean MCP URL.
      if ((inputs.urlInput.value || '').trim() !== mcpURL) {
        setReactInputValue(inputs.urlInput, mcpURL);
        await delay(120);
      }
      activateElement(enabledContinueBtn);
      await delay(400);
      const step1Result = await waitUntil(() => {
        const dialog = topVisibleDialog();
        if (!dialog) return 'closed';
        if (hasVisibleError(dialog)) return 'error';
        // Use isRendered (ignoring temporary disabled state during "Checking the server…").
        const stillStep1URL = queryFirstRendered(dialog, config?.urlInputSelectors);
        const stillStep1Continue = findContinueButtonRendered(dialog);
        if (!stillStep1URL && !stillStep1Continue) return 'advanced';
        const step2Check = findConnectorInputs(dialog, false);
        if (step2Check.nameInput && !isURLInputField(step2Check.nameInput)) return 'advanced';
        return null;
      }, 15000);
      if (step1Result === 'error') {
        return { status: 'fallback', reason: 'connection_error' };
      }
      if (!step1Result) {
        return { status: 'awaiting_confirmation' };
      }
      const nextDialog = topVisibleDialog();
      if (!nextDialog) return { status: 'connected', verified: hasConnectedConfirmation(connectorName, mcpURL) };
      formContainer = nextDialog;
      const findStep2NameInput = () => {
        const pair = findConnectorInputs(formContainer, false);
        if (pair.nameInput && !isURLInputField(pair.nameInput)) return pair.nameInput;
        if (queryFirstRendered(formContainer, config?.urlInputSelectors)) return null;
        const textInputs = Array.from(
          formContainer.querySelectorAll('input:not([type="hidden"]):not([type="checkbox"]):not([type="radio"]):not([type="submit"]):not([type="file"])')
        ).filter((el) => isVisible(el) && !el.readOnly && !isSearchInput(el) && !isURLInputField(el));
        return textInputs.length === 1 ? textInputs[0] : null;
      };
      const step2NameInput = await waitUntil(findStep2NameInput, 3000);
      if (step2NameInput && (step2NameInput.value || '').trim() !== connectorName) {
        setReactInputValue(step2NameInput, connectorName);
        await delay(150);
      }
    }

    // Auto-accept consent/risk checkboxes when the user explicitly clicked "Connect" in Point Settings.
    const consentChecked = await checkConsentCheckboxes(formContainer);
    if (!consentChecked) {
      return { status: 'awaiting_confirmation' };
    }
    await delay(150);

    const submitButton = await waitUntil(
      () => findActionButton(formContainer, config?.submitButtonKeywords, { allowSubmitFallback: true }),
      Math.min(maxWait, 3000)
    );
    if (!submitButton) {
      return { status: 'awaiting_confirmation' };
    }

    const hadDialogBeforeSubmit = Boolean(topVisibleDialog());
    const initialURL = window.location.href;
    submitButton.dataset.pointMcpClicked = '1';
    activateElement(submitButton);

    // Wait for submission, handle any follow-up "Connect" / confirmation modal (e.g. ChatGPT 2nd window),
    // and verify that the connector actually connected without errors.
    const postSubmitDeadline = Date.now() + Math.max(maxWait, 12000);
    const settleWindowMs = Math.min(1200, Math.max(250, Math.floor(maxWait * 0.15)));
    let followUpClicks = 0;
    let settledSince = null;
    let verifiedInDOM = false;

    while (Date.now() < postSubmitDeadline) {
      await delay(220);

      const dialog = topVisibleDialog();
      if (hasVisibleError(dialog || document)) {
        return { status: 'fallback', reason: 'connection_error' };
      }

      const activeFormInputs = dialog ? findConnectorInputs(dialog, false) : { urlInput: null };
      const stillOnInputForm = Boolean(dialog && activeFormInputs.urlInput);

      // 1. A follow-up confirmation dialog opened (no URL input inside, e.g. ChatGPT "Connect" modal).
      if (dialog && !stillOnInputForm && followUpClicks < 3) {
        settledSince = null;
        const followUpChecked = await checkConsentCheckboxes(dialog);
        if (!followUpChecked) {
          return { status: 'awaiting_confirmation' };
        }
        const followUpBtn = findActionButton(dialog, config?.followUpConfirmKeywords, { allowSubmitFallback: true });
        if (followUpBtn && followUpBtn.dataset.pointMcpClicked !== '1') {
          followUpBtn.dataset.pointMcpClicked = '1';
          followUpClicks += 1;
          activateElement(followUpBtn);
          continue;
        }
      }

      // 2. No dialog, but we navigated/landed on a connector detail view with an explicit "Connect" / "Подключить" button.
      if (!dialog && followUpClicks < 3 && !hasConnectedConfirmation(connectorName, mcpURL)) {
        const pageConnectBtn = findActionButton(
          document,
          ['connect', 'подключить'],
          { allowSubmitFallback: false, exactOnly: true }
        );
        if (pageConnectBtn && pageConnectBtn.dataset.pointMcpClicked !== '1') {
          settledSince = null;
          await checkConsentCheckboxes(document);
          pageConnectBtn.dataset.pointMcpClicked = '1';
          followUpClicks += 1;
          activateElement(pageConnectBtn);
          continue;
        }
      }

      // 3. Check if the connection is confirmed and no follow-up modal pops up during the settle window.
      const domConfirmed = !stillOnInputForm && hasConnectedConfirmation(connectorName, mcpURL);
      const dialogClosedCleanly = hadDialogBeforeSubmit && !dialog;
      const navigatedAwayCleanly = !dialog && window.location.href !== initialURL;

      if (domConfirmed) {
        verifiedInDOM = true;
      }

      if (domConfirmed || dialogClosedCleanly || navigatedAwayCleanly) {
        if (settledSince === null) {
          settledSince = Date.now();
        } else if (Date.now() - settledSince >= settleWindowMs) {
          return { status: 'connected', verified: verifiedInDOM };
        }
      } else {
        settledSince = null;
      }
    }

    if (verifiedInDOM) {
      return { status: 'connected', verified: true };
    }
    return { status: 'awaiting_confirmation' };
    """
}
