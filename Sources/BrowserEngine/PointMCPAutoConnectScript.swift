import BrowserCore
import Foundation

public enum PointMCPAutoConnectStatus: Equatable, Sendable {
    case connected
    case alreadyConnected
    case awaitingConfirmation
    case fallbackNeeded(reason: String)
}

/// Modular provider adapters for one-click Remote MCP connector setup inside a Side App `WKWebView`.
public enum PointMCPAutoConnectAdapter {
    public struct Config: Sendable {
        public let providerID: String
        public let connectorName: String
        public let preNavigationSteps: [[String]]
        public let addButtonKeywords: [String]
        public let submitButtonKeywords: [String]
        public let nameInputKeywords: [String]
        public let urlInputKeywords: [String]
        public let authNoneKeywords: [String]
        public let consentKeywords: [String]

        public var jsDictionary: [String: Any] {
            [
                "providerID": providerID,
                "connectorName": connectorName,
                "preNavigationSteps": preNavigationSteps,
                "addButtonKeywords": addButtonKeywords,
                "submitButtonKeywords": submitButtonKeywords,
                "nameInputKeywords": nameInputKeywords,
                "urlInputKeywords": urlInputKeywords,
                "authNoneKeywords": authNoneKeywords,
                "consentKeywords": consentKeywords
            ]
        }
    }

    public static func config(
        for provider: SideAppAIProvider,
        connectorName: String = "Point"
    ) -> Config? {
        switch provider {
        case .claude:
            Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                preNavigationSteps: [],
                addButtonKeywords: [
                    "add custom connector",
                    "custom connector",
                    "+ add",
                    "add connector",
                    "добавить коннектор",
                    "пользовательский коннектор"
                ],
                submitButtonKeywords: ["add", "connect", "save", "добавить", "подключить", "сохранить"],
                nameInputKeywords: ["name", "connector name", "название", "имя"],
                urlInputKeywords: ["remote mcp server url", "remote mcp", "server url", "url", "https://", "ссылка"],
                authNoneKeywords: ["no sign-in", "no authentication", "none", "без входа"],
                consentKeywords: ["trust", "understand", "agree", "consent", "подтверждаю", "доверяю"]
            )
        case .chatgpt:
            Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                preNavigationSteps: [],
                addButtonKeywords: [
                    "add custom mcp server",
                    "create an mcp app",
                    "new connector",
                    "create",
                    "add connector",
                    "add mcp",
                    "создать",
                    "добавить mcp"
                ],
                submitButtonKeywords: ["create", "connect", "add", "save", "создать", "подключить", "добавить"],
                nameInputKeywords: ["name", "app name", "connector name", "название"],
                urlInputKeywords: ["mcp server url", "server url", "url", "https://", "ссылка"],
                authNoneKeywords: ["no authentication", "no auth", "none", "без аутентификации"],
                consentKeywords: ["trust", "i trust", "understand", "agree", "доверяю", "подтверждаю"]
            )
        case .perplexity:
            Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                preNavigationSteps: [
                    ["plugins", "connectors", "плагины"],
                    ["add custom", "добавить"],
                    ["add mcp connector", "mcp connector"],
                    ["remote", "удалённый"]
                ],
                addButtonKeywords: [
                    "add mcp connector",
                    "add custom",
                    "add connector",
                    "добавить"
                ],
                submitButtonKeywords: ["add as plugin", "add", "connect", "save", "добавить", "подключить"],
                nameInputKeywords: ["name", "server name", "connector name", "название"],
                urlInputKeywords: ["mcp server url", "server url", "url", "endpoint", "https://"],
                authNoneKeywords: ["none", "no auth", "no authentication", "нет"],
                consentKeywords: ["understand", "risks", "trust", "agree", "подтверждаю", "доверяю"]
            )
        case .mistral:
            Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                preNavigationSteps: [
                    ["intelligence", "интеллект"],
                    ["connectors", "коннекторы"],
                    ["+ add connector", "add connector", "добавить коннектор"],
                    ["custom mcp connector", "custom mcp"]
                ],
                addButtonKeywords: [
                    "+ add connector",
                    "add connector",
                    "custom mcp connector",
                    "добавить коннектор"
                ],
                submitButtonKeywords: ["save", "connect", "add", "create", "сохранить", "подключить", "добавить"],
                nameInputKeywords: ["connector name", "name", "название"],
                urlInputKeywords: ["connector server url", "server url", "endpoint", "url", "https://"],
                authNoneKeywords: ["none", "no auth", "no authentication", "нет"],
                consentKeywords: ["trust", "agree", "understand", "доверяю", "подтверждаю"]
            )
        case .gemini:
            Config(
                providerID: provider.rawValue,
                connectorName: connectorName,
                preNavigationSteps: [
                    ["connected apps", "custom apps", "подключённые приложения"]
                ],
                addButtonKeywords: [
                    "+ custom",
                    "add a custom app",
                    "add custom app",
                    "add custom",
                    "добавить"
                ],
                submitButtonKeywords: ["add", "connect", "save", "добавить", "подключить", "сохранить"],
                nameInputKeywords: ["name", "app name", "название"],
                urlInputKeywords: ["mcp server url", "server url", "url", "https://"],
                authNoneKeywords: ["no auth", "no authentication", "none", "public"],
                consentKeywords: ["trust", "agree", "understand", "allow", "доверяю", "разрешить"]
            )
        case .deepseek, .grok, .copilot:
            nil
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
      if (setter) {
        setter.call(input, value);
      } else {
        input.value = value;
      }
      try {
        input.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: value }));
      } catch (_) {
        input.dispatchEvent(new Event('input', { bubbles: true }));
      }
      input.dispatchEvent(new Event('change', { bubbles: true }));
    };

    const hasExistingConnector = (connectorName, targetURL) => {
      const targetName = norm(connectorName);
      const targetNormURL = norm(targetURL);
      const items = document.querySelectorAll('[role="listitem"], li, tr, [data-testid*="connector"], [class*="connector"], section, div');
      for (const el of items) {
        if (el.closest('[role="dialog"], form')) continue;
        const text = norm(el.textContent);
        if (!text || text.length > 400) continue;
        if (targetNormURL && text.includes(targetNormURL)) return true;
        if (text === targetName) return true;
      }
      return false;
    };

    const isSearchInput = (el) => {
      if ((el.type || '').toLowerCase() === 'search') return true;
      if (el.getAttribute('role') === 'searchbox') return true;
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

    const findButtonByKeywords = (root, keywords) => {
      const normalizedKeywords = (keywords || []).map(norm).filter(Boolean);
      const candidates = Array.from(
        root.querySelectorAll('button, [role="button"], [role="tab"], [role="menuitem"], a')
      ).filter(isVisible);
      // Prefer exact matches over substring matches so "Add custom connector" beats "+ Add".
      for (const keyword of normalizedKeywords) {
        for (const el of candidates) {
          const text = norm(el.textContent || '');
          const aria = norm(el.getAttribute('aria-label') || '');
          if (text === keyword || aria === keyword) return el;
        }
      }
      for (const keyword of normalizedKeywords) {
        for (const el of candidates) {
          const haystack = norm((el.textContent || '') + ' ' + (el.getAttribute('aria-label') || ''));
          if (haystack && haystack.length <= 120 && haystack.includes(keyword)) {
            return el;
          }
        }
      }
      return null;
    };

    const findButtonPrioritizingDialog = (keywords) => {
      const dialog = topVisibleDialog();
      if (dialog) {
        const inside = findButtonByKeywords(dialog, keywords);
        if (inside) return inside;
      }
      return findButtonByKeywords(document, keywords);
    };

    const findConnectorInputs = (root, nameKeywords, urlKeywords, allowPositionalFallback = false) => {
      const inputs = Array.from(
        root.querySelectorAll('input:not([type="hidden"]):not([type="checkbox"]):not([type="radio"]):not([type="submit"]), textarea')
      ).filter((el) => isVisible(el) && !el.readOnly && !isSearchInput(el));
      if (inputs.length === 0) return { nameInput: null, urlInput: null };

      const matchByKeywords = (list, keywords) => {
        const norms = (keywords || []).map(norm).filter(Boolean);
        for (const input of list) {
          const meta = labelTextForInput(input);
          if (norms.some((kw) => meta.includes(kw))) return input;
        }
        return null;
      };

      let urlInput = inputs.find((el) => (el.type || '').toLowerCase() === 'url')
        || matchByKeywords(inputs, urlKeywords);
      let nameInput = matchByKeywords(inputs.filter((el) => el !== urlInput), nameKeywords);

      // Only use positional fallback after we explicitly opened a connector dialog with >= 2 non-search inputs.
      if (!urlInput && allowPositionalFallback && inputs.length >= 2) {
        nameInput = nameInput || inputs[0];
        urlInput = inputs.find((el) => el !== nameInput) || null;
      }
      return { nameInput, urlInput };
    };

    const installAutoFillWatcher = () => {
      try { window.__pointMCPAutoFillCleanup?.(); } catch (_) {}
      let done = false;
      const tryFill = () => {
        if (done) return;
        const container = topVisibleDialog() || document;
        const pair = findConnectorInputs(container, config?.nameInputKeywords, config?.urlInputKeywords, false);
        if (!pair.urlInput) return;
        if ((pair.urlInput.value || '').trim() === mcpURL) {
          done = true;
          cleanup();
          return;
        }
        if (pair.nameInput && !(pair.nameInput.value || '').trim()) {
          setReactInputValue(pair.nameInput, connectorName);
        }
        setReactInputValue(pair.urlInput, mcpURL);
        if (Array.isArray(config?.authNoneKeywords) && config.authNoneKeywords.length > 0) {
          const authOption = findButtonByKeywords(container, config.authNoneKeywords);
          if (authOption && authOption.tagName !== 'A') {
            try { authOption.click(); } catch (_) {}
          }
        }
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
      if (document.body) {
        observer.observe(document.body, { childList: true, subtree: true });
      }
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
    const maxWait = typeof timeoutMs === 'number' ? timeoutMs : 10000;

    // Wait for document ready and SPA interactive elements.
    await waitUntil(
      () => (document.readyState === 'complete' || document.readyState === 'interactive')
        && document.querySelectorAll('button, [role="button"], input, a').length > 0,
      maxWait
    );

    if (hasExistingConnector(connectorName, mcpURL)) {
      return { status: 'already_connected' };
    }

    let formContainer = topVisibleDialog() || document;
    let inputs = findConnectorInputs(formContainer, config?.nameInputKeywords, config?.urlInputKeywords, false);

    if (!inputs.urlInput && Array.isArray(config?.preNavigationSteps)) {
      for (const stepKeywords of config.preNavigationSteps) {
        const container = topVisibleDialog() || document;
        const alreadyOpen = findConnectorInputs(container, config?.nameInputKeywords, config?.urlInputKeywords, false);
        if (alreadyOpen.urlInput) {
          formContainer = container;
          inputs = alreadyOpen;
          break;
        }
        const stepButton = await waitUntil(
          () => findButtonPrioritizingDialog(stepKeywords),
          Math.min(maxWait, 4000)
        );
        if (!stepButton) continue;
        try { stepButton.scrollIntoView({ block: 'center', behavior: 'instant' }); } catch (_) {}
        stepButton.click();
        await delay(450);
        if (hasExistingConnector(connectorName, mcpURL)) {
          return { status: 'already_connected' };
        }
      }
      formContainer = topVisibleDialog() || document;
      inputs = findConnectorInputs(formContainer, config?.nameInputKeywords, config?.urlInputKeywords, false);
    }

    if (!inputs.urlInput) {
      const addButton = await waitUntil(
        () => findButtonPrioritizingDialog(config?.addButtonKeywords),
        Math.min(maxWait, 8000)
      );
      if (!addButton) {
        installAutoFillWatcher();
        return { status: 'fallback', reason: 'add_button_not_found' };
      }
      try { addButton.scrollIntoView({ block: 'center', behavior: 'instant' }); } catch (_) {}
      addButton.click();
      const found = await waitUntil(() => {
        const container = topVisibleDialog() || document;
        const pair = findConnectorInputs(container, config?.nameInputKeywords, config?.urlInputKeywords, true);
        return pair.urlInput ? { container, pair } : null;
      }, Math.min(maxWait, 6000));
      if (!found) {
        installAutoFillWatcher();
        return { status: 'fallback', reason: 'connector_form_not_found' };
      }
      formContainer = found.container;
      inputs = found.pair;
    }

    if (inputs.nameInput) {
      setReactInputValue(inputs.nameInput, connectorName);
    }
    if (!inputs.urlInput) {
      return { status: 'fallback', reason: 'url_input_not_found' };
    }
    setReactInputValue(inputs.urlInput, mcpURL);
    await delay(150);

    // Prefer "No authentication" / "None" if an explicit auth option is visible.
    if (Array.isArray(config?.authNoneKeywords) && config.authNoneKeywords.length > 0) {
      const authOption = findButtonByKeywords(formContainer, config.authNoneKeywords);
      if (authOption && authOption.tagName !== 'A') {
        try { authOption.click(); await delay(100); } catch (_) {}
      }
    }

    // If a trust/consent checkbox is present and unchecked, pause right there so the user explicitly consents.
    const checkboxes = Array.from(formContainer.querySelectorAll('input[type="checkbox"], [role="checkbox"]')).filter(isVisible);
    const hasUncheckedConsent = checkboxes.some((box) => {
      const checked = box.checked === true || box.getAttribute('aria-checked') === 'true';
      return !checked;
    });
    if (hasUncheckedConsent) {
      try { checkboxes[0].scrollIntoView({ block: 'center', behavior: 'smooth' }); } catch (_) {}
      return { status: 'awaiting_confirmation' };
    }

    const submitButton = findButtonByKeywords(formContainer, config?.submitButtonKeywords)
      || formContainer.querySelector('button[type="submit"]');
    if (!submitButton || !isVisible(submitButton)) {
      return { status: 'awaiting_confirmation' };
    }

    submitButton.click();
    return { status: 'connected' };
    """
}
