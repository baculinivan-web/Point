import AppKit
import BrowserCore
import BrowserEngine
import Foundation
import WebKit

extension BrowserWindowModel {
    public var activeSideApp: BrowserSideApp? {
        isSideAppPanelOpen ? sideApp : nil
    }

    public var configuredSideAppAIProvider: SideAppAIProvider? {
        sideApp.configuredAIProvider ?? sideApp.activeAIProvider
    }

    public func restoreSideApps() async {
        guard !didRestoreSideApps else { return }
        didRestoreSideApps = true
        if let sideAppRepository,
           let stored = try? await sideAppRepository.load(),
           let first = stored.first {
            sideApp = BrowserSideApp(item: first)
        }
        loadCachedFavicon(for: sideApp)
    }

    public func openSideApp() {
        if isSideAppPanelOpen {
            focusSideAppWebView(sideApp)
            return
        }
        if let panel = extensionSidePanel {
            panel.webView.stopLoading()
            extensionSidePanel = nil
        }

        isSideAppPanelOpen = true
        sideApp.lastUsedAt = Date()
        let engine = ensureSideAppEngine(for: sideApp)
        engine.setMediaPlaybackSuspended(false)
        if !sideApp.hasLoadedInitialURL {
            sideApp.hasLoadedInitialURL = true
            engine.load(sideApp.url)
        }
    }

    public func closeSideApp() {
        guard isSideAppPanelOpen else { return }
        sideApp.engine?.setMediaPlaybackSuspended(true)
        isSideAppPanelOpen = false
    }

    public func toggleSideApp() {
        if isSideAppPanelOpen {
            closeSideApp()
        } else {
            openSideApp()
        }
    }

    public func selectSideAppPreset(_ preset: SideAppPreset) {
        applySideAppConfiguration(
            title: preset.title,
            url: preset.url,
            symbolName: preset.symbolName
        )
    }

    @discardableResult
    public func configureSideApp(
        title: String? = nil,
        urlString: String,
        symbolName: String? = nil
    ) -> Result<Void, SideAppValidationError> {
        guard let normalizedURL = SideAppItem.normalizeURL(urlString) else {
            return .failure(.invalidURL)
        }
        let cleanedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = cleanedTitle.isEmpty
            ? SideAppItem.defaultTitle(for: normalizedURL)
            : cleanedTitle
        let resolvedSymbol = symbolName ?? SideAppAIProvider.detect(for: normalizedURL)?.symbolName
        applySideAppConfiguration(
            title: resolvedTitle,
            url: normalizedURL,
            symbolName: resolvedSymbol
        )
        return .success(())
    }

    public func sideAppReload(bypassCache: Bool = false) {
        let engine = ensureSideAppEngine(for: sideApp)
        engine.reload(bypassingCache: bypassCache, fallbackURL: sideApp.url)
    }

    public func sideAppGoHome() {
        let engine = ensureSideAppEngine(for: sideApp)
        sideApp.hasLoadedInitialURL = true
        engine.load(sideApp.url)
    }

    public func openSideAppInTab() {
        _ = openTab(url: sideApp.effectiveURL, inBackground: false)
    }

    private func applySideAppConfiguration(
        title: String,
        url: URL,
        symbolName: String?
    ) {
        let urlChanged = sideApp.url != url
        sideApp.title = title
        sideApp.url = url
        sideApp.symbolName = symbolName

        if urlChanged {
            disposeSideApp(sideApp)
            sideApp.currentURL = url
            sideApp.currentTitle = nil
            sideApp.faviconURL = nil
            sideApp.favicon = nil
            sideApp.hasLoadedInitialURL = false
            loadCachedFavicon(for: sideApp)
            if isSideAppPanelOpen {
                let engine = ensureSideAppEngine(for: sideApp)
                sideApp.hasLoadedInitialURL = true
                engine.load(url)
            }
        }
        persistSideApp()
    }

    // MARK: - Side App Engine Lifecycle & Event Sink

    func isActiveSideAppEngine(_ session: WebEngineSession) -> Bool {
        isSideAppPanelOpen && sideApp.engine === session
    }

    @discardableResult
    func ensureSideAppEngine(for app: BrowserSideApp) -> WebEngineSession {
        if let engine = app.engine { return engine }
        let engine = WebEngineSession(
            tabID: TabID(app.id.rawValue),
            websiteDataStore: websiteDataStore,
            downloadManager: downloadManager,
            webExtensionController: nil,
            initialURL: app.url,
            isSideApp: true
        )
        engine.eventSink = self
        app.engine = engine
        if let interactionState = app.interactionState {
            app.hasLoadedInitialURL = engine.restoreInteractionState(interactionState)
            app.interactionState = nil
        }
        return engine
    }

    func handleSideAppEngineDidChange(_ session: WebEngineSession) -> Bool {
        guard sideApp.engine === session else { return false }
        if let url = session.url, sideApp.currentURL != url {
            sideApp.currentURL = url
        }
        let nextTitle = session.title
        if sideApp.currentTitle != nextTitle {
            sideApp.currentTitle = nextTitle
        }
        if sideApp.isLoading != session.isLoading {
            sideApp.isLoading = session.isLoading
        }
        if sideApp.progress != session.estimatedProgress {
            sideApp.progress = session.estimatedProgress
        }
        if sideApp.canGoBack != session.canGoBack {
            sideApp.canGoBack = session.canGoBack
        }
        if sideApp.canGoForward != session.canGoForward {
            sideApp.canGoForward = session.canGoForward
        }
        return true
    }

    func handleSideAppEngineDidCommit(_ session: WebEngineSession) -> Bool {
        guard sideApp.engine === session else { return false }
        if let url = session.url {
            sideApp.currentURL = url
        }
        sideApp.currentTitle = session.title
        sideApp.canGoBack = session.canGoBack
        sideApp.canGoForward = session.canGoForward
        return true
    }

    func handleSideAppEngineDidFinish(_ session: WebEngineSession) -> Bool {
        guard sideApp.engine === session else { return false }
        if let url = session.url {
            sideApp.currentURL = url
        }
        sideApp.currentTitle = session.title
        sideApp.isLoading = false
        sideApp.progress = 1
        return true
    }

    func handleSideAppEngineDidFail(_ session: WebEngineSession) -> Bool {
        guard sideApp.engine === session else { return false }
        sideApp.isLoading = false
        return true
    }

    func handleSideAppEngineDidCrash(_ session: WebEngineSession) -> Bool {
        guard sideApp.engine === session else { return false }
        sideApp.isLoading = false
        if isSideAppPanelOpen {
            session.reload(fallbackURL: sideApp.effectiveURL)
        } else {
            evictInactiveSideApp()
        }
        return true
    }

    func handleSideAppEngineDidDiscoverFavicon(
        _ session: WebEngineSession,
        iconURL: URL
    ) -> Bool {
        guard sideApp.engine === session else { return false }
        let pageURL = session.url ?? sideApp.url
        if sideApp.faviconURL != iconURL {
            sideApp.faviconURL = iconURL
            persistSideApp()
        }
        sideApp.faviconTask?.cancel()
        let repository = faviconRepository
        let targetApp = sideApp
        targetApp.faviconTask = Task { @MainActor [weak targetApp] in
            guard let image = await repository.image(for: iconURL, pageURL: pageURL),
                  !Task.isCancelled,
                  let targetApp
            else { return }
            targetApp.favicon = NSImage(
                cgImage: image,
                size: NSSize(width: image.width, height: image.height)
            )
        }
        return true
    }

    func handleSideAppEngineRequestedClose(_ session: WebEngineSession) -> Bool {
        guard sideApp.engine === session else { return false }
        closeSideApp()
        return true
    }

    func evictInactiveSideApp() {
        guard !isSideAppPanelOpen, let engine = sideApp.engine else { return }
        sideApp.currentURL = engine.url ?? sideApp.currentURL
        sideApp.interactionState = engine.captureInteractionState()
        engine.invalidate()
        sideApp.engine = nil
        sideApp.isLoading = false
        sideApp.progress = 0
    }

    func closeAllSideAppEngines() {
        disposeSideApp(sideApp)
    }

    func flushSideAppsPersistence() async {
        await sideAppsPersistenceTask?.value
    }

    private func disposeSideApp(_ app: BrowserSideApp) {
        app.faviconTask?.cancel()
        app.faviconTask = nil
        app.interactionState = nil
        app.engine?.invalidate()
        app.engine = nil
    }

    private func loadCachedFavicon(for app: BrowserSideApp) {
        let pageURL = app.url
        let iconURL = app.faviconURL
        let repository = faviconRepository
        app.faviconTask?.cancel()
        app.faviconTask = Task { @MainActor [weak app] in
            let cached = await repository.cachedImage(for: pageURL)
            if let cached, !Task.isCancelled, let app {
                app.favicon = NSImage(
                    cgImage: cached,
                    size: NSSize(width: cached.width, height: cached.height)
                )
                return
            }
            guard let iconURL,
                  let fetched = await repository.image(for: iconURL, pageURL: pageURL),
                  !Task.isCancelled,
                  let app
            else { return }
            app.favicon = NSImage(
                cgImage: fetched,
                size: NSSize(width: fetched.width, height: fetched.height)
            )
        }
    }

    private func focusSideAppWebView(_ app: BrowserSideApp) {
        guard let webView = app.engine?.webView,
              let window = webView.window ?? hostWindow
        else { return }
        window.makeFirstResponder(webView)
    }

    private func persistSideApp() {
        guard !isPrivate, let sideAppRepository else { return }
        let snapshot = [sideApp.snapshot]
        pendingSideAppsSnapshot = snapshot
        guard sideAppsPersistenceTask == nil else { return }
        sideAppsPersistenceTask = Task {
            while let next = pendingSideAppsSnapshot {
                pendingSideAppsSnapshot = nil
                try? await sideAppRepository.save(next)
            }
            sideAppsPersistenceTask = nil
        }
    }
}
