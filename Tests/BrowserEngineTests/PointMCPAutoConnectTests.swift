import BrowserCore
@testable import BrowserEngine
import Foundation
import Testing
import WebKit

@Suite("Point MCP auto-connect and readable content extraction")
@MainActor
struct PointMCPAutoConnectTests {
    @Test("Auto-connect opens custom connector form, fills Name & URL, and submits")
    func autoConnectClaudeFlow() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent(), isSideApp: true)
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 640, height: 720)

        let html = """
        <!doctype html>
        <html><body>
          <h1>Connectors</h1>
          <ul id="connector-list"></ul>
          <button id="open-btn" type="button">Add custom connector</button>
          <div id="modal" role="dialog" style="display:none;">
            <label for="c-name">Connector name</label>
            <input id="c-name" type="text" placeholder="Name" style="width:240px;height:30px;">
            <label for="c-url">Remote MCP server URL</label>
            <input id="c-url" type="url" placeholder="https://..." style="width:240px;height:30px;">
            <button id="submit-btn" type="button">Add</button>
          </div>
          <script>
            window.__submitted = null;
            document.getElementById('open-btn').addEventListener('click', () => {
              document.getElementById('modal').style.display = 'block';
            });
            document.getElementById('submit-btn').addEventListener('click', () => {
              const name = document.getElementById('c-name').value;
              const url = document.getElementById('c-url').value;
              window.__submitted = { name, url };
              document.getElementById('modal').style.display = 'none';
              const li = document.createElement('li');
              li.textContent = name;
              document.getElementById('connector-list').appendChild(li);
            });
          </script>
        </body></html>
        """
        try await loadHTML(html, baseURL: URL(string: "https://claude.ai/settings/connectors")!, in: session.webView)

        let mcpURL = URL(string: "https://relay.point.dev/m/" + String(repeating: "a", count: 43))!
        let status = await session.runMCPAutoConnect(provider: .claude, mcpURL: mcpURL, timeoutMilliseconds: 2_500)
        #expect(status == .connected(verified: true))

        let submittedName = try await session.webView.evaluateJavaScript("window.__submitted?.name") as? String
        let submittedURL = try await session.webView.evaluateJavaScript("window.__submitted?.url") as? String
        #expect(submittedName == "Point")
        #expect(submittedURL == mcpURL.absoluteString)
    }

    @Test("Auto-connect handles Claude live /plugins/yours Radix dropdown and 2-step custom connector wizard")
    func autoConnectClaudeLiveTwoStepWizard() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent(), isSideApp: true)
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 640, height: 720)

        let html = """
        <!doctype html>
        <html><body>
          <ul id="plugin-list"></ul>
          <button id="add-btn" type="button" data-testid="list-add" aria-label="Add">+</button>
          <div id="menu" style="display:none;">
            <div role="menuitem" data-testid="plugins-add-connector">Add custom connector</div>
          </div>
          <div id="modal" role="dialog" style="display:none;width:420px;height:300px;">
            <div id="step1">
              <label for="c-url">Server URL</label>
              <input id="c-url" data-testid="custom-connector-url" type="url" value="" placeholder="https://mcp.example.com/mcp" style="width:280px;height:30px;">
              <button id="cont-btn" data-testid="custom-connector-continue" type="button" disabled>Continue</button>
            </div>
            <div id="step2" style="display:none;">
              <div>Server URL</div>
              <p id="step2-url-text"></p>
              <div>Name</div>
              <div><input id="c-name" type="text" value="Baculinivan MCP" style="width:280px;height:30px;"></div>
              <div>Sign-in method</div>
              <button id="sign-in-dropdown" type="button" aria-haspopup="listbox">No sign-in Detected</button>
              <button id="extra-header-btn" type="button">+ Add extra header</button>
              <button id="finish-btn" type="button">Add</button>
              <button id="back-btn" type="button">Back</button>
            </div>
          </div>
          <script>
            window.__wizard = null;
            window.__dropdownOpened = false;
            document.getElementById('sign-in-dropdown').addEventListener('click', () => {
              window.__dropdownOpened = true;
            });
            document.getElementById('c-url').addEventListener('input', (e) => {
              document.getElementById('cont-btn').disabled = !e.target.value.startsWith('https://');
            });
            document.getElementById('add-btn').addEventListener('pointerdown', () => {
              document.getElementById('menu').style.display = 'block';
            });
            document.querySelector('[data-testid="plugins-add-connector"]').addEventListener('click', () => {
              document.getElementById('menu').style.display = 'none';
              document.getElementById('modal').style.display = 'block';
            });
            document.getElementById('cont-btn').addEventListener('click', () => {
              const btn = document.getElementById('cont-btn');
              btn.disabled = true;
              btn.textContent = 'Checking the server…';
              setTimeout(() => {
                document.getElementById('step2-url-text').textContent = document.getElementById('c-url').value;
                document.getElementById('step1').style.display = 'none';
                document.getElementById('step2').style.display = 'block';
              }, 350);
            });
            document.getElementById('finish-btn').addEventListener('click', () => {
              const url = document.getElementById('c-url').value;
              const name = document.getElementById('c-name').value;
              window.__wizard = { url, name };
              document.getElementById('modal').style.display = 'none';
              const li = document.createElement('li');
              li.textContent = name;
              document.getElementById('plugin-list').appendChild(li);
            });
          </script>
        </body></html>
        """
        try await loadHTML(html, baseURL: URL(string: "https://claude.ai/plugins/yours")!, in: session.webView)

        let mcpURL = URL(string: "https://relay.point.dev/m/" + String(repeating: "c", count: 43))!
        let status = await session.runMCPAutoConnect(provider: .claude, mcpURL: mcpURL, timeoutMilliseconds: 2_500)
        #expect(status == .connected(verified: true))

        let submittedURL = try await session.webView.evaluateJavaScript("window.__wizard?.url") as? String
        let submittedName = try await session.webView.evaluateJavaScript("window.__wizard?.name") as? String
        let dropdownOpened = try await session.webView.evaluateJavaScript("window.__dropdownOpened") as? Bool
        #expect(submittedURL == mcpURL.absoluteString)
        #expect(submittedName == "Point")
        #expect(dropdownOpened == false)
    }

    @Test("Detects existing Point connector, reports connection errors without false success, and falls back gracefully")
    func duplicateConsentAndFallback() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent(), isSideApp: true)
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 640, height: 720)
        let mcpURL = URL(string: "https://relay.point.dev/m/" + String(repeating: "b", count: 43))!

        // 1. Existing Point connector -> alreadyConnected
        let existingHTML = """
        <!doctype html>
        <html><body><ul><li>Point</li></ul><button>Add custom connector</button></body></html>
        """
        try await loadHTML(existingHTML, baseURL: URL(string: "https://claude.ai/settings/connectors")!, in: session.webView)
        let dupStatus = await session.runMCPAutoConnect(provider: .claude, mcpURL: mcpURL, timeoutMilliseconds: 1_500)
        #expect(dupStatus == .alreadyConnected)

        // 2. Connection error returned by provider after submit -> fallbackNeeded("connection_error"), NOT connected
        let errorHTML = """
        <!doctype html>
        <html><body>
          <div role="dialog" style="width:400px;height:300px;">
            <input id="name" placeholder="App name" style="width:240px;height:30px;">
            <input id="url" type="url" placeholder="MCP server URL" style="width:240px;height:30px;">
            <label><input id="trust" type="checkbox" style="width:20px;height:20px;"> I trust this connector</label>
            <button id="create-btn" type="submit">Create</button>
            <div id="err" role="alert" style="display:none;width:240px;height:24px;">Failed to connect to MCP server</div>
          </div>
          <script>
            document.getElementById('create-btn').addEventListener('click', (e) => {
              e.preventDefault();
              document.getElementById('err').style.display = 'block';
            });
          </script>
        </body></html>
        """
        try await loadHTML(errorHTML, baseURL: URL(string: "https://chatgpt.com/plugins")!, in: session.webView)
        let errorStatus = await session.runMCPAutoConnect(provider: .chatgpt, mcpURL: mcpURL, timeoutMilliseconds: 1_500)
        #expect(errorStatus == .fallbackNeeded(reason: "connection_error"))
        let trustChecked = try await session.webView.evaluateJavaScript("document.getElementById('trust').checked") as? Bool
        #expect(trustChecked == true)

        // 3. Unrecognized page -> soft fallbackNeeded
        let unknownHTML = "<!doctype html><html><body><p>Sign in required</p></body></html>"
        try await loadHTML(unknownHTML, baseURL: URL(string: "https://gemini.google.com/customize/connectors")!, in: session.webView)
        let fallbackStatus = await session.runMCPAutoConnect(provider: .gemini, mcpURL: mcpURL, timeoutMilliseconds: 600)
        if case .fallbackNeeded = fallbackStatus {
            // expected
        } else {
            Issue.record("Expected fallbackNeeded, got \(fallbackStatus)")
        }
    }

    @Test("Extracts cleaned readable page content for MCP read_tab_content without nav or footer noise")
    func extractsReadableContent() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent())
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 900, height: 600)

        let html = """
        <!doctype html>
        <html>
          <head>
            <title>MCP Architecture</title>
            <meta name="description" content="Zero-telemetry relay design.">
          </head>
          <body>
            <nav>Nav Noise</nav>
            <article><h1>Point MCP</h1><p>Direct browser tools over WebSocket.</p></article>
            <footer>Footer Noise</footer>
          </body>
        </html>
        """
        try await loadHTML(html, baseURL: URL(string: "https://example.com/mcp")!, in: session.webView)
        let context = await session.extractReadablePageContent(maxLength: 4_000)
        #expect(context?.title == "MCP Architecture")
        #expect(context?.metaDescription == "Zero-telemetry relay design.")
        #expect(context?.mainText?.contains("Direct browser tools over WebSocket.") == true)
        #expect(context?.mainText?.contains("Nav Noise") == false)
        #expect(context?.mainText?.contains("Footer Noise") == false)
    }

    @Test("Extracts valid UTF-16 page content when maxLength lands inside a surrogate pair or DOM has lone surrogates")
    func extractsReadableContentWithSurrogatePairs() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent())
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 900, height: 600)

        let prefix = String(repeating: "a", count: 255)
        let html = """
        <!doctype html>
        <html>
          <head><title>Emoji Test</title></head>
          <body>
            <article><p>\(prefix)😀after</p></article>
          </body>
        </html>
        """
        try await loadHTML(html, baseURL: URL(string: "https://example.com/emoji")!, in: session.webView)
        let context = try #require(await session.extractReadablePageContent(maxLength: 256))
        let mainText = try #require(context.mainText)
        #expect(mainText.count == 255)
        #expect(JSONSerialization.isValidJSONObject(["content": mainText]))

        // Also verify pre-existing unpaired surrogates in document.title and body are sanitized.
        _ = try await session.webView.evaluateJavaScript("""
            document.title = 'Bad\\uD83DTitle';
            document.querySelector('p').textContent = 'Text\\uDC00Here';
        """)
        let sanitized = try #require(await session.extractReadablePageContent(maxLength: 512))
        #expect(JSONSerialization.isValidJSONObject([
            "title": sanitized.title,
            "content": sanitized.mainText ?? ""
        ]))
        #expect(sanitized.mainText?.contains("Text") == true)
        #expect(sanitized.mainText?.contains("Here") == true)
    }

    @Test("Side App supports downloading files from data: and blob: download links")
    func sideAppSupportsDataAndBlobDownloads() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent(), isSideApp: true)
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 480, height: 640)

        var startedSchemes: [String] = []
        session.onDownloadCreated = { download in
            if let scheme = download.originalRequest?.url?.scheme?.lowercased() {
                startedSchemes.append(scheme)
            }
            download.cancel()
        }

        let html = """
        <!doctype html>
        <html><body>
          <a id="dl-data" download="notes.txt" href="data:text/plain;base64,SGVsbG8gUG9pbnQ=">Download data</a>
          <a id="dl-blob" download="report.txt">Download blob</a>
          <script>
            const blob = new Blob(['Point Side App export'], { type: 'text/plain' });
            document.getElementById('dl-blob').href = URL.createObjectURL(blob);
          </script>
        </body></html>
        """
        try await loadHTML(html, baseURL: URL(string: "https://chatgpt.com")!, in: session.webView)

        _ = try await session.webView.evaluateJavaScript("document.getElementById('dl-data').click();")
        for _ in 0..<20 where !startedSchemes.contains("data") {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(startedSchemes.contains("data"))

        _ = try await session.webView.evaluateJavaScript("document.getElementById('dl-blob').click();")
        for _ in 0..<20 where !startedSchemes.contains("blob") {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(startedSchemes.contains("blob"))
    }

    @Test("waitForPageReady waits for a new navigation finish rather than returning on the previous page")
    func waitForPageReadyTracksNewNavigationFinish() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent(), isSideApp: true)
        defer { session.invalidate() }

        let firstURL = URL(string: "https://claude.ai/new")!
        session.webView.loadHTMLString("<!doctype html><html><body><p>Old page</p></body></html>", baseURL: firstURL)
        let firstReady = await session.waitForPageReady(afterFinishCount: 0, targetURL: firstURL, timeoutSeconds: 5)
        #expect(firstReady)
        let baseline = session.navigationFinishCount
        #expect(baseline >= 1)

        // Start a second navigation after a short delay and confirm waitForPageReady waits for the new finish.
        let secondURL = URL(string: "https://claude.ai/settings/connectors")!
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            session.webView.loadHTMLString("<!doctype html><html><body><button>Add custom connector</button></body></html>", baseURL: secondURL)
        }
        let secondReady = await session.waitForPageReady(afterFinishCount: baseline, targetURL: secondURL, timeoutSeconds: 5)
        #expect(secondReady)
        #expect(session.navigationFinishCount > baseline)
    }

    @Test("Ignores connectors search bar, targets topmost nested modal, and auto-fills when modal opens manually")
    func ignoresSearchBarAndAutoFillsManuallyOpenedModal() async throws {
        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent(), isSideApp: true)
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 640, height: 720)
        let mcpURL = URL(string: "https://relay.point.dev/m/" + String(repeating: "z", count: 43))!

        // 1. Live ChatGPT /plugins flow: search bar + Add dropdown -> Add custom MCP server -> modal with file input, Name, Description, URL, Auth select, Consent checkbox -> Submit -> 2nd confirmation modal ("Подключить") -> verified in DOM.
        let chatGPTPluginsHTML = """
        <!doctype html>
        <html><body>
          <input id="search-box" type="text" placeholder="Search plugins" style="width:300px;height:30px;">
          <ul id="installed-plugins"></ul>
          <button id="add-trigger" type="button" aria-label="Add">Add</button>
          <div id="dropdown" style="display:none;">
            <div role="menuitem" id="add-mcp-item">Add custom MCP server</div>
          </div>
          <div id="create-dialog" role="dialog" style="display:none;width:440px;height:460px;">
            <input type="file" name="app-icon">
            <input id="app-name" type="text" placeholder="Custom Tool" style="width:260px;height:30px;">
            <textarea id="app-desc" placeholder="Explain what it does in a few words" style="width:260px;height:40px;"></textarea>
            <input id="app-url" type="url" aria-label="Server URL" placeholder="https://example.com/mcp" style="width:260px;height:30px;">
            <select id="app-auth">
              <option value="OAUTH" selected>OAuth</option>
              <option value="NONE">No authentication</option>
            </select>
            <button id="consent" type="button" role="checkbox" aria-checked="false" style="width:20px;height:20px;"></button>
            <button id="confirm-create" type="submit" disabled>Create as a plugin</button>
          </div>
          <div id="second-dialog" role="dialog" style="display:none;width:400px;height:220px;">
            <h2>Подключить Point</h2>
            <button id="cancel-second" type="button">Отмена</button>
            <button id="second-connect" type="button">Подключить</button>
          </div>
          <script>
            window.__secondConnected = false;
            document.getElementById('add-trigger').addEventListener('pointerdown', () => {
              document.getElementById('dropdown').style.display = 'block';
            });
            document.getElementById('add-mcp-item').addEventListener('click', () => {
              document.getElementById('dropdown').style.display = 'none';
              document.getElementById('create-dialog').style.display = 'block';
            });
            document.getElementById('consent').addEventListener('click', (e) => {
              const next = e.currentTarget.getAttribute('aria-checked') !== 'true';
              e.currentTarget.setAttribute('aria-checked', next ? 'true' : 'false');
              document.getElementById('confirm-create').disabled = !next;
            });
            document.getElementById('confirm-create').addEventListener('click', (e) => {
              e.preventDefault();
              document.getElementById('create-dialog').style.display = 'none';
              setTimeout(() => {
                document.getElementById('second-dialog').style.display = 'block';
              }, 200);
            });
            document.getElementById('second-connect').addEventListener('click', () => {
              window.__secondConnected = true;
              document.getElementById('second-dialog').style.display = 'none';
              const li = document.createElement('li');
              li.textContent = document.getElementById('app-name').value;
              document.getElementById('installed-plugins').appendChild(li);
            });
          </script>
        </body></html>
        """
        try await loadHTML(chatGPTPluginsHTML, baseURL: URL(string: "https://chatgpt.com/plugins")!, in: session.webView)
        let status = await session.runMCPAutoConnect(provider: .chatgpt, mcpURL: mcpURL, timeoutMilliseconds: 3_000)
        #expect(status == .connected(verified: true))

        let searchVal = try await session.webView.evaluateJavaScript("document.getElementById('search-box').value") as? String
        let createdName = try await session.webView.evaluateJavaScript("document.getElementById('app-name').value") as? String
        let createdURL = try await session.webView.evaluateJavaScript("document.getElementById('app-url').value") as? String
        let authVal = try await session.webView.evaluateJavaScript("document.getElementById('app-auth').value") as? String
        let secondConnected = try await session.webView.evaluateJavaScript("window.__secondConnected") as? Bool
        #expect(searchVal == "")
        #expect(createdName == "Point")
        #expect(createdURL == mcpURL.absoluteString)
        #expect(authVal == "NONE")
        #expect(secondConnected == true)

        // 2. When auto-click falls back, opening the connector modal manually still triggers the MutationObserver auto-filler.
        let manualHTML = """
        <!doctype html>
        <html><body>
          <input id="search" type="search" placeholder="Search" style="width:240px;height:30px;">
          <button id="obscure-btn" type="button">Custom Setup</button>
          <div id="host"></div>
          <script>
            window.__openManualModal = () => {
              document.getElementById('host').innerHTML = `
                <div role="dialog" style="width:400px;height:300px;">
                  <input id="m-name" placeholder="Name" style="width:240px;height:30px;">
                  <input id="m-url" type="url" placeholder="Remote MCP Server URL" style="width:240px;height:30px;">
                </div>
              `;
            };
          </script>
        </body></html>
        """
        try await loadHTML(manualHTML, baseURL: URL(string: "https://claude.ai/settings/connectors")!, in: session.webView)
        let fallbackStatus = await session.runMCPAutoConnect(provider: .claude, mcpURL: mcpURL, timeoutMilliseconds: 500)
        if case .fallbackNeeded = fallbackStatus {
            // expected
        } else {
            Issue.record("Expected fallbackNeeded, got \(fallbackStatus)")
        }
        _ = try await session.webView.evaluateJavaScript("window.__openManualModal();")
        try await Task.sleep(for: .milliseconds(150))
        let autoFilledName = try await session.webView.evaluateJavaScript("document.getElementById('m-name')?.value") as? String
        let autoFilledURL = try await session.webView.evaluateJavaScript("document.getElementById('m-url')?.value") as? String
        #expect(autoFilledName == "Point")
        #expect(autoFilledURL == mcpURL.absoluteString)
    }

    @Test("Detects sign-in pages and unauthenticated gates without false positives")
    func detectsSignInRequiredBeforeConnecting() async throws {
        // 1. URL classification helpers.
        #expect(PointMCPAutoConnectAdapter.isAuthURL(URL(string: "https://claude.ai/login?returnTo=/plugins/yours")!, for: .claude))
        #expect(PointMCPAutoConnectAdapter.isAuthURL(URL(string: "https://auth.openai.com/log-in")!, for: .chatgpt))
        #expect(PointMCPAutoConnectAdapter.isAuthURL(URL(string: "https://accounts.google.com/v3/signin/identifier")!, for: .gemini))
        #expect(!PointMCPAutoConnectAdapter.isAuthURL(URL(string: "https://claude.ai/plugins/yours")!, for: .claude))
        #expect(PointMCPAutoConnectAdapter.isProviderAppURL(URL(string: "https://claude.ai/plugins/yours")!, for: .claude))
        #expect(PointMCPAutoConnectAdapter.isProviderAppURL(URL(string: "https://chatgpt.com/plugins")!, for: .chatgpt))
        #expect(PointMCPAutoConnectAdapter.isProviderAppURL(URL(string: "https://gemini.google.com/app")!, for: .gemini))
        #expect(!PointMCPAutoConnectAdapter.isProviderAppURL(URL(string: "https://accounts.google.com/ServiceLogin")!, for: .gemini))

        let session = WebEngineSession(tabID: TabID(), websiteDataStore: .nonPersistent(), isSideApp: true)
        defer { session.invalidate() }
        session.webView.frame = CGRect(x: 0, y: 0, width: 640, height: 720)
        let mcpURL = URL(string: "https://relay.point.dev/m/" + String(repeating: "a", count: 43))!

        // 2. Claude sign-in page (even when loaded on a non-/login URL) returns signInRequired.
        let claudeLoginHTML = """
        <!doctype html>
        <html><body>
          <h1>Log in to Claude</h1>
          <button type="button" style="width:240px;height:40px;">Continue with Google</button>
          <input type="email" placeholder="Enter your email" style="width:240px;height:36px;">
        </body></html>
        """
        try await loadHTML(claudeLoginHTML, baseURL: URL(string: "https://claude.ai/plugins/yours")!, in: session.webView)
        #expect(await session.detectMCPSignInRequired(provider: .claude))
        #expect(await session.runMCPAutoConnect(provider: .claude, mcpURL: mcpURL, timeoutMilliseconds: 1_500) == .signInRequired)

        // 3. ChatGPT logged-out plugins page with login button returns signInRequired.
        let chatGPTLoggedOutHTML = """
        <!doctype html>
        <html><body>
          <header>
            <button data-testid="login-button" type="button" style="width:90px;height:32px;">Log in</button>
          </header>
          <h1>Plugins</h1>
        </body></html>
        """
        try await loadHTML(chatGPTLoggedOutHTML, baseURL: URL(string: "https://chatgpt.com/plugins")!, in: session.webView)
        #expect(await session.detectMCPSignInRequired(provider: .chatgpt))
        #expect(await session.runMCPAutoConnect(provider: .chatgpt, mcpURL: mcpURL, timeoutMilliseconds: 1_500) == .signInRequired)

        // 4. Gemini signed-out page with ServiceLogin link returns signInRequired.
        let geminiLoggedOutHTML = """
        <!doctype html>
        <html><body>
          <a href="https://accounts.google.com/ServiceLogin?continue=https://gemini.google.com" style="display:inline-block;width:90px;height:32px;">Sign in</a>
        </body></html>
        """
        try await loadHTML(geminiLoggedOutHTML, baseURL: URL(string: "https://gemini.google.com/customize/connectors")!, in: session.webView)
        #expect(await session.detectMCPSignInRequired(provider: .gemini))

        // 5. Authenticated Claude page mentioning "Sign-in method" / "No sign-in" / "Log out" must NOT false-positive.
        let claudeAuthedHTML = """
        <!doctype html>
        <html><body>
          <button data-testid="list-add" aria-label="Add" type="button" style="width:32px;height:32px;">+</button>
          <button type="button" style="width:90px;height:32px;">Sign out</button>
          <div role="dialog" style="width:360px;height:200px;">
            <div>Sign-in method</div>
            <button type="button" style="width:180px;height:32px;">No sign-in Detected</button>
          </div>
        </body></html>
        """
        try await loadHTML(claudeAuthedHTML, baseURL: URL(string: "https://claude.ai/plugins/yours")!, in: session.webView)
        #expect(!(await session.detectMCPSignInRequired(provider: .claude)))
    }

    private func loadHTML(_ html: String, baseURL: URL, in webView: WKWebView) async throws {
        let watcher = MCPTestNavigationWatcher()
        let previousDelegate = webView.navigationDelegate
        webView.navigationDelegate = watcher
        defer { webView.navigationDelegate = previousDelegate }
        webView.loadHTMLString(html, baseURL: baseURL)
        try await watcher.waitUntilFinished()
    }
}

@MainActor
private final class MCPTestNavigationWatcher: NSObject, WKNavigationDelegate {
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
