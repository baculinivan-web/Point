import AppKit
import BrowserCore
import BrowserEngine
import Foundation
import WebKit

extension BrowserWindowModel {
    private static let maxLiveSideApps = 3

    public var sortedSideApps: [BrowserSideApp] {
        sideApps.sorted { $0.position < $1.position }
    }

    public var activeSideApp: BrowserSideApp? {
        guard let activeSideAppID else { return nil }
        return sideApps.first { $0.id == activeSideAppID }
    }

    public var isSideAppPanelOpen: Bool {
        activeSideApp != nil
    }

    public var activeSideAppAIProvider: SideAppAIProvider? {
        activeSideApp?.activeAIProvider
    }

    public var canSendCurrentPageToSideApp: Bool {
        guard activeSideApp != nil,
              let tab = activeTab,
              !tab.isSettings,
              let url = currentPageURL,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else { return false }
        return true
    }

    public func restoreSideApps() async {
        guard !didRestoreSideApps else { return }
        didRestoreSideApps = true
        if let sideAppRepository,
           let stored = try? await sideAppRepository.load() {
            sideApps = stored
                .sorted { $0.position < $1.position }
                .map(BrowserSideApp.init(item:))
        } else if sideApps.isEmpty {
            sideApps = SideAppItem.makeDefaultItems().map(BrowserSideApp.init(item:))
        }
        for app in sideApps {
            loadCachedFavicon(for: app)
        }
    }

    public func openSideApp(_ id: SideAppID) {
        guard let app = sideApp(id) else { return }
        if activeSideAppID == id {
            focusSideAppWebView(app)
            syncSideAppContextButton()
            return
        }
        if let previous = activeSideApp, previous.id != id {
            previous.engine?.setMediaPlaybackSuspended(true)
        }
        // Keep the trailing slot uncluttered when switching from an extension side panel.
        if let panel = extensionSidePanel {
            panel.webView.stopLoading()
            extensionSidePanel = nil
        }

        activeSideAppID = id
        lastOpenedSideAppID = id
        app.lastUsedAt = Date()
        let engine = ensureSideAppEngine(for: app)
        engine.setMediaPlaybackSuspended(false)
        if !app.hasLoadedInitialURL {
            app.hasLoadedInitialURL = true
            engine.load(app.url)
        }
        evictInactiveSideApps(keepingLimit: Self.maxLiveSideApps - 1)
        syncSideAppContextButton()
    }

    public func closeSideApp() {
        guard let current = activeSideApp else { return }
        current.engine?.setMediaPlaybackSuspended(true)
        activeSideAppID = nil
        syncSideAppContextButton()
    }

    public func toggleSideApp(_ id: SideAppID) {
        if activeSideAppID == id {
            closeSideApp()
        } else {
            openSideApp(id)
        }
    }

    public func toggleLastSideApp() {
        if isSideAppPanelOpen {
            closeSideApp()
            return
        }
        if let lastID = lastOpenedSideAppID, sideApp(lastID) != nil {
            openSideApp(lastID)
        } else if let first = sortedSideApps.first {
            openSideApp(first.id)
        }
    }

    @discardableResult
    public func addSideApp(
        title: String? = nil,
        urlString: String,
        symbolName: String? = nil,
        openImmediately: Bool = true
    ) -> Result<BrowserSideApp, SideAppValidationError> {
        guard let normalizedURL = SideAppItem.normalizeURL(urlString) else {
            return .failure(.invalidURL)
        }
        let cleanedTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = cleanedTitle.isEmpty
            ? SideAppItem.defaultTitle(for: normalizedURL)
            : cleanedTitle
        let resolvedSymbol = symbolName ?? SideAppAIProvider.detect(for: normalizedURL)?.symbolName
        let nextPosition = (sideApps.map(\.position).max() ?? 0) + 1024
        let item = SideAppItem(
            id: SideAppID(),
            title: resolvedTitle,
            url: normalizedURL,
            symbolName: resolvedSymbol,
            position: nextPosition
        )
        let app = BrowserSideApp(item: item)
        sideApps.append(app)
        loadCachedFavicon(for: app)
        persistSideApps()
        if openImmediately {
            openSideApp(app.id)
        }
        return .success(app)
    }

    @discardableResult
    public func addSideAppPreset(
        _ preset: SideAppPreset,
        openImmediately: Bool = true
    ) -> BrowserSideApp {
        if let existing = sideApps.first(where: {
            $0.url.host?.lowercased() == preset.url.host?.lowercased()
                && $0.url.path == preset.url.path
        }) {
            if openImmediately { openSideApp(existing.id) }
            return existing
        }
        let nextPosition = (sideApps.map(\.position).max() ?? 0) + 1024
        let item = SideAppItem(
            id: SideAppID(),
            title: preset.title,
            url: preset.url,
            symbolName: preset.symbolName,
            position: nextPosition
        )
        let app = BrowserSideApp(item: item)
        sideApps.append(app)
        loadCachedFavicon(for: app)
        persistSideApps()
        if openImmediately {
            openSideApp(app.id)
        }
        return app
    }

    @discardableResult
    public func updateSideApp(
        _ id: SideAppID,
        title: String,
        urlString: String
    ) -> Result<Void, SideAppValidationError> {
        guard let app = sideApp(id) else { return .success(()) }
        guard let normalizedURL = SideAppItem.normalizeURL(urlString) else {
            return .failure(.invalidURL)
        }
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let urlChanged = app.url != normalizedURL
        app.title = cleanedTitle.isEmpty
            ? SideAppItem.defaultTitle(for: normalizedURL)
            : cleanedTitle
        app.url = normalizedURL
        if let provider = SideAppAIProvider.detect(for: normalizedURL) {
            app.symbolName = provider.symbolName
        }
        if urlChanged {
            app.currentURL = normalizedURL
            app.faviconURL = nil
            app.favicon = nil
            loadCachedFavicon(for: app)
            if let engine = app.engine {
                app.hasLoadedInitialURL = true
                engine.load(normalizedURL)
            }
        }
        persistSideApps()
        syncSideAppContextButton()
        return .success(())
    }

    public func removeSideApp(_ id: SideAppID) {
        guard let index = sideApps.firstIndex(where: { $0.id == id }) else { return }
        let removed = sideApps.remove(at: index)
        disposeSideApp(removed)
        if activeSideAppID == id {
            activeSideAppID = nil
        }
        if lastOpenedSideAppID == id {
            lastOpenedSideAppID = sortedSideApps.first?.id
        }
        persistSideApps()
        syncSideAppContextButton()
    }

    public func moveSideApp(_ id: SideAppID, by offset: Int) {
        var ordered = sortedSideApps
        guard let currentIndex = ordered.firstIndex(where: { $0.id == id }) else { return }
        let targetIndex = min(max(currentIndex + offset, 0), ordered.count - 1)
        guard targetIndex != currentIndex else { return }
        let item = ordered.remove(at: currentIndex)
        ordered.insert(item, at: targetIndex)
        for (index, app) in ordered.enumerated() {
            app.position = Int64(index + 1) * 1024
        }
        persistSideApps()
    }

    public func sideAppGoBack() {
        activeSideApp?.engine?.goBack()
    }

    public func sideAppGoForward() {
        activeSideApp?.engine?.goForward()
    }

    public func sideAppReload(bypassCache: Bool = false) {
        guard let app = activeSideApp else { return }
        let engine = ensureSideAppEngine(for: app)
        engine.reload(bypassingCache: bypassCache, fallbackURL: app.url)
    }

    public func sideAppStop() {
        activeSideApp?.engine?.stop()
    }

    public func sideAppGoHome() {
        guard let app = activeSideApp else { return }
        let engine = ensureSideAppEngine(for: app)
        app.hasLoadedInitialURL = true
        engine.load(app.url)
    }

    public func openActiveSideAppInTab() {
        guard let app = activeSideApp else { return }
        _ = openTab(url: app.effectiveURL, inBackground: false)
    }

    public func setSideAppPageContextButtonEnabled(_ enabled: Bool) {
        guard isSideAppPageContextButtonEnabled != enabled else { return }
        isSideAppPageContextButtonEnabled = enabled
        SideAppSettings.setPageContextButtonEnabled(enabled)
        syncSideAppContextButton()
    }

    public func syncSideAppContextButton() {
        let config = makeActiveSideAppContextButtonConfig()
        let visibleTabIDs: Set<TabID>
        if activeSplitTabs.count == 2 {
            visibleTabIDs = Set(activeSplitTabs.map(\.id))
        } else if let selectedTabID {
            visibleTabIDs = [selectedTabID]
        } else {
            visibleTabIDs = []
        }

        for tab in tabs {
            guard let engine = tab.engine else { continue }
            if let config, visibleTabIDs.contains(tab.id), !tab.isSettings {
                engine.setSideAppContextButton(config)
            } else {
                engine.setSideAppContextButton(nil)
            }
        }
    }

    public func sendCurrentPageContextToActiveSideApp(
        preextractedContext: SideAppPageContext? = nil,
        sourceSession: WebEngineSession? = nil,
        pasteboard: NSPasteboard = .general
    ) async {
        guard !isSendingSideAppContext,
              let app = activeSideApp
        else { return }

        let targetSession = sourceSession ?? activeTab?.engine
        guard let targetSession else { return }

        isSendingSideAppContext = true
        defer { isSendingSideAppContext = false }

        let context: SideAppPageContext?
        if let preextractedContext {
            context = preextractedContext
        } else {
            context = await targetSession.extractSideAppPageContext()
        }

        guard let context else {
            showToast(BrowserLocalization.string("side_apps_context_extract_failed"))
            return
        }

        let formatted = SideAppContextFormatter.format(context)
        let sideAppEngine = ensureSideAppEngine(for: app)
        let provider = app.activeAIProvider ?? app.configuredAIProvider
        let targetName = provider?.displayName ?? app.displayTitle

        let result = await sideAppEngine.injectSideAppPrompt(formatted, provider: provider)
        switch result {
        case .inserted:
            targetSession.showSideAppContextFeedback(
                state: "sent",
                label: BrowserLocalization.string("side_apps_context_sent_short")
            )
            showToast(BrowserLocalization.string("side_apps_context_sent", targetName))
            focusSideAppWebView(app)
        case .fallbackRequired:
            pasteboard.clearContents()
            _ = pasteboard.setString(formatted, forType: .string)
            targetSession.showSideAppContextFeedback(
                state: "sent",
                label: BrowserLocalization.string("side_apps_context_copied_short")
            )
            showToast(BrowserLocalization.string("side_apps_context_copied_fallback", targetName))
            focusSideAppWebView(app)
        }
    }

    private func makeActiveSideAppContextButtonConfig() -> SideAppContextButtonConfig? {
        guard isSideAppPageContextButtonEnabled,
              let provider = activeSideAppAIProvider
        else { return nil }
        return SideAppContextButtonConfig(
            providerID: provider.rawValue,
            providerName: provider.displayName,
            label: BrowserLocalization.string("side_apps_page_button_label", provider.displayName),
            selectionLabel: BrowserLocalization.string(
                "side_apps_page_button_selection_label",
                provider.displayName
            ),
            sendingLabel: BrowserLocalization.string("side_apps_page_button_sending"),
            sentLabel: BrowserLocalization.string("side_apps_context_sent_short"),
            copiedLabel: BrowserLocalization.string("side_apps_context_copied_short"),
            dismissLabel: BrowserLocalization.string("side_apps_page_button_dismiss")
        )
    }

    // MARK: - Side App Engine Lifecycle & Event Sink

    func sideApp(_ id: SideAppID) -> BrowserSideApp? {
        sideApps.first { $0.id == id }
    }

    func sideApp(for session: WebEngineSession) -> BrowserSideApp? {
        sideApps.first { $0.engine === session }
    }

    func isActiveSideAppEngine(_ session: WebEngineSession) -> Bool {
        activeSideApp?.engine === session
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
        guard let app = sideApp(for: session) else { return false }
        let previousProvider = app.activeAIProvider
        if let url = session.url, app.currentURL != url {
            app.currentURL = url
        }
        let nextTitle = session.title
        if app.currentTitle != nextTitle {
            app.currentTitle = nextTitle
        }
        if app.isLoading != session.isLoading {
            app.isLoading = session.isLoading
        }
        if app.progress != session.estimatedProgress {
            app.progress = session.estimatedProgress
        }
        if app.canGoBack != session.canGoBack {
            app.canGoBack = session.canGoBack
        }
        if app.canGoForward != session.canGoForward {
            app.canGoForward = session.canGoForward
        }
        if app.id == activeSideAppID, previousProvider != app.activeAIProvider {
            syncSideAppContextButton()
        }
        return true
    }

    func handleSideAppEngineDidCommit(_ session: WebEngineSession) -> Bool {
        guard let app = sideApp(for: session) else { return false }
        let previousProvider = app.activeAIProvider
        if let url = session.url {
            app.currentURL = url
        }
        app.currentTitle = session.title
        app.canGoBack = session.canGoBack
        app.canGoForward = session.canGoForward
        if app.id == activeSideAppID, previousProvider != app.activeAIProvider {
            syncSideAppContextButton()
        }
        return true
    }

    func handleSideAppEngineDidFinish(_ session: WebEngineSession) -> Bool {
        guard let app = sideApp(for: session) else { return false }
        if let url = session.url {
            app.currentURL = url
        }
        app.currentTitle = session.title
        app.isLoading = false
        app.progress = 1
        if app.id == activeSideAppID {
            syncSideAppContextButton()
        }
        return true
    }

    func handleSideAppEngineDidFail(_ session: WebEngineSession) -> Bool {
        guard let app = sideApp(for: session) else { return false }
        app.isLoading = false
        return true
    }

    func handleSideAppEngineDidCrash(_ session: WebEngineSession) -> Bool {
        guard let app = sideApp(for: session) else { return false }
        app.isLoading = false
        if app.id == activeSideAppID {
            session.reload(fallbackURL: app.effectiveURL)
        } else {
            evictSideApp(app)
        }
        return true
    }

    func handleSideAppEngineDidDiscoverFavicon(
        _ session: WebEngineSession,
        iconURL: URL
    ) -> Bool {
        guard let app = sideApp(for: session) else { return false }
        let pageURL = session.url ?? app.url
        if app.faviconURL != iconURL {
            app.faviconURL = iconURL
            persistSideApps()
        }
        app.faviconTask?.cancel()
        let repository = faviconRepository
        app.faviconTask = Task { @MainActor [weak app] in
            guard let image = await repository.image(for: iconURL, pageURL: pageURL),
                  !Task.isCancelled,
                  let app
            else { return }
            app.favicon = NSImage(
                cgImage: image,
                size: NSSize(width: image.width, height: image.height)
            )
        }
        return true
    }

    func handleSideAppEngineRequestedClose(_ session: WebEngineSession) -> Bool {
        guard let app = sideApp(for: session) else { return false }
        if app.id == activeSideAppID {
            closeSideApp()
        }
        return true
    }

    func evictInactiveSideApps(keepingLimit: Int) {
        let inactiveLive = sideApps
            .filter { $0.id != activeSideAppID && $0.engine != nil }
            .sorted { $0.lastUsedAt > $1.lastUsedAt }
        let keepCount = max(0, keepingLimit)
        for app in inactiveLive.dropFirst(keepCount) {
            evictSideApp(app)
        }
    }

    func closeAllSideAppEngines() {
        for app in sideApps {
            disposeSideApp(app)
        }
    }

    func flushSideAppsPersistence() async {
        await sideAppsPersistenceTask?.value
    }

    private func evictSideApp(_ app: BrowserSideApp) {
        guard let engine = app.engine else { return }
        app.currentURL = engine.url ?? app.currentURL
        app.interactionState = engine.captureInteractionState()
        engine.invalidate()
        app.engine = nil
        app.isLoading = false
        app.progress = 0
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

    private func persistSideApps() {
        guard !isPrivate, let sideAppRepository else { return }
        let snapshot = sortedSideApps.map(\.snapshot)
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
