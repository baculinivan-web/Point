import BrowserCore
import Foundation

public struct SideAppContextButtonConfig: Equatable, Sendable {
    public let providerID: String
    public let providerName: String
    public let label: String
    public let selectionLabel: String
    public let sendingLabel: String
    public let sentLabel: String
    public let copiedLabel: String
    public let dismissLabel: String

    public init(
        providerID: String,
        providerName: String,
        label: String,
        selectionLabel: String,
        sendingLabel: String,
        sentLabel: String,
        copiedLabel: String,
        dismissLabel: String
    ) {
        self.providerID = providerID
        self.providerName = providerName
        self.label = label
        self.selectionLabel = selectionLabel
        self.sendingLabel = sendingLabel
        self.sentLabel = sentLabel
        self.copiedLabel = copiedLabel
        self.dismissLabel = dismissLabel
    }

    public var jsArguments: [String: Any] {
        [
            "providerID": providerID,
            "providerName": providerName,
            "label": label,
            "selectionLabel": selectionLabel,
            "sendingLabel": sendingLabel,
            "sentLabel": sentLabel,
            "copiedLabel": copiedLabel,
            "dismissLabel": dismissLabel
        ]
    }
}

public enum SideAppContextInjectionResult: Equatable, Sendable {
    case inserted(strategy: String, matchedSelector: String?)
    case fallbackRequired(reason: String)
}

/// Manages the isolated in-page Shadow DOM button and context extraction script.
/// Runs only in the main frame inside a dedicated `WKContentWorld`.
public enum SideAppContextScript {
    public static let handlerName = "pointSideAppContext"
    public static let contentWorldName = "PointSideAppContext"
    public static let hostElementID = "__point_side_app_context_host"

    public static let mountCallScript = """
    return window.__pointSideAppContext?.mount(config) ?? false;
    """

    public static let unmountCallScript = """
    return window.__pointSideAppContext?.unmount() ?? false;
    """

    public static let feedbackCallScript = """
    return window.__pointSideAppContext?.setFeedback(state, label) ?? false;
    """

    public static let extractContextCallScript = """
    return window.__pointSideAppContext?.extractContext(maxSelectionLength, maxMainTextLength) ?? null;
    """

    public static let bootstrapScript: String = """
    (() => {
      if (window.top !== window.self) return;
      if (window.__pointSideAppContextInstalled) return;
      window.__pointSideAppContextInstalled = true;

      const HOST_ID = '\(hostElementID)';
      const HANDLER_NAME = '\(handlerName)';
      const EXCLUDED_TAGS = new Set([
        'SCRIPT', 'STYLE', 'NOSCRIPT', 'SVG', 'IFRAME',
        'TEMPLATE', 'HEAD', 'META', 'LINK', 'AUDIO', 'VIDEO', 'CANVAS'
      ]);
      const CHROME_TAGS = new Set(['NAV', 'FOOTER', 'ASIDE']);
      const BLOCK_TAGS = new Set([
        'P', 'DIV', 'SECTION', 'ARTICLE', 'MAIN', 'HEADER', 'LI',
        'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'BLOCKQUOTE', 'PRE', 'TR', 'BR'
      ]);

      let currentConfig = null;
      let dismissedForPage = false;
      let hostEl = null;
      let shadowRoot = null;
      let actionBtn = null;
      let labelSpan = null;
      let iconSpan = null;
      let dismissBtn = null;
      let feedbackTimer = null;
      let selectionListenerInstalled = false;

      const sparkleSVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M12 2L14.4 9.2L21.5 11.5L14.4 13.8L12 21L9.6 13.8L2.5 11.5L9.6 9.2L12 2Z" fill="currentColor"/></svg>';
      const checkSVG = '<svg width="14" height="14" viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M20 6L9 17L4 12" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>';
      const closeSVG = '<svg width="10" height="10" viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M18 6L6 18M6 6L18 18" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></svg>';

      const hasSelection = () => {
        try {
          const text = window.getSelection()?.toString()?.trim() || '';
          return text.length > 0;
        } catch (_) {
          return false;
        }
      };

      const extractMainText = (maxLength) => {
        const root = document.querySelector('article, main, [role="main"]') || document.body;
        if (!root) return '';
        const chunks = [];
        let length = 0;

        const walker = document.createTreeWalker(
          root,
          NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT,
          {
            acceptNode(node) {
              if (node.nodeType === Node.ELEMENT_NODE) {
                const el = node;
                if (el.id === HOST_ID || el.hasAttribute('data-point-side-app')) {
                  return NodeFilter.FILTER_REJECT;
                }
                if (EXCLUDED_TAGS.has(el.tagName)) return NodeFilter.FILTER_REJECT;
                if (el !== root && CHROME_TAGS.has(el.tagName)) return NodeFilter.FILTER_REJECT;
                if (el.hidden || el.getAttribute('aria-hidden') === 'true') {
                  return NodeFilter.FILTER_REJECT;
                }
                try {
                  const style = window.getComputedStyle(el);
                  if (style && (style.display === 'none' || style.visibility === 'hidden')) {
                    return NodeFilter.FILTER_REJECT;
                  }
                } catch (_) {}
                return NodeFilter.FILTER_ACCEPT;
              }
              return NodeFilter.FILTER_ACCEPT;
            }
          }
        );

        let node;
        while ((node = walker.nextNode())) {
          if (length >= maxLength) break;
          if (node.nodeType === Node.ELEMENT_NODE) {
            if (BLOCK_TAGS.has(node.tagName) && chunks.length > 0 && chunks[chunks.length - 1] !== '\\n') {
              chunks.push('\\n');
              length += 1;
            }
            continue;
          }
          const raw = (node.nodeValue || '').replace(/\\s+/g, ' ').trim();
          if (!raw) continue;
          if (chunks.length > 0 && chunks[chunks.length - 1] !== '\\n') {
            chunks.push(' ');
            length += 1;
          }
          chunks.push(raw);
          length += raw.length;
        }

        return chunks.join('').replace(/\\n{3,}/g, '\\n\\n').trim().slice(0, maxLength);
      };

      const extractContext = (maxSelectionLength = 8000, maxMainTextLength = 12000) => {
        let selectedText = '';
        try {
          selectedText = (window.getSelection()?.toString() || '').trim().slice(0, maxSelectionLength);
        } catch (_) {}
        const metaEl = document.querySelector('meta[name="description"], meta[property="og:description"]');
        const metaDescription = (metaEl?.getAttribute('content') || '').trim().slice(0, 500);
        return {
          title: (document.title || '').trim(),
          url: window.location.href || '',
          selectedText,
          mainText: extractMainText(maxMainTextLength),
          metaDescription
        };
      };

      const updateButtonLabel = () => {
        if (!currentConfig || !labelSpan || !iconSpan || feedbackTimer) return;
        labelSpan.textContent = hasSelection()
          ? (currentConfig.selectionLabel || currentConfig.label)
          : currentConfig.label;
        iconSpan.innerHTML = sparkleSVG;
        if (hostEl) hostEl.dataset.pointState = 'idle';
      };

      const onSelectionChange = () => {
        if (hostEl && hostEl.isConnected && currentConfig && !feedbackTimer) {
          updateButtonLabel();
        }
      };

      const ensureHost = () => {
        if (hostEl && hostEl.isConnected) return true;
        const container = document.documentElement || document.body;
        if (!container) return false;

        const existing = document.getElementById(HOST_ID);
        if (existing) existing.remove();

        hostEl = document.createElement('div');
        hostEl.id = HOST_ID;
        hostEl.setAttribute('data-point-side-app', '1');
        hostEl.style.cssText = [
          'all: initial !important',
          'position: fixed !important',
          'right: 20px !important',
          'bottom: 20px !important',
          'z-index: 2147483647 !important',
          'pointer-events: none !important',
          'display: block !important'
        ].join('; ');

        shadowRoot = hostEl.attachShadow({ mode: 'closed' });
        const style = document.createElement('style');
        style.textContent = `
          :host { all: initial !important; }
          .pill {
            pointer-events: auto;
            display: inline-flex;
            align-items: center;
            gap: 2px;
            border-radius: 999px;
            padding: 3px;
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif;
            background: rgba(255, 255, 255, 0.92);
            color: #141416;
            border: 1px solid rgba(0, 0, 0, 0.12);
            box-shadow: 0 8px 24px rgba(0, 0, 0, 0.16), 0 1px 3px rgba(0, 0, 0, 0.08);
            backdrop-filter: blur(18px);
            -webkit-backdrop-filter: blur(18px);
            transition: transform 0.14s ease, box-shadow 0.14s ease, opacity 0.14s ease;
          }
          .pill:hover {
            transform: translateY(-1px);
            box-shadow: 0 10px 28px rgba(0, 0, 0, 0.22), 0 2px 5px rgba(0, 0, 0, 0.1);
          }
          .action {
            all: unset;
            box-sizing: border-box;
            cursor: pointer;
            display: inline-flex;
            align-items: center;
            gap: 7px;
            padding: 7px 11px 7px 12px;
            border-radius: 999px;
            font-size: 13px;
            font-weight: 560;
            line-height: 1;
            letter-spacing: -0.01em;
            color: inherit;
            user-select: none;
            -webkit-user-select: none;
          }
          .action:hover { background: rgba(0, 0, 0, 0.06); }
          .action:active { transform: scale(0.98); }
          .action:focus-visible { outline: 2px solid #0a84ff; outline-offset: 1px; }
          .icon { display: inline-flex; align-items: center; justify-content: center; color: #0a84ff; }
          .pill[data-state="sent"] .icon { color: #28a745; }
          .dismiss {
            all: unset;
            box-sizing: border-box;
            cursor: pointer;
            display: inline-flex;
            align-items: center;
            justify-content: center;
            width: 24px;
            height: 24px;
            border-radius: 999px;
            color: rgba(20, 20, 22, 0.55);
            margin-right: 2px;
          }
          .dismiss:hover { background: rgba(0, 0, 0, 0.08); color: rgba(20, 20, 22, 0.9); }
          @media (prefers-color-scheme: dark) {
            .pill {
              background: rgba(30, 30, 34, 0.9);
              color: #f5f5f7;
              border-color: rgba(255, 255, 255, 0.15);
              box-shadow: 0 8px 26px rgba(0, 0, 0, 0.44), 0 1px 3px rgba(0, 0, 0, 0.28);
            }
            .action:hover { background: rgba(255, 255, 255, 0.1); }
            .icon { color: #409cff; }
            .pill[data-state="sent"] .icon { color: #30d158; }
            .dismiss { color: rgba(245, 245, 247, 0.55); }
            .dismiss:hover { background: rgba(255, 255, 255, 0.12); color: #ffffff; }
          }
        `;

        const pill = document.createElement('div');
        pill.className = 'pill';
        pill.setAttribute('data-state', 'idle');

        actionBtn = document.createElement('button');
        actionBtn.type = 'button';
        actionBtn.className = 'action';
        iconSpan = document.createElement('span');
        iconSpan.className = 'icon';
        iconSpan.innerHTML = sparkleSVG;
        labelSpan = document.createElement('span');
        actionBtn.appendChild(iconSpan);
        actionBtn.appendChild(labelSpan);

        actionBtn.addEventListener('click', (event) => {
          event.preventDefault();
          event.stopPropagation();
          if (!currentConfig) return;
          const handler = window.webkit?.messageHandlers?.[HANDLER_NAME];
          if (!handler) return;
          if (labelSpan) labelSpan.textContent = currentConfig.sendingLabel || currentConfig.label;
          if (hostEl) hostEl.dataset.pointState = 'sending';
          pill.setAttribute('data-state', 'sending');
          const context = extractContext(8000, 12000);
          handler.postMessage({ type: 'sendContext', ...context });
        });

        dismissBtn = document.createElement('button');
        dismissBtn.type = 'button';
        dismissBtn.className = 'dismiss';
        dismissBtn.innerHTML = closeSVG;
        dismissBtn.addEventListener('click', (event) => {
          event.preventDefault();
          event.stopPropagation();
          dismissedForPage = true;
          unmountInternal();
        });

        pill.appendChild(actionBtn);
        pill.appendChild(dismissBtn);
        shadowRoot.appendChild(style);
        shadowRoot.appendChild(pill);
        container.appendChild(hostEl);
        return true;
      };

      const unmountInternal = () => {
        if (feedbackTimer) {
          window.clearTimeout(feedbackTimer);
          feedbackTimer = null;
        }
        if (selectionListenerInstalled) {
          document.removeEventListener('selectionchange', onSelectionChange);
          selectionListenerInstalled = false;
        }
        if (hostEl) {
          hostEl.remove();
          hostEl = null;
        }
        const stray = document.getElementById(HOST_ID);
        if (stray) stray.remove();
        shadowRoot = null;
        actionBtn = null;
        labelSpan = null;
        iconSpan = null;
        dismissBtn = null;
      };

      window.__pointSideAppContext = {
        mount(config) {
          if (window.top !== window.self) return false;
          if (!config || typeof config !== 'object') {
            unmountInternal();
            currentConfig = null;
            return true;
          }
          const providerChanged = currentConfig?.providerID !== config.providerID;
          if (providerChanged) dismissedForPage = false;
          currentConfig = config;
          if (dismissedForPage) return false;
          if (!ensureHost()) return false;
          hostEl.dataset.pointProvider = String(config.providerID || '');
          if (dismissBtn) {
            dismissBtn.title = config.dismissLabel || '';
            dismissBtn.setAttribute('aria-label', config.dismissLabel || '');
          }
          if (!selectionListenerInstalled) {
            document.addEventListener('selectionchange', onSelectionChange);
            selectionListenerInstalled = true;
          }
          updateButtonLabel();
          return true;
        },
        unmount() {
          currentConfig = null;
          dismissedForPage = false;
          unmountInternal();
          return true;
        },
        setFeedback(state, label) {
          if (!hostEl || !hostEl.isConnected || !labelSpan || !iconSpan) return false;
          if (feedbackTimer) window.clearTimeout(feedbackTimer);
          const pill = shadowRoot?.querySelector('.pill');
          if (pill) pill.setAttribute('data-state', state || 'sent');
          hostEl.dataset.pointState = state || 'sent';
          labelSpan.textContent = label || currentConfig?.sentLabel || '';
          iconSpan.innerHTML = checkSVG;
          feedbackTimer = window.setTimeout(() => {
            feedbackTimer = null;
            if (pill) pill.setAttribute('data-state', 'idle');
            updateButtonLabel();
          }, 1800);
          return true;
        },
        extractContext(maxSelectionLength, maxMainTextLength) {
          return extractContext(maxSelectionLength || 8000, maxMainTextLength || 12000);
        }
      };
    })();
    """
}

/// Injects formatted page context into popular AI chatbot web UIs using
/// provider-specific selectors and a multi-strategy generic DOM fallback.
public enum SideAppChatbotInjector {
    public static let injectScript: String = """
    if (window.top !== window.self) {
      return { inserted: false, strategy: 'none', reason: 'not_main_frame' };
    }
    if (typeof text !== 'string' || text.length === 0) {
      return { inserted: false, strategy: 'none', reason: 'empty_text' };
    }

    const isVisibleEditable = (el) => {
      if (!el || !el.isConnected) return false;
      if (el.disabled || el.readOnly) return false;
      if (el.getAttribute('aria-disabled') === 'true' || el.getAttribute('aria-hidden') === 'true') {
        return false;
      }
      const style = window.getComputedStyle(el);
      if (!style || style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
        return false;
      }
      const tag = el.tagName;
      const isTextControl = tag === 'TEXTAREA' || (tag === 'INPUT' && (!el.type || el.type === 'text' || el.type === 'search'));
      const isEditable = el.isContentEditable || el.getAttribute('contenteditable') === 'true' || el.getAttribute('contenteditable') === '';
      if (!isTextControl && !isEditable) return false;
      const rect = el.getBoundingClientRect();
      return rect.width >= 40 && rect.height >= 14;
    };

    let target = null;
    let matchedSelector = null;

    if (Array.isArray(selectors)) {
      for (const selector of selectors) {
        if (typeof selector !== 'string' || !selector) continue;
        try {
          const matches = document.querySelectorAll(selector);
          for (const el of matches) {
            if (isVisibleEditable(el)) {
              target = el;
              matchedSelector = selector;
              break;
            }
          }
        } catch (_) {}
        if (target) break;
      }
    }

    if (!target) {
      const fallbackQuery = 'textarea, [contenteditable="true"], [contenteditable=""], [role="textbox"]';
      const candidates = Array.from(document.querySelectorAll(fallbackQuery)).filter(isVisibleEditable);
      if (candidates.length > 0) {
        candidates.sort((a, b) => {
          const score = (el) => {
            const rect = el.getBoundingClientRect();
            let points = rect.width * Math.min(rect.height, 240);
            if (el.closest('form')) points += 150000;
            if (el.closest('main')) points += 80000;
            if (el.tagName === 'TEXTAREA' || el.isContentEditable) points += 50000;
            points += Math.max(0, rect.top) * 50;
            return points;
          };
          return score(b) - score(a);
        });
        target = candidates[0];
        matchedSelector = 'fallback:heuristic';
      }
    }

    if (!target) {
      return { inserted: false, strategy: 'none', reason: 'composer_not_found' };
    }

    try { target.scrollIntoView({ block: 'nearest', behavior: 'instant' }); } catch (_) {}
    target.focus();

    const probe = (text.split(/\\r?\\n/).map(line => line.trim()).find(Boolean) || '').slice(0, 24);
    const tag = target.tagName;

    if (tag === 'TEXTAREA' || tag === 'INPUT') {
      const existing = target.value || '';
      const prefix = existing.trim().length > 0 ? (existing.endsWith('\\n') ? '\\n' : '\\n\\n') : '';
      const nextValue = existing + prefix + text;
      const proto = tag === 'TEXTAREA' ? window.HTMLTextAreaElement?.prototype : window.HTMLInputElement?.prototype;
      const descriptor = proto ? Object.getOwnPropertyDescriptor(proto, 'value') : null;
      if (descriptor && typeof descriptor.set === 'function') {
        descriptor.set.call(target, nextValue);
      } else {
        target.value = nextValue;
      }
      try {
        target.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: prefix + text }));
      } catch (_) {
        target.dispatchEvent(new Event('input', { bubbles: true }));
      }
      target.dispatchEvent(new Event('change', { bubbles: true }));
      try { target.setSelectionRange(nextValue.length, nextValue.length); } catch (_) {}
      const ok = !probe || (target.value || '').includes(probe);
      return ok
        ? { inserted: true, strategy: 'native-value-setter', matchedSelector }
        : { inserted: false, strategy: 'native-value-setter', reason: 'value_not_applied' };
    }

    const existingText = (target.innerText || target.textContent || '').trim();
    const payload = existingText.length > 0 ? '\\n\\n' + text : text;

    const moveCaretToEnd = () => {
      const selection = window.getSelection();
      if (!selection) return;
      const range = document.createRange();
      range.selectNodeContents(target);
      range.collapse(false);
      selection.removeAllRanges();
      selection.addRange(range);
    };

    const containsProbe = () => !probe || (target.textContent || '').includes(probe);

    moveCaretToEnd();
    try {
      document.execCommand('insertText', false, payload);
    } catch (_) {}
    if (containsProbe()) {
      return { inserted: true, strategy: 'execCommand-insertText', matchedSelector };
    }

    try {
      moveCaretToEnd();
      const dt = new DataTransfer();
      dt.setData('text/plain', payload);
      const pasteEvent = new ClipboardEvent('paste', {
        clipboardData: dt,
        bubbles: true,
        cancelable: true
      });
      target.dispatchEvent(pasteEvent);
    } catch (_) {}
    if (containsProbe()) {
      return { inserted: true, strategy: 'clipboard-paste-event', matchedSelector };
    }

    try {
      const lines = payload.split('\\n');
      const frag = document.createDocumentFragment();
      for (const line of lines) {
        const p = document.createElement('p');
        if (line.length > 0) p.textContent = line;
        else p.appendChild(document.createElement('br'));
        frag.appendChild(p);
      }
      target.appendChild(frag);
      try {
        target.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: payload }));
      } catch (_) {
        target.dispatchEvent(new Event('input', { bubbles: true }));
      }
      moveCaretToEnd();
    } catch (_) {}

    if (containsProbe()) {
      return { inserted: true, strategy: 'dom-paragraph-fallback', matchedSelector };
    }
    return { inserted: false, strategy: 'contenteditable', reason: 'contenteditable_rejected' };
    """
}
