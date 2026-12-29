import BrowserCore
import Foundation

public enum PointMCPAutoConnectStatus: Equatable, Sendable {
    case connected
    case alreadyConnected
    case awaitingConfirmation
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
                submitButtonKeywords: ["add", "connect", "save", "continue", "добавить", "подключить", "сохранить", "продолжить"],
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
                submitButtonKeywords: ["create as a plugin", "create", "connect", "add", "save", "создать", "подключить", "добавить"],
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
            return .connected
        case "already_connected":
            return .alreadyConnected
        case "awaiting_confirmation":
            return .awaitingConfirmation
        default:
            return .fallbackNeeded(reason: (dict["reason"] as? String) ?? status)
        }
    }

    public static let autoConnectScript: String = """
    const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
    const norm = (value) => String(value || '').replace(/\\s+/g, ' ').trim().toLowerCase();

    const isVisible = (el) => {
      if (!el || !el.isConnected) return false;
      if (el.disabled || el.getAttribute('aria-disabled') === 'true') return false;
      const style = window.getComputedStyle(el);
      if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
        return false;
      }
      const rect = el.getBoundingClientRect();
      return rect.width > 12 && rect.height > 12;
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
      return norm(parts.filter(Boolean).join(' '));
    };

    const setReactInputValue = (input, value) => {
      input.focus();
      const proto = input.tagName === 'TEXTAREA'
        ? window.HTMLTextAreaElement?.prototype
        : window.HTMLInputElement?.prototype;
      const setter = proto ? Object.getOwnPropertyDescriptor(proto, 'value')?.set : null;
      if (setter) setter.call(input, value);
      else input.value = value;
      try {
        input.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: value }));
      } catch (_) {
        input.dispatchEvent(new Event('input', { bubbles: true }));
      }
      input.dispatchEvent(new Event('change', { bubbles: true }));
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

      const remaining = inputs.filter((el) => el !== urlInput);
      let descriptionInput = queryFirstVisible(root, config?.descriptionInputSelectors);
      if (descriptionInput === urlInput || (descriptionInput && isSearchInput(descriptionInput))) {
        descriptionInput = null;
      }

      const namePool = remaining.filter((el) => el !== descriptionInput && el.tagName !== 'TEXTAREA');
      let nameInput = queryFirstVisible(root, config?.nameInputSelectors)
        || matchByKeywords(namePool, config?.nameInputKeywords);
      if (nameInput === urlInput || (nameInput && isSearchInput(nameInput))) nameInput = null;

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
        activateElement(btn);
        return true;
      }
      return false;
    };

    const hasExistingConnector = (connectorName, targetURL) => {
      const targetName = norm(connectorName);
      const targetNormURL = norm(targetURL);
      const items = document.querySelectorAll('[role="listitem"], li, tr, [data-testid="list-row-open"], [data-card-id]');
      for (const el of items) {
        if (el.closest('[role="dialog"], form')) continue;
        const text = norm(el.innerText || el.textContent || '');
        const aria = norm(el.getAttribute('aria-label') || '');
        if (targetNormURL && text.includes(targetNormURL)) return true;
        if (text === targetName || aria === `view ${targetName}`) return true;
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
        if (pair.nameInput && !(pair.nameInput.value || '').trim()) setReactInputValue(pair.nameInput, connectorName);
        if (pair.descriptionInput && !(pair.descriptionInput.value || '').trim() && connectorDescription) {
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

    if (hasExistingConnector(connectorName, mcpURL)) {
      return { status: 'already_connected' };
    }

    let formContainer = topVisibleDialog() || document;
    let inputs = findConnectorInputs(formContainer, false);

    if (!inputs.urlInput) {
      const trigger = await waitUntil(() => {
        const dialog = topVisibleDialog();
        return (dialog && (queryFirstVisible(dialog, config?.triggerSelectors) || findButtonByKeywords(dialog, config?.triggerKeywords)))
          || queryFirstVisible(document, config?.triggerSelectors)
          || findButtonByKeywords(document, config?.triggerKeywords);
      }, Math.min(maxWait, 8000));

      if (!trigger) {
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

    if (inputs.nameInput) setReactInputValue(inputs.nameInput, connectorName);
    if (inputs.descriptionInput && connectorDescription) setReactInputValue(inputs.descriptionInput, connectorDescription);
    setReactInputValue(inputs.urlInput, mcpURL);
    await delay(150);
    selectNoAuthIfPresent(formContainer);
    await delay(150);

    // Claude 2-step wizard: Step 1 only has URL + Continue ("Checking the server…") -> wait for Step 2.
    const continueBtn = queryFirstVisible(formContainer, config?.continueButtonSelectors);
    if (continueBtn) {
      activateElement(continueBtn);
      await delay(400);
      await waitUntil(() => {
        const dialog = topVisibleDialog();
        if (!dialog) return true;
        const stillStep1 = queryFirstVisible(dialog, config?.urlInputSelectors);
        if (!stillStep1) return true;
        const nameOnStep2 = queryFirstVisible(dialog, config?.nameInputSelectors);
        return Boolean(nameOnStep2);
      }, 10000);
      const nextDialog = topVisibleDialog();
      if (!nextDialog) return { status: 'connected' };
      formContainer = nextDialog;
      const step2Inputs = findConnectorInputs(formContainer, false);
      if (step2Inputs.nameInput && !(step2Inputs.nameInput.value || '').trim()) {
        setReactInputValue(step2Inputs.nameInput, connectorName);
      }
      await delay(150);
    }

    // Pause cleanly when an unchecked consent/risk checkbox is present (e.g. ChatGPT "I understand and want to continue").
    const checkboxes = Array.from(formContainer.querySelectorAll('input[type="checkbox"], [role="checkbox"]')).filter(isVisible);
    const uncheckedBox = checkboxes.find((box) => box.checked !== true && box.getAttribute('aria-checked') !== 'true');
    if (uncheckedBox) {
      try { uncheckedBox.scrollIntoView({ block: 'center', behavior: 'smooth' }); } catch (_) {}
      return { status: 'awaiting_confirmation' };
    }

    const submitButton = findButtonByKeywords(formContainer, config?.submitButtonKeywords, 'button')
      || formContainer.querySelector('button[type="submit"]');
    if (!submitButton || !isVisible(submitButton)) {
      return { status: 'awaiting_confirmation' };
    }

    activateElement(submitButton);
    return { status: 'connected' };
    """
}
