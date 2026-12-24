import BrowserCore
@testable import BrowserEngine
import Foundation
import Testing
import WebKit

@Suite("Side App context bridge & chatbot injection")
@MainActor
struct SideAppContextBridgeTests {
    @Test("Shadow DOM button mounts only in main frame, skips iframes, and cleans up on unmount")
    func shadowButtonLifecycleAndIframeGuard() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent())
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 900, height: 600)

        let html = """
        <!doctype html>
        <html>
          <head><title>Main Page</title></head>
          <body>
            <main><p>Main content</p></main>
            <iframe id="child" srcdoc="<!doctype html><html><body><p>Nested</p></body></html>"></iframe>
          </body>
        </html>
        """
        try await loadHTML(html, baseURL: URL(string: "https://example.com/page")!, in: session.webView)

        let config = SideAppContextButtonConfig(
            providerID: SideAppAIProvider.chatgpt.rawValue,
            providerName: "ChatGPT",
            label: "Send to ChatGPT",
            selectionLabel: "Send selection to ChatGPT",
            sendingLabel: "Sending…",
            sentLabel: "Sent",
            copiedLabel: "Copied",
            dismissLabel: "Hide"
        )
        session.setSideAppContextButton(config)
        try await Task.sleep(for: .milliseconds(120))

        let mainProvider = try await session.webView.evaluateJavaScript(
            "document.getElementById('\(SideAppContextScript.hostElementID)')?.dataset?.pointProvider || ''"
        ) as? String
        #expect(mainProvider == "chatgpt")

        // Closed shadow root must not be exposed to page scripts.
        let exposedShadow = try await session.webView.evaluateJavaScript(
            "document.getElementById('\(SideAppContextScript.hostElementID)')?.shadowRoot === null"
        ) as? Bool
        #expect(exposedShadow == true)

        // Nested iframe must not contain the button host.
        let iframeHasHost = try await session.webView.evaluateJavaScript(
            "Boolean(document.getElementById('child')?.contentDocument?.getElementById('\(SideAppContextScript.hostElementID)'))"
        ) as? Bool
        #expect(iframeHasHost == false)

        // Switching off removes the host completely.
        session.setSideAppContextButton(nil)
        try await Task.sleep(for: .milliseconds(120))
        let stillExists = try await session.webView.evaluateJavaScript(
            "Boolean(document.getElementById('\(SideAppContextScript.hostElementID)'))"
        ) as? Bool
        #expect(stillExists == false)
    }

    @Test("Extracts title, URL, meta description, selection, and cleaned main text")
    func extractsCleanedPageContext() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent())
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 900, height: 600)

        let html = """
        <!doctype html>
        <html>
          <head>
            <title>Point Side Apps Guide</title>
            <meta name="description" content="How Side Apps work in Point.">
          </head>
          <body>
            <nav>Navigation noise</nav>
            <article>
              <h1>Side Apps</h1>
              <p id="lead">Open AI chats directly beside your tabs.</p>
              <script>window.__ignored = true;</script>
            </article>
            <footer>Footer noise</footer>
          </body>
        </html>
        """
        try await loadHTML(html, baseURL: URL(string: "https://example.com/guide")!, in: session.webView)
        _ = try await session.webView.evaluateJavaScript("""
            (() => {
              const range = document.createRange();
              range.selectNodeContents(document.getElementById('lead'));
              const sel = window.getSelection();
              sel.removeAllRanges();
              sel.addRange(range);
            })()
        """)

        let context = await session.extractSideAppPageContext()
        #expect(context?.title == "Point Side Apps Guide")
        #expect(context?.url.absoluteString == "https://example.com/guide")
        #expect(context?.metaDescription == "How Side Apps work in Point.")
        #expect(context?.selectedText == "Open AI chats directly beside your tabs.")
        #expect(context?.mainText?.contains("Side Apps") == true)
        #expect(context?.mainText?.contains("Navigation noise") == false)
        #expect(context?.mainText?.contains("Footer noise") == false)
    }

    @Test("Injects prompt into provider-specific contenteditable and textarea composers")
    func injectsIntoSupportedChatbotAdapters() async throws {
        let session = WebEngineSession(
            tabID: TabID(),
            websiteDataStore: .nonPersistent(),
            isSideApp: true
        )
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 480, height: 700)

        // 1. ChatGPT ProseMirror contenteditable
        let chatGPTHTML = """
        <!doctype html>
        <html><body>
          <form><div id="prompt-textarea" class="ProseMirror" contenteditable="true" style="width:360px;height:60px;"></div></form>
        </body></html>
        """
        try await loadHTML(chatGPTHTML, baseURL: URL(string: "https://chatgpt.com")!, in: session.webView)
        let chatGPTResult = await session.injectSideAppPrompt("Page title: Swift\nURL: https://swift.org", provider: .chatgpt)
        if case let .inserted(_, selector) = chatGPTResult {
            #expect(selector == "#prompt-textarea")
        } else {
            Issue.record("Expected insertion for ChatGPT, got \(chatGPTResult)")
        }
        let chatGPTText = try await session.webView.evaluateJavaScript(
            "document.getElementById('prompt-textarea').textContent"
        ) as? String
        #expect(chatGPTText?.contains("Page title: Swift") == true)

        // 2. Perplexity textarea with native value setter & input event
        let perplexityHTML = """
        <!doctype html>
        <html><body>
          <form><textarea id="ask-input" style="width:360px;height:60px;"></textarea></form>
          <script>
            window.__inputFired = false;
            document.getElementById('ask-input').addEventListener('input', () => { window.__inputFired = true; });
          </script>
        </body></html>
        """
        try await loadHTML(perplexityHTML, baseURL: URL(string: "https://www.perplexity.ai")!, in: session.webView)
        let perplexityResult = await session.injectSideAppPrompt("Page title: Point", provider: .perplexity)
        if case let .inserted(strategy, selector) = perplexityResult {
            #expect(strategy == "native-value-setter")
            #expect(selector == "#ask-input")
        } else {
            Issue.record("Expected insertion for Perplexity, got \(perplexityResult)")
        }
        let perplexityValue = try await session.webView.evaluateJavaScript("document.getElementById('ask-input').value") as? String
        let inputFired = try await session.webView.evaluateJavaScript("window.__inputFired") as? Bool
        #expect(perplexityValue == "Page title: Point")
        #expect(inputFired == true)
    }

    @Test("Falls back to heuristic composer when DOM changes, and reports fallbackRequired when absent")
    func genericFallbackAndMissingComposer() async throws {
        let session = WebEngineSession(
            tabID: TabID(),
            websiteDataStore: .nonPersistent(),
            isSideApp: true
        )
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 480, height: 700)

        // Changed DOM without known Claude selectors, but has a visible textarea inside <main><form>.
        let redesignedHTML = """
        <!doctype html>
        <html><body>
          <main><form><textarea class="brand-new-composer" style="width:360px;height:80px;"></textarea></form></main>
        </body></html>
        """
        try await loadHTML(redesignedHTML, baseURL: URL(string: "https://claude.ai/new")!, in: session.webView)
        let heuristicResult = await session.injectSideAppPrompt("Redesigned fallback test", provider: .claude)
        if case let .inserted(_, selector) = heuristicResult {
            #expect(selector == "fallback:heuristic")
        } else {
            Issue.record("Expected heuristic fallback insertion, got \(heuristicResult)")
        }

        // Page with no editable input (e.g. sign-in landing screen) must request clipboard fallback.
        let noInputHTML = "<!doctype html><html><body><h1>Please sign in</h1></body></html>"
        try await loadHTML(noInputHTML, baseURL: URL(string: "https://claude.ai/login")!, in: session.webView)
        let missingResult = await session.injectSideAppPrompt("Context", provider: .claude)
        #expect(missingResult == .fallbackRequired(reason: "composer_not_found"))
    }

    private func loadHTML(_ html: String, baseURL: URL, in webView: WKWebView) async throws {
        let watcher = NavigationFinishWatcher()
        let previousDelegate = webView.navigationDelegate
        webView.navigationDelegate = watcher
        defer { webView.navigationDelegate = previousDelegate }
        webView.loadHTMLString(html, baseURL: baseURL)
        try await watcher.waitUntilFinished()
    }
}

@MainActor
private final class NavigationFinishWatcher: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, any Error>?
    private var finished = false

    func waitUntilFinished() async throws {
        if finished { return }
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finished = true
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}
