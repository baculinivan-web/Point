import AppKit
import BrowserCore
import BrowserEngine
import Foundation
import Observation
import OSLog
import WebKit

@MainActor
@Observable
public final class BrowserTab: Identifiable {
    public nonisolated let id: TabID
    public var isSettings = false
    public var title: String
    public var url: URL?
    public var faviconURL: URL?
    public var isPinned: Bool
    public var spaceID: TabSpaceID
    public var folderID: TabFolderID?
    public var position: Int64
    public var lifecycleState: TabLifecycleState
    public var progress: Double = 0
    public var isLoading = false
    public var canGoBack = false
    public var canGoForward = false
    public var engine: WebEngineSession?
    public var mediaPlayback: WebMediaPlayback?
    public var hasCameraCapture = false
    public var hasMicrophoneCapture = false
    public var favicon: NSImage?
    public var isShowingRestorationPlaceholder = false
    @ObservationIgnored var navigationHistory: TabNavigationHistory

    @ObservationIgnored var interactionState: Any?
    @ObservationIgnored var pendingNavigationHistoryIndex: Int?
    @ObservationIgnored var usesPersistedHistoryFallback = false
    @ObservationIgnored var lastInteractionAt = Date()
    @ObservationIgnored var evictionGraceUntil = Date.distantPast
    @ObservationIgnored var engineProtectionReasons: TabProtectionReason = []
    @ObservationIgnored var hasDetectedUnsavedForm = false
    @ObservationIgnored var faviconTask: Task<Void, Never>?
    @ObservationIgnored var browsingHistoryRecordTask: Task<BrowsingHistoryEntry?, Never>?
    @ObservationIgnored var hasLoadedInitialURL = false
    @ObservationIgnored var automaticCrashRecoveries = 0

    public init(snapshot: PersistedTab) {
        id = snapshot.id
        let restoredNavigationHistory = snapshot.navigationHistory
            ?? TabNavigationHistory(url: snapshot.url, title: snapshot.title)
        navigationHistory = restoredNavigationHistory
        title = restoredNavigationHistory.currentEntry?.title ?? snapshot.title
        url = restoredNavigationHistory.currentEntry?.url ?? snapshot.url
        faviconURL = snapshot.faviconURL
        isPinned = snapshot.isPinned
        spaceID = snapshot.spaceID
        folderID = snapshot.folderID
        position = snapshot.position
        lifecycleState = .evicted
        canGoBack = navigationHistory.backIndex != nil
        canGoForward = navigationHistory.forwardIndex != nil
    }

    public var snapshot: PersistedTab {
        PersistedTab(
            id: id,
            title: title,
            url: url,
            faviconURL: faviconURL,
            isPinned: isPinned,
            spaceID: spaceID,
            folderID: folderID,
            position: position,
            navigationHistory: navigationHistory
        )
    }

    public var displayTitle: String {
        let newTabTitle = BrowserLocalization.string("new_tab")
        if !title.isEmpty && title != newTabTitle { return title }
        return url?.host ?? newTabTitle
    }

    public var domain: String? { url?.host }
}

@MainActor
@Observable
public final class TabFolder: Identifiable {
    public nonisolated let id: TabFolderID
    public var name: String
    public var symbolName: String
    public var spaceID: TabSpaceID
    public var parentID: TabFolderID?
    public var position: Int64
    public var isExpanded: Bool
    public var isSplit: Bool
    public var splitRatio: Double?

    public init(snapshot: PersistedTabFolder) {
        id = snapshot.id
        name = snapshot.name
        symbolName = snapshot.symbolName ?? "folder.fill"
        spaceID = snapshot.spaceID
        parentID = snapshot.parentID
        position = snapshot.position
        isExpanded = snapshot.isExpanded
        isSplit = snapshot.isSplit
        splitRatio = snapshot.splitRatio
    }

    public var snapshot: PersistedTabFolder {
        PersistedTabFolder(
            id: id,
            name: name,
            symbolName: symbolName,
            spaceID: spaceID,
            parentID: parentID,
            position: position,
            isExpanded: isExpanded,
            isSplit: isSplit,
            splitRatio: splitRatio
        )
    }
}

@MainActor
@Observable
public final class TabSpace: Identifiable {
    public nonisolated let id: TabSpaceID
    public var name: String
    public var symbolName: String
    public var position: Int64
    public var lastSelectedTabID: TabID?

    public init(snapshot: PersistedTabSpace) {
        id = snapshot.id
        name = snapshot.name
        symbolName = snapshot.symbolName
        position = snapshot.position
        lastSelectedTabID = snapshot.lastSelectedTabID
    }

    public var snapshot: PersistedTabSpace {
        PersistedTabSpace(
            id: id,
            name: name,
            symbolName: symbolName,
            position: position,
            lastSelectedTabID: lastSelectedTabID
        )
    }
}

enum SidebarTreeItem: Identifiable {
    enum ItemID: Hashable {
        case tab(TabID)
        case folder(TabFolderID)
    }

    case tab(BrowserTab)
    case folder(TabFolder)

    var id: ItemID {
        switch self {
        case let .tab(tab): .tab(tab.id)
        case let .folder(folder): .folder(folder.id)
        }
    }

}

public enum SplitPaneSide: Sendable {
    case left
    case right
}

public struct MediaPermissionPrompt: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let tabID: TabID
    public let origin: SiteOrigin
    public let topLevelOrigin: SiteOrigin
    public let kind: MediaPermissionKind

    public var canAlwaysAllow: Bool {
        origin.allowsPersistentSensitivePermission
    }
}

public enum MediaPermissionAction: Sendable {
    case allowOnce
    case alwaysAllow
    case deny
}

public enum BrowsingDataCategory: String, CaseIterable, Identifiable, Sendable {
    case history
    case cookies
    case cache
    case localStorage
    case serviceWorkers
    case sitePermissions
    case downloadHistory
    case favicons

    public var id: Self { self }
}

public struct BookmarkSaveAnimation: Identifiable {
    public let id = UUID()
    public let sourcePoint: CGPoint?
    public let favicon: NSImage?
}

@MainActor
private struct PendingMediaPermissionRequest {
    let prompt: MediaPermissionPrompt
    let decisionHandler: @MainActor (Bool) -> Void
}

@MainActor
@Observable
public final class BrowserMemoryStatus {
    public fileprivate(set) var bytes: UInt64 = 0
    public fileprivate(set) var isEstimated = false

    fileprivate func update(bytes: UInt64, isEstimated: Bool) {
        if self.bytes != bytes {
            self.bytes = bytes
        }
        if self.isEstimated != isEstimated {
            self.isEstimated = isEstimated
        }
    }
}

@MainActor
@Observable
public final class BrowserTabBarPreferences {
    public static let layoutDefaultsKey = "BrowserTabBarLayout"
    public static let horizontalStyleDefaultsKey = "BrowserHorizontalTabBarStyle"
    public static let glassWindowFrameDefaultsKey = "BrowserShowsGlassWindowFrame"
    public static let glassFrameWithHiddenSidebarDefaultsKey = "BrowserShowsGlassFrameWithHiddenSidebar"
    public static let shared = BrowserTabBarPreferences()

    @ObservationIgnored private let defaults: UserDefaults

    public var layout: TabBarLayout {
        didSet {
            guard layout != oldValue else { return }
            defaults.set(layout.rawValue, forKey: Self.layoutDefaultsKey)
        }
    }

    public var horizontalStyle: HorizontalTabBarStyle {
        didSet {
            guard horizontalStyle != oldValue else { return }
            defaults.set(horizontalStyle.rawValue, forKey: Self.horizontalStyleDefaultsKey)
        }
    }

    public var showsGlassWindowFrame: Bool {
        didSet {
            guard showsGlassWindowFrame != oldValue else { return }
            defaults.set(showsGlassWindowFrame, forKey: Self.glassWindowFrameDefaultsKey)
        }
    }

    public var showsGlassFrameWithHiddenSidebar: Bool {
        didSet {
            guard showsGlassFrameWithHiddenSidebar != oldValue else { return }
            defaults.set(
                showsGlassFrameWithHiddenSidebar,
                forKey: Self.glassFrameWithHiddenSidebarDefaultsKey
            )
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.layout = defaults
            .string(forKey: Self.layoutDefaultsKey)
            .flatMap(TabBarLayout.init(rawValue:))
            ?? .vertical
        self.horizontalStyle = defaults
            .string(forKey: Self.horizontalStyleDefaultsKey)
            .flatMap(HorizontalTabBarStyle.init(rawValue:))
            ?? .standard
        self.showsGlassWindowFrame = defaults.bool(forKey: Self.glassWindowFrameDefaultsKey)
        self.showsGlassFrameWithHiddenSidebar = defaults.bool(
            forKey: Self.glassFrameWithHiddenSidebarDefaultsKey
        )
    }
}

@MainActor
@Observable
public final class BrowserWindowModel: WebEngineEventSink {
    private static let previewTipDismissedKey = "HasDismissedPreviewTip"

    public let isPrivate: Bool
    public private(set) var tabs: [BrowserTab] = []
    public private(set) var spaces: [TabSpace] = [
        TabSpace(snapshot: .default)
    ]
    public private(set) var selectedSpaceID: TabSpaceID = .default
    /// A live, non-persisted tab presented above the current page.
    /// Promoting it moves the same WebKit view into `tabs` without navigation.
    public private(set) var previewTab: BrowserTab?
    public private(set) var folders: [TabFolder] = []
    public var selectedTabID: TabID?
    public private(set) var selectedTabIDs: Set<TabID> = []
    public private(set) var draggingTabIDs: Set<TabID> = []
    public private(set) var draggingFolderID: TabFolderID?
    public private(set) var dismissedMediaTabIDs: Set<TabID> = []
    /// The pane a sidebar tab drag would land in, while it hovers the page area.
    public private(set) var splitDropSide: SplitPaneSide?
    /// Frame of the page area in window coordinates, published by the web surface.
    /// Read only while a drag is in flight, so it must not invalidate the view.
    @ObservationIgnored public var webSurfaceFrame: CGRect = .zero
    /// True once `restoreSession()` has found a stored session for this window.
    /// A first-run window never has one, which is what gates the welcome tour.
    public private(set) var didRestorePersistedSession = false
    public var renamingFolderID: TabFolderID?
    public let tabBarPreferences: BrowserTabBarPreferences
    public var sidebarMode: SidebarMode = .pinned
    public var isSidebarVisible = true
    public var topBarMode: SidebarMode = .pinned
    public var isTopBarVisible = true
    public var isOmniboxPresented = false
    public private(set) var isNewTabComposerPresented = false
    public var omniboxText = "" {
        didSet { refreshOmniboxSuggestions() }
    }
    public var omniboxError: String?
    public private(set) var omniboxHistory: [BrowsingHistoryEntry] = []
    public private(set) var omniboxSuggestions: [OmniboxSuggestion] = []
    @ObservationIgnored private var omniboxHistoryIndex = OmniboxHistoryIndex()
    @ObservationIgnored private var omniboxHistoryClearCount = 0
    @ObservationIgnored private var omniboxHistoryRevision = 0
    @ObservationIgnored private var omniboxHistoryNeedsReload = true
    @ObservationIgnored private var hasLoadedOmniboxHistory = false
    @ObservationIgnored private var pendingSearchHistoryWrites: [UUID: Task<Void, Never>] = [:]
    public var isFindPresented = false
    public var findText = ""
    public private(set) var isPreviewTipDismissed: Bool
    public var isDownloadsPresented = false
    public private(set) var mediaPermissionPrompt: MediaPermissionPrompt?
    public var isSitePermissionsPresented = false
    public private(set) var sitePermissions: [StoredSitePermission] = []
    public private(set) var isLoadingSitePermissions = false
    public private(set) var sitePermissionsError: String?
    public var isBrowsingHistoryPresented = false
    public private(set) var browsingHistory: [BrowsingHistoryEntry] = []
    public private(set) var browsingHistoryFavicons: [UUID: NSImage] = [:]
    public private(set) var isLoadingBrowsingHistory = false
    public private(set) var browsingHistoryError: String?
    public var isClearBrowsingDataPresented = false
    public var presentedSettingsSection: BrowserSettingsSection?
    public var selectedBrowsingDataCategories = Set(BrowsingDataCategory.allCases)
    public private(set) var isClearingBrowsingData = false
    public var clearBrowsingDataStatus: String?
    public private(set) var toastMessage: String?
    public private(set) var bookmarkSaveAnimation: BookmarkSaveAnimation?
    public private(set) var showsMemoryUsage: Bool
    @ObservationIgnored public let memoryStatus = BrowserMemoryStatus()
    public private(set) var searchEngine: SearchEngine
    public let downloadManager: DownloadManager
    public let passkeyAccessManager: PasskeyAccessManager
    public let faviconRepository: FaviconRepository
    public internal(set) var sideApps: [BrowserSideApp] = []
    public internal(set) var activeSideAppID: SideAppID?
    public internal(set) var lastOpenedSideAppID: SideAppID?
    public internal(set) var isSideAppPageContextButtonEnabled: Bool
    public internal(set) var isSendingSideAppContext = false
    public var openExtensionWindowRequest: (@MainActor (UUID) -> Void)?
    public var openWindowRequest: (@MainActor (_ isPrivate: Bool) -> Void)?

    private let repository: any SessionRepository
    private let sitePermissionRepository: any SitePermissionRepository
    private let browsingHistoryRepository: any BrowsingHistoryRepository
    let sideAppRepository: (any SideAppRepository)?
    @ObservationIgnored lazy var extensionManager = BrowserExtensionManager.shared
    @ObservationIgnored let websiteDataStore: WKWebsiteDataStore
    @ObservationIgnored var sideAppsPersistenceTask: Task<Void, Never>?
    @ObservationIgnored var pendingSideAppsSnapshot: [SideAppItem]?
    @ObservationIgnored var didRestoreSideApps = false
    @ObservationIgnored private var parser: OmniboxParser
    private let lifecyclePolicy = TabLifecyclePolicy()
    private let physicalMemoryBytes = ProcessInfo.processInfo.physicalMemory
    @ObservationIgnored private let lifecycleLogger = Logger(
        subsystem: "Browser",
        category: "lifecycle"
    )
    @ObservationIgnored private let lifecycleSignposter = OSSignposter(
        subsystem: "Browser",
        category: "lifecycle"
    )
    @ObservationIgnored private var closedTabs: [PersistedTab] = []
    @ObservationIgnored private var selectionAnchorID: TabID?
    @ObservationIgnored private var didRestore = false
    @ObservationIgnored private var isSessionReady = false
    @ObservationIgnored private var pendingExternalURLs: [URL] = []
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var persistenceTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSessionSnapshot: BrowserSessionSnapshot?
    @ObservationIgnored private var flushSessionImmediately = false
    @ObservationIgnored private var lifecycleTimerTask: Task<Void, Never>?
    @ObservationIgnored private var memoryUsageTask: Task<Void, Never>?
    @ObservationIgnored private var currentBrowserMemoryBytes: UInt64 = 0
    @ObservationIgnored private var pressureRecoveryTask: Task<Void, Never>?
    @ObservationIgnored private var pressureReconcileTask: Task<Void, Never>?
    @ObservationIgnored private var memoryPressureMonitor: MemoryPressureMonitor?
    @ObservationIgnored private var thermalObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var currentPressure: MemoryPressureLevel = .normal
    @ObservationIgnored private var applicationIsActive = true
    @ObservationIgnored private var pictureInPictureWindowVisible = true
    @ObservationIgnored weak var hostWindow: NSWindow?
    @ObservationIgnored private var acceptsMediaPermissionRequests = true
    @ObservationIgnored private var pressureSequence = 0
    @ObservationIgnored private var appliedPressureSequence = 0
    @ObservationIgnored private var pendingMediaPermissionRequests: [PendingMediaPermissionRequest] = []
    @ObservationIgnored private var sitePermissionManagementTask: Task<Void, Never>?
    @ObservationIgnored private var browsingHistoryManagementTask: Task<Void, Never>?
    @ObservationIgnored private var clearBrowsingDataTask: Task<Void, Never>?
    /// Most-recently-used tab order. This is intentionally independent from
    /// sidebar positions so closing a tab returns to browsing context.
    @ObservationIgnored private var tabActivationHistory: [TabID] = []

    public init(
        repository: any SessionRepository,
        sitePermissionRepository: any SitePermissionRepository,
        browsingHistoryRepository: any BrowsingHistoryRepository,
        sideAppRepository: (any SideAppRepository)? = nil,
        parser: OmniboxParser? = nil,
        downloadManager: DownloadManager? = nil,
        passkeyAccessManager: PasskeyAccessManager? = nil,
        faviconRepository: FaviconRepository? = nil,
        isPrivate: Bool = false,
        websiteDataStore: WKWebsiteDataStore? = nil,
        tabBarPreferences: BrowserTabBarPreferences? = nil
    ) {
        let storedSearchEngine = UserDefaults.standard
            .string(forKey: "DefaultSearchEngine")
            .flatMap(SearchEngine.init(rawValue:))
            ?? .duckDuckGo
        self.tabBarPreferences = tabBarPreferences ?? .shared
        self.repository = repository
        self.sitePermissionRepository = sitePermissionRepository
        self.browsingHistoryRepository = browsingHistoryRepository
        self.sideAppRepository = sideAppRepository
        self.isPrivate = isPrivate
        self.websiteDataStore = websiteDataStore
            ?? (isPrivate ? .nonPersistent() : .default())
        self.isSideAppPageContextButtonEnabled = SideAppSettings.isPageContextButtonEnabled()
        self.showsMemoryUsage = UserDefaults.standard.bool(
            forKey: "ShowsBrowserMemoryUsage"
        )
        self.isPreviewTipDismissed = UserDefaults.standard.bool(
            forKey: Self.previewTipDismissedKey
        )
        self.searchEngine = storedSearchEngine
        self.parser = parser ?? OmniboxParser(searchEngine: storedSearchEngine)
        self.downloadManager = downloadManager ?? DownloadManager()
        self.passkeyAccessManager = passkeyAccessManager ?? .shared
        self.faviconRepository = faviconRepository
            ?? FaviconRepository(persistsToDisk: !isPrivate)
        self.sideApps = SideAppItem.makeDefaultItems().map(BrowserSideApp.init(item:))
        spaces[0].name = BrowserLocalization.string("space_default_name", 1)
        Self.removeLegacyTabSnapshotCache()
    }

    public var activeTab: BrowserTab? {
        tabs.first { $0.id == selectedTabID }
    }

    public var tabBarLayout: TabBarLayout {
        tabBarPreferences.layout
    }

    public var horizontalTabBarStyle: HorizontalTabBarStyle {
        tabBarPreferences.horizontalStyle
    }

    public var showsGlassWindowFrame: Bool {
        tabBarPreferences.showsGlassWindowFrame
    }

    public var showsGlassFrameWithHiddenSidebar: Bool {
        tabBarPreferences.showsGlassFrameWithHiddenSidebar
    }

    /// Whether the glass window frame and rounded page corners are currently active.
    public var isGlassWindowFrameActive: Bool {
        guard showsGlassWindowFrame else { return false }
        if tabBarLayout == .vertical, sidebarMode == .autoHide {
            return showsGlassFrameWithHiddenSidebar
        }
        return true
    }

    public var isTopChromeVisible: Bool {
        tabBarLayout == .horizontal
    }

    /// Whether `⌘L` / clicking the address bar edits inline inside the top
    /// toolbar instead of opening the centered overlay.
    public var usesInlineTopOmnibox: Bool {
        tabBarLayout == .horizontal
            && horizontalTabBarStyle == .standard
            && !isNewTabComposerPresented
    }

    public var showsWindowTrafficLights: Bool {
        switch tabBarLayout {
        case .vertical: isSidebarVisible
        case .horizontal: true
        }
    }

    public func setTabBarLayout(_ layout: TabBarLayout) {
        tabBarPreferences.layout = layout
        if layout == .horizontal {
            topBarMode = .pinned
            isTopBarVisible = true
        } else {
            isSidebarVisible = sidebarMode == .pinned
        }
    }

    public func setHorizontalTabBarStyle(_ style: HorizontalTabBarStyle) {
        tabBarPreferences.horizontalStyle = style
    }

    public func setShowsGlassWindowFrame(_ enabled: Bool) {
        tabBarPreferences.showsGlassWindowFrame = enabled
    }

    public func setShowsGlassFrameWithHiddenSidebar(_ enabled: Bool) {
        tabBarPreferences.showsGlassFrameWithHiddenSidebar = enabled
    }

    public func toggleGlassWindowFrame() {
        setShowsGlassWindowFrame(!showsGlassWindowFrame)
    }

    public func toggleTabBarLayout() {
        setTabBarLayout(tabBarLayout == .vertical ? .horizontal : .vertical)
    }

    public func selectAdjacentTab(by offset: Int) {
        let ordered = orderedSpaceTabs
        guard ordered.count > 1, offset != 0 else { return }
        let currentIndex = selectedTabID.flatMap { id in
            ordered.firstIndex { $0.id == id }
        } ?? 0
        let count = ordered.count
        let destination = ((currentIndex + offset) % count + count) % count
        selectTab(ordered[destination].id)
    }

    /// Selects a tab using 1-based visual indexing (`1...8`), with `9` selecting the last tab.
    public func selectTab(atVisualIndex index: Int) {
        let ordered = orderedSpaceTabs
        guard !ordered.isEmpty, index >= 1 else { return }
        if index == 9 {
            selectTab(ordered[ordered.count - 1].id)
        } else if index - 1 < ordered.count {
            selectTab(ordered[index - 1].id)
        }
    }

    /// Tabs in the current space in visual display order (pinned first, then tree order).
    public var orderedSpaceTabs: [BrowserTab] {
        var result = pinnedTabs

        func appendAll(in parentID: TabFolderID?) {
            for item in sidebarItems(in: parentID) {
                switch item {
                case let .tab(tab):
                    result.append(tab)
                case let .folder(folder):
                    appendAll(in: folder.id)
                }
            }
        }

        appendAll(in: nil)
        return result
    }

    public var sidebarMediaTab: BrowserTab? {
        tabs
            .filter {
                $0.engine != nil
                    && $0.mediaPlayback != nil
                    && !dismissedMediaTabIDs.contains($0.id)
            }
            .sorted { lhs, rhs in
                if lhs.mediaPlayback?.isPlaying != rhs.mediaPlayback?.isPlaying {
                    return lhs.mediaPlayback?.isPlaying == true
                }
                if (lhs.id == selectedTabID) != (rhs.id == selectedTabID) {
                    return lhs.id == selectedTabID
                }
                return lhs.lastInteractionAt > rhs.lastInteractionAt
            }
            .first
    }

    public func dismissMediaPlayer(for id: TabID) {
        dismissedMediaTabIDs.insert(id)
    }

    public var selectedSpace: TabSpace? {
        spaces.first { $0.id == selectedSpaceID }
    }

    public var sortedSpaces: [TabSpace] {
        spaces.sorted { $0.position < $1.position }
    }

    public var isBookmarksSpace: Bool { selectedSpaceID == .bookmarks }

    public var currentSpaceFolders: [TabFolder] {
        folders.filter { $0.spaceID == selectedSpaceID }
    }

    /// The two tabs currently visible in the split workspace, ordered left to right.
    public var activeSplitTabs: [BrowserTab] {
        guard let selectedTabID,
              let split = splitFolder(containing: selectedTabID)
        else { return [] }
        return splitTabs(in: split.id)
    }

    public var activeSplitFolderID: TabFolderID? {
        guard let selectedTabID else { return nil }
        return splitFolder(containing: selectedTabID)?.id
    }

    public var activeSplitRatio: Double {
        guard let activeSplitFolderID else { return 0.5 }
        return folder(activeSplitFolderID)?.splitRatio ?? 0.5
    }

    public var isComposingNewTab: Bool {
        isOmniboxPresented && isNewTabComposerPresented
    }

    public var pinnedTabs: [BrowserTab] {
        tabs
            .filter { $0.spaceID == selectedSpaceID && $0.isPinned }
            .sorted { $0.position < $1.position }
    }

    public var regularTabs: [BrowserTab] {
        tabs
            .filter { $0.spaceID == selectedSpaceID && !$0.isPinned }
            .sorted { $0.position < $1.position }
    }

    public var selectedTabCount: Int { selectedTabIDs.count }

    public var omniboxTabSuggestions: [OmniboxSuggestion] {
        tabs.filter { $0.spaceID == selectedSpaceID && $0.url != nil }
            .sorted { $0.id == selectedTabID && $1.id != selectedTabID }
            .map { tab in
                OmniboxSuggestion(
                    id: "tab:" + tab.id.rawValue.uuidString,
                    title: tab.displayTitle,
                    detail: tab.url?.absoluteString ?? "",
                    kind: .tab(tab.id)
                )
            }
    }

    public func refreshOmniboxSuggestions() {
        guard isOmniboxPresented else { return }
        omniboxSuggestions = OmniboxSuggestions.make(
            query: omniboxText, tabs: omniboxTabSuggestions, index: omniboxHistoryIndex
        )
    }

    public static let omniboxHistoryClearedNotification = Notification.Name("PointBrowsingHistoryCleared")

    public func invalidateOmniboxHistory() {
        omniboxHistoryRevision += 1
        omniboxHistoryNeedsReload = true
        hasLoadedOmniboxHistory = false
        omniboxHistory = []
        omniboxHistoryIndex = OmniboxHistoryIndex()
        refreshOmniboxSuggestions()
    }

    func refreshOmniboxHistoryIfNeeded() async {
        guard omniboxHistoryNeedsReload
                || !hasLoadedOmniboxHistory
                || !pendingSearchHistoryWrites.isEmpty
        else {
            refreshOmniboxSuggestions()
            return
        }
        await refreshOmniboxHistory()
    }

    public func refreshOmniboxHistory() async {
        refreshOmniboxSuggestions()
        guard !isPrivate, omniboxHistoryClearCount == 0 else {
            omniboxHistory = []
            omniboxHistoryIndex = OmniboxHistoryIndex()
            hasLoadedOmniboxHistory = false
            omniboxHistoryNeedsReload = true
            refreshOmniboxSuggestions()
            return
        }
        let revision = omniboxHistoryRevision
        await finishPendingSearchHistoryWrites()
        let entries = (try? await browsingHistoryRepository.recent(limit: 5_000)) ?? []
        let index = await Task.detached(priority: .userInitiated) {
            OmniboxHistoryIndex(entries)
        }.value
        guard !Task.isCancelled, revision == omniboxHistoryRevision, omniboxHistoryClearCount == 0 else { return }
        omniboxHistory = entries
        omniboxHistoryIndex = index
        hasLoadedOmniboxHistory = true
        omniboxHistoryNeedsReload = false
        refreshOmniboxSuggestions()
    }

    public func activateOmniboxSuggestion(_ suggestion: OmniboxSuggestion) {
        switch suggestion.kind {
        case let .tab(id):
            selectOpenTabFromOmnibox(id)
        case let .search(query):
            omniboxText = query
            submitOmnibox(destination: parser.searchDestination(for: query))
        case let .page(url), let .site(url):
            omniboxText = url.absoluteString
            submitOmnibox()
        }
    }

    private func finishPendingSearchHistoryWrites() async {
        for task in pendingSearchHistoryWrites.values { await task.value }
    }

    private func recordOmniboxSearch(_ url: URL) {
        guard !isPrivate else { return }
        omniboxHistoryNeedsReload = true
        let query = omniboxText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let repository = browsingHistoryRepository
        let id = UUID()
        pendingSearchHistoryWrites[id] = Task { @MainActor [weak self] in
            _ = try? await repository.recordVisit(url: url, title: query, visitedAt: Date())
            self?.pendingSearchHistoryWrites.removeValue(forKey: id)
        }
    }

    public var matchingTabs: [BrowserTab] {
        let query = omniboxText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return tabs.filter {
            $0.spaceID == selectedSpaceID
                && (
            $0.displayTitle.localizedCaseInsensitiveContains(query)
                || ($0.url?.absoluteString.localizedCaseInsensitiveContains(query) ?? false)
                )
        }
    }

    public func restoreSession() async {
        guard !didRestore else { return }
        didRestore = true
        _ = await passkeyAccessManager.prepareForWebBrowsing()
        await downloadManager.restoreHistory()
        await restoreSideApps()
        startLifecycleMonitoring()

        do {
            if let snapshot = try await repository.load() {
                didRestorePersistedSession = true
                spaces = snapshot.spaces.map(TabSpace.init(snapshot:))
                for (index, space) in sortedSpaces.enumerated()
                where space.name == "space_default_name"
                    || (space.id == .default && space.name == "Space 1") {
                    space.name = BrowserLocalization.string("space_default_name", index + 1)
                }
                if let bookmarks = space(.bookmarks) {
                    bookmarks.name = BrowserLocalization.string("bookmarks_space")
                    bookmarks.symbolName = "bookmark.fill"
                }
                selectedSpaceID = spaces.contains { $0.id == snapshot.selectedSpaceID }
                    ? snapshot.selectedSpaceID
                    : spaces[0].id
                folders = snapshot.folders.map(TabFolder.init(snapshot:))
                tabs = snapshot.tabs
                    .filter { $0.url != nil }
                    .sorted { $0.position < $1.position }
                    .map(BrowserTab.init(snapshot:))
                sanitizeFolderTree()
                for tab in tabs {
                    loadRestoredFavicon(for: tab, allowNetwork: tab.spaceID == selectedSpaceID)
                }
                guard !tabs.isEmpty else {
                    sidebarMode = snapshot.sidebarMode
                    isSidebarVisible = snapshot.sidebarMode == .pinned
                    newTab()
                    markSessionReady()
                    return
                }
                selectedTabID = snapshot.selectedTabID.flatMap { selected in
                    tabs.contains { $0.id == selected && $0.spaceID == selectedSpaceID }
                        ? selected
                        : nil
                } ?? rememberedTabID(in: selectedSpaceID)
                    ?? tabs.first(where: { $0.spaceID == selectedSpaceID })?.id
                selectedTabIDs = Set(selectedTabID.map { [$0] } ?? [])
                selectionAnchorID = selectedTabID
                sidebarMode = snapshot.sidebarMode
                isSidebarVisible = snapshot.sidebarMode == .pinned
                if selectedTabID == nil {
                    newTab()
                } else {
                    activateSelectedTabIfNeeded()
                }
                markSessionReady()
                return
            }
        } catch {
            omniboxError = BrowserLocalization.string(
                "session_restore_failed",
                error.localizedDescription
            )
        }

        newTab()
        markSessionReady()
    }

    public func openExternalURL(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return
        }
        guard isSessionReady else {
            pendingExternalURLs.append(url)
            return
        }
        openExternalWebURL(url)
    }

    var extensionSidePanel: BrowserExtensionSidePanel?

    var currentPageURL: URL? {
        guard let tab = activeTab else { return nil }
        // Read the observable snapshot even with a live engine so SwiftUI reacts to URL changes.
        let snapshotURL = tab.url
        return tab.engine?.url ?? snapshotURL
    }

    var chromeWebStoreExtensionID: String? {
        guard !isPrivate, let url = currentPageURL else { return nil }
        return try? ChromeWebStoreInstaller.extensionID(from: url.absoluteString)
    }

    public func copyActivePageURL(to pasteboard: NSPasteboard = .general) {
        guard let url = currentPageURL else { return }
        pasteboard.clearContents()
        guard pasteboard.setString(url.absoluteString, forType: .string) else {
            showToast(BrowserLocalization.string("copy_failed"))
            return
        }
        showToast(BrowserLocalization.string("address_copied"))
    }

    public func makeDefaultBrowser() {
        DefaultBrowserService.makeDefaultBrowser { [weak self] error in
            self?.showDefaultBrowserResult(error: error)
        }
    }

    public func requestPasskeyAccess() {
        let previousState = passkeyAccessManager.refreshState()
        passkeyAccessManager.requestAccess { [weak self] state in
            if previousState != .authorized,
               state == .authorized,
               let tab = self?.activeTab {
                tab.engine?.reload(fallbackURL: tab.url)
            }
            self?.showPasskeyAccessResult(state)
        }
    }

    public func presentSitePermissions() {
        isSitePermissionsPresented = true
        reloadSitePermissions()
    }

    public func dismissSitePermissions() {
        isSitePermissionsPresented = false
        sitePermissionManagementTask?.cancel()
        sitePermissionManagementTask = nil
    }

    public func revokeSitePermission(_ permission: StoredSitePermission) {
        sitePermissionManagementTask?.cancel()
        isLoadingSitePermissions = true
        sitePermissionsError = nil
        let repository = sitePermissionRepository
        sitePermissionManagementTask = Task { @MainActor [weak self] in
            do {
                try await repository.remove(
                    for: permission.origin,
                    kind: permission.kind
                )
                let permissions = try await repository.permissions()
                guard !Task.isCancelled, let self else { return }
                sitePermissions = permissions
                isLoadingSitePermissions = false
                if permission.decision == .allow {
                    stopMediaCapture(for: [permission.origin])
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                isLoadingSitePermissions = false
                sitePermissionsError = BrowserLocalization.string(
                    "revoke_permission_failed",
                    error.localizedDescription
                )
            }
        }
    }

    public func clearSitePermissions() {
        let allowedOrigins = Set(
            sitePermissions.lazy
                .filter { $0.decision == .allow }
                .map(\.origin)
        )
        sitePermissionManagementTask?.cancel()
        isLoadingSitePermissions = true
        sitePermissionsError = nil
        let repository = sitePermissionRepository
        sitePermissionManagementTask = Task { @MainActor [weak self] in
            do {
                try await repository.removeAll()
                guard !Task.isCancelled, let self else { return }
                sitePermissions = []
                isLoadingSitePermissions = false
                stopMediaCapture(for: allowedOrigins)
            } catch {
                guard !Task.isCancelled, let self else { return }
                isLoadingSitePermissions = false
                sitePermissionsError = BrowserLocalization.string(
                    "clear_permissions_failed",
                    error.localizedDescription
                )
            }
        }
    }

    public func presentBrowsingHistory() {
        dismissOmnibox()
        isSitePermissionsPresented = false
        sitePermissionManagementTask?.cancel()
        sitePermissionManagementTask = nil
        isBrowsingHistoryPresented = true
        reloadBrowsingHistory()
    }

    public func dismissBrowsingHistory() {
        isBrowsingHistoryPresented = false
        browsingHistoryManagementTask?.cancel()
        browsingHistoryManagementTask = nil
        browsingHistoryFavicons = [:]
    }

    public func openBrowsingHistoryEntry(_ entry: BrowsingHistoryEntry) {
        dismissBrowsingHistory()
        navigate(to: entry.url)
    }

    public func clearBrowsingHistory() {
        omniboxHistoryRevision += 1
        omniboxHistoryClearCount += 1
        omniboxHistoryNeedsReload = true
        hasLoadedOmniboxHistory = false
        omniboxHistory = []
        omniboxHistoryIndex = OmniboxHistoryIndex()
        refreshOmniboxSuggestions()
        browsingHistoryManagementTask?.cancel()
        isLoadingBrowsingHistory = true
        browsingHistoryError = nil
        let repository = browsingHistoryRepository
        browsingHistoryManagementTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                omniboxHistoryClearCount -= 1
                omniboxHistoryRevision += 1
            }
            do {
                await finishPendingSearchHistoryWrites()
                try await repository.removeAll()
                NotificationCenter.default.post(name: Self.omniboxHistoryClearedNotification, object: nil)
                guard !Task.isCancelled else { return }
                browsingHistory = []
                browsingHistoryFavicons = [:]
                isLoadingBrowsingHistory = false
            } catch {
                guard !Task.isCancelled else { return }
                isLoadingBrowsingHistory = false
                browsingHistoryError = BrowserLocalization.string(
                    "clear_history_failed",
                    error.localizedDescription
                )
            }
        }
    }

    public func presentClearBrowsingData() {
        dismissOmnibox()
        dismissSitePermissions()
        dismissBrowsingHistory()
        clearBrowsingDataStatus = nil
        isClearBrowsingDataPresented = true
    }

    public func dismissClearBrowsingData() {
        guard !isClearingBrowsingData else { return }
        isClearBrowsingDataPresented = false
        clearBrowsingDataTask?.cancel()
        clearBrowsingDataTask = nil
    }

    public func presentSettings(_ section: BrowserSettingsSection = .general) {
        dismissOmnibox()
        dismissSitePermissions()
        dismissBrowsingHistory()
        isClearBrowsingDataPresented = false
        presentedSettingsSection = section
        if let existing = tabs.first(where: { $0.isSettings && $0.spaceID == selectedSpaceID }) {
            selectTab(existing.id)
        } else {
            let settings = BrowserTab(snapshot: PersistedTab(
                id: TabID(), title: BrowserLocalization.string("settings_title"),
                url: nil, isPinned: false, spaceID: selectedSpaceID,
                position: nextPosition(in: nil)
            ))
            settings.isSettings = true
            tabs.append(settings)
            selectTab(settings.id)
        }
    }

    public func dismissSettings() {
        if let tab = activeTab, tab.isSettings { closeTab(tab.id) }
        presentedSettingsSection = nil
    }

    public func clearSelectedBrowsingData() {
        guard !selectedBrowsingDataCategories.isEmpty,
              !isClearingBrowsingData
        else { return }

        let categories = selectedBrowsingDataCategories
        let historyRepository = browsingHistoryRepository
        let permissionRepository = sitePermissionRepository
        let faviconRepository = faviconRepository
        isClearingBrowsingData = true
        if categories.contains(.history) {
            omniboxHistoryClearCount += 1
            omniboxHistoryRevision += 1
            omniboxHistoryNeedsReload = true
            hasLoadedOmniboxHistory = false
            omniboxHistory = []
            omniboxHistoryIndex = OmniboxHistoryIndex()
            refreshOmniboxSuggestions()
        }
        clearBrowsingDataStatus = nil

        clearBrowsingDataTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if categories.contains(.history) {
                    omniboxHistoryClearCount -= 1
                    omniboxHistoryRevision += 1
                }
            }
            do {
                var websiteDataTypes: Set<String> = []
                if categories.contains(.cookies) {
                    websiteDataTypes.insert(WKWebsiteDataTypeCookies)
                }
                if categories.contains(.cache) {
                    websiteDataTypes.formUnion([
                        WKWebsiteDataTypeDiskCache,
                        WKWebsiteDataTypeMemoryCache,
                        WKWebsiteDataTypeOfflineWebApplicationCache
                    ])
                }
                if categories.contains(.localStorage) {
                    websiteDataTypes.formUnion([
                        WKWebsiteDataTypeLocalStorage,
                        WKWebsiteDataTypeIndexedDBDatabases,
                        WKWebsiteDataTypeWebSQLDatabases
                    ])
                }
                if categories.contains(.serviceWorkers) {
                    websiteDataTypes.insert(WKWebsiteDataTypeServiceWorkerRegistrations)
                }
                if !websiteDataTypes.isEmpty {
                    await websiteDataStore.removeData(
                        ofTypes: websiteDataTypes,
                        modifiedSince: .distantPast
                    )
                }

                if categories.contains(.history) {
                    omniboxHistoryRevision += 1
                    await finishPendingSearchHistoryWrites()
                    try await historyRepository.removeAll()
                    NotificationCenter.default.post(name: Self.omniboxHistoryClearedNotification, object: nil)
                    omniboxHistory = []
                    browsingHistory = []
                    browsingHistoryFavicons = [:]
                }
                if categories.contains(.sitePermissions) {
                    try await permissionRepository.removeAll()
                    sitePermissions = []
                }
                if categories.contains(.downloadHistory) {
                    downloadManager.clearInactive()
                    await downloadManager.flushHistory()
                }
                if categories.contains(.favicons) {
                    try await faviconRepository.clearAllCaches()
                    for tab in tabs {
                        tab.faviconTask?.cancel()
                        tab.favicon = nil
                        tab.faviconURL = nil
                    }
                    browsingHistoryFavicons = [:]
                    persist()
                }

                if !websiteDataTypes.isEmpty {
                    for tab in tabs {
                        tab.engine?.reload(fallbackURL: tab.url)
                    }
                }
                guard !Task.isCancelled else { return }
                isClearingBrowsingData = false
                clearBrowsingDataStatus = BrowserLocalization.string(
                    "selected_data_removed"
                )
            } catch {
                guard !Task.isCancelled else { return }
                isClearingBrowsingData = false
                clearBrowsingDataStatus = BrowserLocalization.string(
                    "some_data_may_be_removed",
                    error.localizedDescription
                )
            }
        }
    }

    public func dispatch(_ command: BrowserCommand) {
        switch command {
        case let .newTab(background):
            newTab(background: background)
        case let .closeTab(id):
            closeTab(id)
        case .reopenClosedTab:
            reopenClosedTab()
        case let .selectTab(id):
            selectTab(id)
        case let .moveTab(id, before):
            moveTab(id, before: before)
        case let .pinTab(id, isPinned):
            setPinned(isPinned, for: id)
        case let .load(id, destination):
            navigate(tabID: id, to: destination)
        case let .goBack(id):
            goBack(tabID: id)
        case let .goForward(id):
            goForward(tabID: id)
        case let .reload(id, bypassCache):
            guard let tab = tab(id) else { return }
            let engine = ensureEngine(for: tab)
            tab.hasLoadedInitialURL = true
            engine.reload(
                bypassingCache: bypassCache,
                fallbackURL: tab.url
            )
        case let .stop(id):
            tab(id)?.engine?.stop()
        case .toggleSidebar:
            toggleChromeMode()
        case .toggleTabBarLayout:
            toggleTabBarLayout()
        case let .setTabBarLayout(layout):
            setTabBarLayout(layout)
        case let .setHorizontalTabBarStyle(style):
            setHorizontalTabBarStyle(style)
        case let .selectAdjacentTab(offset):
            selectAdjacentTab(by: offset)
        case let .selectTabAtIndex(index):
            selectTab(atVisualIndex: index)
        case .focusOmnibox:
            presentOmnibox()
        case .findInPage:
            isFindPresented = true
        }
    }

    public func handleNavigationSwipe(
        _ direction: NavigationSwipeDirection
    ) -> Bool {
        guard let selectedTabID,
              let tab = tab(selectedTabID),
              tab.pendingNavigationHistoryIndex == nil
        else { return false }

        switch direction {
        case .back:
            guard tab.navigationHistory.backIndex != nil else { return false }
            goBack(tabID: selectedTabID)
        case .forward:
            guard tab.navigationHistory.forwardIndex != nil else { return false }
            goForward(tabID: selectedTabID)
        }
        return tab.pendingNavigationHistoryIndex != nil
    }

    @discardableResult
    public func switchSpace(by offset: Int) -> Bool {
        guard let destination = spaceDestinationIndex(by: offset) else { return false }
        let ordered = sortedSpaces
        selectSpace(ordered[destination].id)
        return true
    }

    public func canSwitchSpace(by offset: Int) -> Bool {
        spaceDestinationIndex(by: offset) != nil
    }

    private func spaceDestinationIndex(by offset: Int) -> Int? {
        let ordered = sortedSpaces
        guard ordered.count > 1,
              let index = ordered.firstIndex(where: { $0.id == selectedSpaceID })
        else { return nil }
        let destination = index + offset
        return ordered.indices.contains(destination) ? destination : nil
    }

    public func selectSpace(_ id: TabSpaceID) {
        guard id != selectedSpaceID, spaces.contains(where: { $0.id == id }) else { return }
        selectedSpace?.lastSelectedTabID = selectedTabID
        backgroundVisibleTabs()
        dismissPreview()
        dismissOmnibox()
        selectedSpaceID = id
        selectedTabID = rememberedTabID(in: id)
            ?? tabs.first(where: { $0.spaceID == id })?.id
        selectedTabIDs = Set(selectedTabID.map { [$0] } ?? [])
        selectionAnchorID = selectedTabID
        renamingFolderID = nil
        for tab in tabs where tab.spaceID == id && tab.favicon == nil {
            loadRestoredFavicon(for: tab, allowNetwork: true)
        }
        activateSelectedTabIfNeeded()
        omniboxText = activeTab?.url?.absoluteString ?? ""
        reconcileLifecycle()
        if selectedTabID == nil {
            newTab()
        }
        persist(syncExtensions: false)
    }

    @discardableResult
    public func createSpace() -> TabSpaceID {
        let id = TabSpaceID()
        let ordinal = spaces.count + 1
        spaces.append(
            TabSpace(
                snapshot: PersistedTabSpace(
                    id: id,
                    name: BrowserLocalization.string("space_default_name", ordinal),
                    symbolName: "circle.grid.2x2.fill",
                    position: (spaces.map(\.position).max() ?? 0) + 1024
                )
            )
        )
        selectSpace(id)
        return id
    }

    public func renameSpace(_ id: TabSpaceID, to proposedName: String) {
        guard id != .bookmarks, let space = space(id) else { return }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        space.name = name
        persist()
    }

    public func setSpaceSymbol(_ symbolName: String, for id: TabSpaceID) {
        guard id != .bookmarks, let space = space(id), !symbolName.isEmpty else { return }
        space.symbolName = symbolName
        persist()
    }

    public func deleteSpace(_ id: TabSpaceID) {
        guard id != .bookmarks, spaces.count > 1, let removed = space(id) else { return }
        let destination = sortedSpaces.first { $0.id != id }!
        let movingFolderIDs = Set(folders.filter { $0.spaceID == id }.map(\.id))
        for folder in folders where movingFolderIDs.contains(folder.id) {
            folder.spaceID = destination.id
        }
        var rootPosition = nextPosition(in: nil, spaceID: destination.id)
        for folder in folders where movingFolderIDs.contains(folder.id) && folder.parentID == nil {
            folder.position = rootPosition
            rootPosition += 1024
        }
        for tab in tabs where tab.spaceID == id {
            tab.spaceID = destination.id
            if tab.isPinned {
                tab.position = nextPinnedPosition(in: destination.id)
            } else if tab.folderID == nil {
                tab.position = rootPosition
                rootPosition += 1024
            }
        }
        spaces.removeAll { $0.id == removed.id }
        if selectedSpaceID == id {
            backgroundVisibleTabs()
            selectedSpaceID = destination.id
            selectedTabID = destination.lastSelectedTabID
                ?? tabs.first(where: { $0.spaceID == destination.id })?.id
            selectedTabIDs = Set(selectedTabID.map { [$0] } ?? [])
            selectionAnchorID = selectedTabID
            activateSelectedTabIfNeeded()
        }
        normalizeAllSiblingPositions()
        reconcileLifecycle()
        persist()
    }

    public func newTab(background: Bool = false) {
        guard !background else { return }

        if isComposingNewTab {
            dismissOmnibox()
        } else {
            omniboxError = nil
            omniboxText = ""
            isNewTabComposerPresented = true
            isOmniboxPresented = true
        }
    }

    public func dismissPreview() {
        guard let previewTab else { return }
        cancelMediaPermissionRequests(for: previewTab.id)
        dispose(tab: previewTab)
        self.previewTab = nil
    }

    public func expandPreviewToTab() {
        guard let previewTab else { return }

        dismissOmnibox()
        self.previewTab = nil
        previewTab.folderID = nil
        previewTab.isPinned = false
        previewTab.spaceID = selectedSpaceID
        previewTab.position = nextPosition(in: nil)
        previewTab.lifecycleState = .active
        tabs.append(previewTab)
        selectTab(previewTab.id)
        reconcileLifecycle()
        persist()
    }

    public func closeTab(_ id: TabID) {
        dissolveSplitContaining(id)
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let removedFolderID = tabs[index].folderID
        let wasSelected = selectedTabID == id
        if !tabs[index].isSettings { closedTabs.insert(tabs[index].snapshot, at: 0) }
        closedTabs = Array(closedTabs.prefix(50))
        cancelMediaPermissionRequests(for: id)
        dispose(tab: tabs[index])
        tabs.remove(at: index)
        tabActivationHistory.removeAll { $0 == id }
        selectedTabIDs.remove(id)
        if selectionAnchorID == id {
            selectionAnchorID = nil
        }

        let remainingSpaceTabs = tabs.filter { $0.spaceID == selectedSpaceID }
        if remainingSpaceTabs.isEmpty {
            selectedTabID = nil
            dismissOmnibox()
            newTab()
            reconcileLifecycle()
            persist()
            return
        }

        if wasSelected {
            let next = mostRecentlyActiveTab(in: selectedSpaceID)
                ?? remainingSpaceTabs.first
            if let next { selectTab(next.id) }
        }
        normalizeSiblingPositions(in: removedFolderID)
        reconcileLifecycle()
        persist()
    }

    public func transferSelectedTabsToNewWindow() {
        guard !isPrivate, let openWindowRequest else { return }
        let ids = selectedTabIDs.isEmpty
            ? Set(selectedTabID.map { [$0] } ?? [])
            : selectedTabIDs
        let movingTabs = orderedTabs(in: ids)
        guard !movingTabs.isEmpty else { return }

        dissolveSplits(containing: ids)

        let movingIDs = Set(movingTabs.map(\.id))
        extensionManager.prepareTransfer(movingIDs, from: self)
        tabs.removeAll { movingIDs.contains($0.id) }
        selectedTabIDs.subtract(movingIDs)
        if selectionAnchorID.map(movingIDs.contains) == true {
            selectionAnchorID = nil
        }
        for tab in movingTabs {
            tab.folderID = nil
            tab.isPinned = false
        }

        if tabs.allSatisfy({ $0.spaceID != selectedSpaceID }) {
            selectedTabID = nil
            selectedTabIDs = []
            dismissOmnibox()
            newTab()
        } else if selectedTabID.map(movingIDs.contains) == true,
                  let next = tabs.first(where: { $0.spaceID == selectedSpaceID }) {
            selectTab(next.id)
        }
        normalizeAllSiblingPositions()
        BrowserWindowTransferCenter.shared.stage(movingTabs)
        persist()
        openWindowRequest(false)
    }

    public func adoptTransferredTabs(_ transferredTabs: [BrowserTab]) {
        guard !isPrivate, !transferredTabs.isEmpty else { return }
        dismissOmnibox()
        for (index, tab) in transferredTabs.enumerated() {
            tab.folderID = nil
            tab.isPinned = false
            tab.spaceID = selectedSpaceID
            tab.position = nextPosition(in: nil) + Int64(index) * 1024
            tab.engine?.eventSink = self
            tabs.append(tab)
        }
        selectTab(transferredTabs[0].id)
        reconcileLifecycle()
        persist()
    }

    public func reopenClosedTab() {
        guard let index = closedTabs.firstIndex(where: { $0.url != nil }) else { return }
        var snapshot = closedTabs.remove(at: index)
        snapshot.folderID = nil
        snapshot.spaceID = selectedSpaceID
        snapshot.position = nextPosition(in: nil)
        let restored = BrowserTab(snapshot: snapshot)
        tabs.append(restored)
        loadRestoredFavicon(for: restored)
        selectTab(restored.id)
        persist()
    }

    public func selectTab(_ id: TabID, extendingSelection: Bool = false) {
        guard let requestedTab = tab(id) else { return }
        if id != selectedTabID,
           requestedTab.spaceID == selectedSpaceID,
           !activeSplitTabs.contains(where: { $0.id == id }) {
            requestAutomaticPictureInPictureForVisibleTabs()
        }
        if requestedTab.spaceID != selectedSpaceID {
            selectedSpace?.lastSelectedTabID = selectedTabID
            backgroundVisibleTabs()
            selectedSpaceID = requestedTab.spaceID
            selectedTabIDs = []
            selectionAnchorID = nil
        }
        if extendingSelection,
           let anchor = selectionAnchorID,
           let anchorIndex = tabSelectionOrder.firstIndex(where: { $0.id == anchor }),
           let targetIndex = tabSelectionOrder.firstIndex(where: { $0.id == id }) {
            let bounds = min(anchorIndex, targetIndex)...max(anchorIndex, targetIndex)
            selectedTabIDs = Set(bounds.map { tabSelectionOrder[$0].id })
        } else {
            selectedTabIDs = [id]
            selectionAnchorID = id
        }
        let now = Date()
        if let activeTab, activeTab.id != id, activeTab.lifecycleState != .crashed {
            activeTab.lifecycleState = .liveBackground
            activeTab.evictionGraceUntil = max(
                activeTab.evictionGraceUntil,
                now.addingTimeInterval(5)
            )
            activeTab.engine?.refreshMediaPlaybackState()
        }
        selectedTabID = id
        selectedSpace?.lastSelectedTabID = id
        activateSelectedTabIfNeeded()
        if mediaPermissionPrompt?.tabID != id {
            mediaPermissionPrompt = nil
        }
        presentNextMediaPermissionIfPossible()
        omniboxText = activeTab?.url?.absoluteString ?? ""
        reconcileLifecycle(now: now)
        persist(syncExtensions: false)
    }

    public func moveTab(_ id: TabID, before targetID: TabID?) {
        moveTabs([id], before: targetID)
    }

    /// Saves a copy of an existing tab without moving or closing the source tab.
    public func saveTabAsBookmark(_ id: TabID, sourcePoint: CGPoint? = nil) {
        guard let tab = tab(id), let url = tab.url else { return }
        saveBookmark(
            url: url,
            title: tab.displayTitle,
            favicon: tab.favicon,
            faviconURL: tab.faviconURL,
            sourcePoint: sourcePoint
        )
    }

    public func saveLinkAsBookmark(
        _ url: URL,
        title: String? = nil,
        sourcePoint: CGPoint? = nil
    ) {
        saveBookmark(
            url: url,
            title: title,
            favicon: nil,
            faviconURL: nil,
            sourcePoint: sourcePoint
        )
    }

    private func saveBookmark(
        url: URL,
        title: String?,
        favicon: NSImage?,
        faviconURL: URL?,
        sourcePoint: CGPoint?
    ) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        let bookmarkSpaceID = ensureBookmarksSpace()
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let bookmarkTitle = trimmedTitle.flatMap { $0.isEmpty ? nil : $0 }
            ?? url.host
            ?? url.absoluteString
        let saved = BrowserTab(
            snapshot: PersistedTab(
                id: TabID(),
                title: bookmarkTitle,
                url: url,
                faviconURL: faviconURL,
                isPinned: false,
                spaceID: bookmarkSpaceID,
                position: nextPosition(in: nil, spaceID: bookmarkSpaceID),
                navigationHistory: TabNavigationHistory(
                    url: url,
                    title: bookmarkTitle
                )
            )
        )
        // A bookmark has no web process until the person intentionally opens it.
        saved.lifecycleState = .evicted
        saved.favicon = favicon
        tabs.append(saved)
        loadRestoredFavicon(for: saved)
        if tabBarLayout == .horizontal {
            showAutoHideTopBar()
        } else {
            showAutoHideSidebar()
        }
        bookmarkSaveAnimation = BookmarkSaveAnimation(
            sourcePoint: sourcePoint,
            favicon: favicon
        )
        showToast(BrowserLocalization.string("bookmark_saved"))
        persist()
    }

    public func completeBookmarkSaveAnimation(_ id: UUID) {
        guard bookmarkSaveAnimation?.id == id else { return }
        bookmarkSaveAnimation = nil
    }

    private func ensureBookmarksSpace() -> TabSpaceID {
        if spaces.contains(where: { $0.id == .bookmarks }) { return .bookmarks }
        let homePosition = space(.default)?.position ?? 1024
        spaces.append(
            TabSpace(
                snapshot: PersistedTabSpace(
                    id: .bookmarks,
                    name: BrowserLocalization.string("bookmarks_space"),
                    symbolName: "bookmark.fill",
                    position: homePosition - 1024
                )
            )
        )
        return .bookmarks
    }

    public func setPinned(_ isPinned: Bool, for id: TabID) {
        guard let tab = tab(id) else { return }
        guard !isPinned || tab.spaceID != .bookmarks else { return }
        dissolveSplitContaining(id)
        tab.isPinned = isPinned
        if isPinned {
            tab.folderID = nil
            tab.position = nextPinnedPosition(in: tab.spaceID)
        } else {
            tab.position = nextPosition(in: nil)
        }
        persist()
    }

    @discardableResult
    public func createFolder(
        inside parentID: TabFolderID? = nil,
        containing tabIDs: Set<TabID> = []
    ) -> TabFolderID {
        let validParentID = parentID.flatMap(folder).flatMap { $0.isSplit ? nil : $0.id }
        if let validParentID {
            folder(validParentID)?.isExpanded = true
        }
        let id = TabFolderID()
        let newFolder = TabFolder(
            snapshot: PersistedTabFolder(
                id: id,
                name: BrowserLocalization.string("new_folder"),
                spaceID: selectedSpaceID,
                parentID: validParentID,
                position: nextPosition(in: validParentID)
            )
        )
        folders.append(newFolder)
        if !tabIDs.isEmpty {
            moveTabs(tabIDs, to: id)
        } else {
            persist()
        }
        renamingFolderID = id
        return id
    }

    @discardableResult
    public func createFolderFromSelection(inside parentID: TabFolderID? = nil) -> TabFolderID {
        createFolder(inside: parentID, containing: selectedTabIDs)
    }

    public func renameFolder(_ id: TabFolderID, to proposedName: String) {
        guard let folder = folder(id) else { return }
        let name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            folder.name = name
            persist()
        }
        renamingFolderID = nil
    }

    public func toggleFolder(_ id: TabFolderID) {
        guard let folder = folder(id) else { return }
        folder.isExpanded.toggle()
        persist()
    }

    public func setFolderSymbol(_ symbolName: String, for id: TabFolderID) {
        guard let folder = folder(id), !folder.isSplit, !symbolName.isEmpty else { return }
        folder.symbolName = symbolName
        persist()
    }

    /// Whether `draggedID` can be paired with the active page in a two-pane workspace.
    public func canCreateSplit(with draggedID: TabID) -> Bool {
        guard let target = activeTab, !target.isSettings, target.id != draggedID,
              let dragged = tab(draggedID), !dragged.isSettings else { return false }
        return activeSplitFolderID == nil
    }

    /// The pane a drag ending at `point` would land in, or `nil` when it misses the
    /// page area. Both rects are in window coordinates; `sidebarFrame` is subtracted
    /// because in auto-hide mode the sidebar floats above the full-width page.
    public func splitDropSide(
        at point: CGPoint,
        excludingSidebar sidebarFrame: CGRect
    ) -> SplitPaneSide? {
        let minX = max(webSurfaceFrame.minX, sidebarFrame.maxX)
        let region = CGRect(
            x: minX,
            y: webSurfaceFrame.minY,
            width: webSurfaceFrame.maxX - minX,
            height: webSurfaceFrame.height
        )
        guard region.width > 0, region.height > 0, region.contains(point) else { return nil }
        return point.x < region.midX ? .left : .right
    }

    /// The pane a horizontal tab drag ending at `point` would land in when pulled
    /// down onto the page area below `topBarFrame`.
    public func splitDropSide(
        at point: CGPoint,
        excludingTopBar topBarFrame: CGRect
    ) -> SplitPaneSide? {
        let minY = max(webSurfaceFrame.minY, topBarFrame.maxY)
        let region = CGRect(
            x: webSurfaceFrame.minX,
            y: minY,
            width: webSurfaceFrame.width,
            height: webSurfaceFrame.maxY - minY
        )
        guard region.width > 0, region.height > 0, region.contains(point) else { return nil }
        return point.x < region.midX ? .left : .right
    }

    func updateSplitDropSide(_ side: SplitPaneSide?) {
        guard side != splitDropSide else { return }
        splitDropSide = side
    }

    /// Creates a two-pane workspace by placing a sidebar tab beside the active page.
    public func createSplit(with draggedID: TabID, placingOn side: SplitPaneSide) {
        guard canCreateSplit(with: draggedID), let target = activeTab else { return }

        dissolveSplitContaining(draggedID)

        let parentID = target.folderID
        let position = target.isPinned ? nextPosition(in: nil) : target.position
        let splitID = TabFolderID()
        let split = TabFolder(
            snapshot: PersistedTabFolder(
                id: splitID,
                name: "",
                symbolName: "rectangle.split.2x1",
                spaceID: target.spaceID,
                parentID: target.isPinned ? nil : parentID,
                position: position,
                isExpanded: true,
                isSplit: true,
                splitRatio: 0.5
            )
        )
        folders.append(split)

        guard let dragged = tab(draggedID) else { return }
        let orderedTabs = side == .left ? [dragged, target] : [target, dragged]
        for (index, tab) in orderedTabs.enumerated() {
            tab.isPinned = false
            tab.folderID = splitID
            tab.position = Int64(index + 1) * 1024
        }
        split.name = splitDisplayName(for: splitID)
        selectTab(draggedID)
        reconcileLifecycle()
        persist()
    }

    public func setSplitRatio(
        _ ratio: Double,
        for folderID: TabFolderID,
        persistChange: Bool = true
    ) {
        guard let folder = folder(folderID), folder.isSplit else { return }
        folder.splitRatio = min(max(ratio, 0.2), 0.8)
        if persistChange { persist() }
    }

    public func moveSelectedTabs(to folderID: TabFolderID?) {
        moveTabs(selectedTabIDs, to: folderID)
    }

    public func moveTab(_ id: TabID, to folderID: TabFolderID?) {
        let ids = selectedTabIDs.contains(id) ? selectedTabIDs : [id]
        moveTabs(ids, to: folderID)
    }

    public func moveTab(_ id: TabID, toSpace spaceID: TabSpaceID) {
        let ids = selectedTabIDs.contains(id) ? selectedTabIDs : [id]
        moveTabs(ids, toSpace: spaceID)
    }

    public func moveSelectedTabs(toSpace spaceID: TabSpaceID) {
        moveTabs(selectedTabIDs, toSpace: spaceID)
    }

    public func moveFolder(_ id: TabFolderID, toSpace spaceID: TabSpaceID) {
        guard let moving = folder(id), moving.spaceID != spaceID, space(spaceID) != nil else {
            return
        }
        let folderIDs = folderSubtreeIDs(rootedAt: id)
        let movingTabIDs = Set(
            tabs.filter { $0.folderID.map(folderIDs.contains) == true }.map(\.id)
        )
        if selectedTabID.map(movingTabIDs.contains) == true {
            backgroundVisibleTabs()
        }
        moving.parentID = nil
        moving.position = nextPosition(in: nil, spaceID: spaceID)
        for folder in folders where folderIDs.contains(folder.id) {
            folder.spaceID = spaceID
        }
        for tab in tabs where tab.folderID.map(folderIDs.contains) == true {
            tab.spaceID = spaceID
            if spaceID == .bookmarks { tab.isPinned = false }
        }
        if selectedTabID.flatMap({ tab($0) })?.spaceID != selectedSpaceID {
            selectedTabID = tabs.first(where: { $0.spaceID == selectedSpaceID })?.id
            selectedTabIDs = Set(selectedTabID.map { [$0] } ?? [])
            selectionAnchorID = selectedTabID
            activateSelectedTabIfNeeded()
            if selectedTabID == nil { newTab() }
        }
        reconcileLifecycle()
        persist()
    }

    @discardableResult
    public func moveFolder(
        _ id: TabFolderID,
        inside parentID: TabFolderID?,
        persistChange: Bool = true
    ) -> Bool {
        guard let moving = folder(id), id != parentID else { return false }
        guard parentID.flatMap(folder)?.isSplit != true else { return false }
        guard parentID.flatMap(folder)?.spaceID == nil
                || parentID.flatMap(folder)?.spaceID == moving.spaceID
        else { return false }
        if let parentID, isFolder(parentID, descendantOf: id) { return false }
        moving.parentID = parentID
        moving.position = nextPosition(in: parentID, excludingFolderID: id)
        if persistChange { persist() }
        return true
    }

    /// Places a folder beside a regular tab so folders and tabs share one
    /// ordered sidebar tree.
    @discardableResult
    func moveFolder(
        _ id: TabFolderID,
        relativeTo targetTabID: TabID,
        insertAfter: Bool,
        persistChange: Bool = true
    ) -> Bool {
        guard let moving = folder(id),
              let target = tab(targetTabID),
              !target.isPinned,
              moving.spaceID == target.spaceID,
              target.folderID.map({ isFolder($0, descendantOf: id) }) != true
        else { return false }
        let parentID = target.folderID
        moving.parentID = parentID
        var items = sidebarItems(in: parentID).filter { item in
            if case let .folder(folder) = item { return folder.id != id }
            return true
        }
        var insertionIndex = items.firstIndex { item in
            if case let .tab(tab) = item { return tab.id == targetTabID }
            return false
        } ?? items.endIndex
        if insertAfter, insertionIndex < items.endIndex { insertionIndex += 1 }
        items.insert(.folder(moving), at: insertionIndex)
        assignPositions(to: items)
        if persistChange { persist() }
        return true
    }

    public func deleteFolder(_ id: TabFolderID) {
        guard let removed = folder(id) else { return }
        let parentID = removed.parentID
        for tab in tabs where tab.folderID == id {
            tab.folderID = parentID
            tab.position = nextPosition(in: parentID)
        }
        for child in folders where child.parentID == id {
            child.parentID = parentID
            child.position = nextPosition(in: parentID, excludingFolderID: child.id)
        }
        folders.removeAll { $0.id == id }
        if renamingFolderID == id { renamingFolderID = nil }
        persist()
    }

    public func deleteFolderWithContents(_ id: TabFolderID) {
        guard folder(id) != nil else { return }
        let folderIDs = folderSubtreeIDs(rootedAt: id)
        let removedTabs = tabs.filter { tab in
            tab.folderID.map(folderIDs.contains) == true
        }
        guard !removedTabs.isEmpty else {
            folders.removeAll { folderIDs.contains($0.id) }
            if renamingFolderID.map(folderIDs.contains) == true {
                renamingFolderID = nil
            }
            persist()
            return
        }

        let removedTabIDs = Set(removedTabs.map(\.id))
        let selectedIndex = selectedTabID.flatMap { selected in
            tabs.firstIndex { $0.id == selected }
        }
        for tab in removedTabs {
            closedTabs.insert(tab.snapshot, at: 0)
            cancelMediaPermissionRequests(for: tab.id)
            dispose(tab: tab)
        }
        closedTabs = Array(closedTabs.prefix(50))
        tabs.removeAll { removedTabIDs.contains($0.id) }
        selectedTabIDs.subtract(removedTabIDs)
        if selectionAnchorID.map(removedTabIDs.contains) == true {
            selectionAnchorID = nil
        }
        folders.removeAll { folderIDs.contains($0.id) }
        if renamingFolderID.map(folderIDs.contains) == true {
            renamingFolderID = nil
        }

        if selectedTabID.map(removedTabIDs.contains) == true {
            let currentTabs = tabs.filter { $0.spaceID == selectedSpaceID }
            if currentTabs.isEmpty {
                selectedTabID = nil
                selectedTabIDs = []
                dismissOmnibox()
                newTab()
            } else {
                let index = min(selectedIndex ?? 0, max(tabs.count - 1, 0))
                let next = tabs[index...].first { $0.spaceID == selectedSpaceID }
                    ?? tabs[..<index].last { $0.spaceID == selectedSpaceID }
                    ?? currentTabs[0]
                selectTab(next.id)
            }
        }
        normalizeAllSiblingPositions()
        reconcileLifecycle()
        persist()
    }

    func sidebarItems(in parentID: TabFolderID?) -> [SidebarTreeItem] {
        let childFolders = folders
            .filter { $0.spaceID == selectedSpaceID && $0.parentID == parentID }
            .map(SidebarTreeItem.folder)
        let childTabs = tabs
            .filter {
                $0.spaceID == selectedSpaceID && !$0.isPinned && $0.folderID == parentID
            }
            .map(SidebarTreeItem.tab)
        return (childFolders + childTabs).sorted {
            let lhsPosition = sidebarPosition(of: $0)
            let rhsPosition = sidebarPosition(of: $1)
            if lhsPosition == rhsPosition {
                return String(describing: $0.id) < String(describing: $1.id)
            }
            return lhsPosition < rhsPosition
        }
    }

    private func sidebarPosition(of item: SidebarTreeItem) -> Int64 {
        switch item {
        case let .tab(tab): tab.position
        case let .folder(folder): folder.position
        }
    }

    func folders(in parentID: TabFolderID?) -> [TabFolder] {
        folders
            .filter { $0.spaceID == selectedSpaceID && $0.parentID == parentID }
            .sorted { $0.position < $1.position }
    }

    func folderPath(_ id: TabFolderID) -> String {
        var parts: [String] = []
        var current = folder(id)
        var visited: Set<TabFolderID> = []
        while let value = current, visited.insert(value.id).inserted {
            parts.insert(displayName(for: value), at: 0)
            current = value.parentID.flatMap(folder)
        }
        return parts.joined(separator: " / ")
    }

    func tabCount(in folderID: TabFolderID) -> Int {
        tabs.filter { tab in
            guard !tab.isPinned, let tabFolderID = tab.folderID else { return false }
            return tabFolderID == folderID || isFolder(tabFolderID, descendantOf: folderID)
        }.count
    }

    func displayName(for folder: TabFolder) -> String {
        guard folder.isSplit else { return folder.name }
        return splitDisplayName(for: folder.id)
    }

    func canMoveFolder(_ id: TabFolderID, inside parentID: TabFolderID) -> Bool {
        id != parentID
            && folder(id)?.spaceID == folder(parentID)?.spaceID
            && !isFolder(parentID, descendantOf: id)
            && folder(parentID)?.isSplit != true
    }

    public func presentOmnibox(clearText: Bool = false) {
        omniboxError = nil
        isNewTabComposerPresented = false
        if clearText {
            omniboxText = ""
        } else {
            omniboxText = activeTab?.url?.absoluteString ?? ""
        }
        if tabBarLayout == .horizontal && horizontalTabBarStyle == .standard {
            isTopBarVisible = true
        }
        isOmniboxPresented = true
    }

    public func dismissOmnibox() {
        isOmniboxPresented = false
        isNewTabComposerPresented = false
        omniboxSuggestions = []
    }

    public func selectSearchEngine(_ searchEngine: SearchEngine) {
        guard self.searchEngine != searchEngine else { return }
        self.searchEngine = searchEngine
        parser = OmniboxParser(searchEngine: searchEngine)
        UserDefaults.standard.set(
            searchEngine.rawValue,
            forKey: "DefaultSearchEngine"
        )
    }

    public func submitOmnibox() {
        submitOmnibox(destination: parser.destination(for: omniboxText))
    }

    private func submitOmnibox(destination: OmniboxDestination) {
        if case let .search(url) = destination { recordOmniboxSearch(url) }
        if isNewTabComposerPresented {
            switch destination {
            case .empty:
                dismissOmnibox()
            case let .blocked(reason):
                omniboxError = reason
            case let .url(url), let .search(url):
                selectTab(appendTab(url: url))
                dismissOmnibox()
            }
            return
        }

        guard let id = selectedTabID else { return }
        navigate(tabID: id, to: destination)
    }

    public func selectOpenTabFromOmnibox(_ id: TabID) {
        dismissOmnibox()
        selectTab(id)
    }

    public func navigate(tabID: TabID, to destination: OmniboxDestination) {
        switch destination {
        case .empty:
            dismissOmnibox()
        case let .url(url), let .search(url):
            guard let tab = tab(tabID) else { return }
            if tab.isSettings {
                tab.isSettings = false
                presentedSettingsSection = nil
                tab.title = BrowserLocalization.string("new_tab")
            }
            let engine = ensureEngine(for: tab)
            tab.pendingNavigationHistoryIndex = nil
            tab.url = url
            tab.hasLoadedInitialURL = true
            tab.lifecycleState = tab.id == selectedTabID ? .active : .liveBackground
            engine.load(url)
            omniboxText = url.absoluteString
            omniboxError = nil
            dismissOmnibox()
            reconcileLifecycle()
            persist()
        case let .blocked(reason):
            omniboxError = reason
        }
    }

    public func navigate(to url: URL) {
        guard let id = selectedTabID else {
            selectTab(appendTab(url: url))
            dismissOmnibox()
            return
        }
        navigate(tabID: id, to: .url(url))
    }

    private func goBack(tabID: TabID) {
        guard let tab = tab(tabID),
              tab.pendingNavigationHistoryIndex == nil,
              let targetIndex = tab.navigationHistory.backIndex,
              tab.navigationHistory.entries.indices.contains(targetIndex)
        else { return }
        let engine = ensureEngine(for: tab)
        let targetURL = tab.navigationHistory.entries[targetIndex].url
        tab.pendingNavigationHistoryIndex = targetIndex

        if !tab.usesPersistedHistoryFallback,
           engine.backItemURL == targetURL {
            engine.goBack()
        } else {
            tab.usesPersistedHistoryFallback = true
            engine.setNativeBackForwardGesturesEnabled(false)
            tab.hasLoadedInitialURL = true
            engine.loadHistoryEntry(targetURL)
        }
    }

    private func goForward(tabID: TabID) {
        guard let tab = tab(tabID),
              tab.pendingNavigationHistoryIndex == nil,
              let targetIndex = tab.navigationHistory.forwardIndex,
              tab.navigationHistory.entries.indices.contains(targetIndex)
        else { return }
        let engine = ensureEngine(for: tab)
        let targetURL = tab.navigationHistory.entries[targetIndex].url
        tab.pendingNavigationHistoryIndex = targetIndex

        if !tab.usesPersistedHistoryFallback,
           engine.forwardItemURL == targetURL {
            engine.goForward()
        } else {
            tab.usesPersistedHistoryFallback = true
            engine.setNativeBackForwardGesturesEnabled(false)
            tab.hasLoadedInitialURL = true
            engine.loadHistoryEntry(targetURL)
        }
    }

    public func submitFind() {
        activeTab?.engine?.find(findText)
    }

    public func resumeDownload(_ id: UUID) {
        guard let tab = activeTab else { return }
        let engine = ensureEngine(for: tab)
        downloadManager.resume(id, using: engine.webView)
    }

    public func presentDownloads() {
        guard previewTab == nil else { return }
        if tabBarLayout == .horizontal {
            isTopBarVisible = true
        } else {
            isSidebarVisible = true
        }
        isDownloadsPresented = true
    }

    public func toggleDownloads() {
        guard previewTab == nil else { return }
        isDownloadsPresented.toggle()
        if isDownloadsPresented {
            if tabBarLayout == .horizontal, topBarMode == .autoHide {
                isTopBarVisible = true
            } else if tabBarLayout == .vertical, sidebarMode == .autoHide {
                isSidebarVisible = true
            }
        }
    }

    public func toggleChromeMode() {
        guard tabBarLayout == .vertical else { return }
        toggleSidebarMode()
    }

    public func toggleTopBarMode() {
        topBarMode = .pinned
        isTopBarVisible = true
    }

    public func showAutoHideTopBar() {
        isTopBarVisible = true
    }

    public func hideAutoHideTopBar() {
        topBarMode = .pinned
        isTopBarVisible = true
    }

    public func toggleSidebarMode() {
        guard previewTab == nil else { return }
        sidebarMode = sidebarMode == .pinned ? .autoHide : .pinned
        isSidebarVisible = sidebarMode == .pinned
        persist()
    }

    public func toggleMemoryUsageDisplay() {
        showsMemoryUsage.toggle()
        UserDefaults.standard.set(
            showsMemoryUsage,
            forKey: "ShowsBrowserMemoryUsage"
        )
    }

    public func dismissPreviewTip() {
        guard !isPreviewTipDismissed else { return }
        isPreviewTipDismissed = true
        UserDefaults.standard.set(true, forKey: Self.previewTipDismissedKey)
    }

    /// Pauses a resident background tab until it is selected or explicitly woken.
    public func sleepTab(_ id: TabID) {
        guard id != selectedTabID,
              tab(id)?.lifecycleState == .liveBackground
        else { return }
        suspend(tabID: id)
        persist()
    }

    public func wakeTab(_ id: TabID) {
        guard tab(id)?.lifecycleState == .suspended else { return }
        resume(tabID: id)
        persist()
    }

    public func showAutoHideSidebar() {
        guard previewTab == nil, sidebarMode == .autoHide else { return }
        isSidebarVisible = true
    }

    public func hideAutoHideSidebar() {
        guard sidebarMode == .autoHide,
              !isOmniboxPresented,
              !isDownloadsPresented
        else { return }
        isSidebarVisible = false
    }

    /// Opens a tab programmatically (for example from a WebExtension), either in
    /// the foreground or loading in the background.
    @discardableResult
    func openTab(url: URL, inBackground: Bool) -> BrowserTab {
        let tab = BrowserTab(
            snapshot: PersistedTab(
                id: TabID(),
                title: BrowserLocalization.string("new_tab"),
                url: url,
                isPinned: false,
                spaceID: selectedSpaceID,
                position: nextPosition(in: nil)
            )
        )
        tabs.append(tab)
        if inBackground {
            let engine = ensureEngine(for: tab)
            tab.lifecycleState = .liveBackground
            tab.hasLoadedInitialURL = true
            engine.load(url)
            reconcileLifecycle()
            persist()
        } else {
            selectTab(tab.id)
        }
        return tab
    }

    public func webEngineDidChange(_ session: WebEngineSession) {
        if handleSideAppEngineDidChange(session) { return }
        guard let tab = tab(for: session) else { return }
        var didChangeExtensionMetadata = false
        // History API and fragment navigation update WKWebView.url without didCommit.
        if !session.isLoading,
           let url = session.url, let previous = tab.url, url != previous,
           url.scheme == previous.scheme, url.host == previous.host, url.port == previous.port {
            tab.url = url
            didChangeExtensionMetadata = true
            if let index = tab.pendingNavigationHistoryIndex {
                _ = tab.navigationHistory.move(to: index, committedURL: url, title: session.title)
                tab.pendingNavigationHistoryIndex = nil
            } else {
                tab.navigationHistory.recordNavigation(url: url, title: session.title)
            }
            updateNavigationAvailability(for: tab, session: session)
            if tab.id == selectedTabID, !isOmniboxPresented { omniboxText = url.absoluteString }
            persist()
        }
        let nextTitle = session.title
        if tab.title != nextTitle {
            tab.title = nextTitle
            didChangeExtensionMetadata = true
        }
        let nextMedia = session.mediaPlayback
        if tab.mediaPlayback != nextMedia {
            let becamePlaying = (tab.mediaPlayback?.isPlaying != true) && (nextMedia?.isPlaying == true)
            if nextMedia == nil || becamePlaying {
                dismissedMediaTabIDs.remove(tab.id)
            }
            tab.mediaPlayback = nextMedia
            didChangeExtensionMetadata = true
        }
        let nextCamera = session.hasCameraCapture
        if tab.hasCameraCapture != nextCamera {
            tab.hasCameraCapture = nextCamera
        }
        let nextMicrophone = session.hasMicrophoneCapture
        if tab.hasMicrophoneCapture != nextMicrophone {
            tab.hasMicrophoneCapture = nextMicrophone
        }
        let nextProgress = session.estimatedProgress
        if tab.progress != nextProgress {
            tab.progress = nextProgress
        }
        let nextIsLoading = session.isLoading
        if tab.isLoading != nextIsLoading {
            tab.isLoading = nextIsLoading
            didChangeExtensionMetadata = true
        }
        if tab.isShowingRestorationPlaceholder,
           !nextIsLoading,
           session.url != nil {
            tab.isShowingRestorationPlaceholder = false
        }
        if session.url == tab.navigationHistory.currentEntry?.url {
            tab.navigationHistory.updateCurrentTitle(nextTitle)
        }
        updateNavigationAvailability(for: tab, session: session)
        let protection = engineProtectionReasons(for: session)
        if protection != tab.engineProtectionReasons {
            tab.engineProtectionReasons = protection
            reconcileLifecycle()
        }
        if !isPrivate, didChangeExtensionMetadata, previewTab?.id != tab.id {
            extensionManager.syncTab(tab.id, in: self)
        }
    }

    public func webEngineRequestedPictureInPictureReturn(_ session: WebEngineSession) {
        guard tab(session.tabID)?.engine === session else { return }
        selectTab(session.tabID)
        focusHostWindowForPictureInPictureReturn()
    }

    public func completeExtensionWindowRequest(_ id: UUID) {
        extensionManager.completeWindowRequest(id, model: self)
    }

    var extensionHostWindow: NSWindow? { hostWindow }

    func extensionMoveTab(_ id: TabID, to index: Int) {
        let ordered = tabs.sorted { $0.position < $1.position }.filter { $0.id != id }
        moveTab(id, before: index < ordered.count ? ordered[max(0, index)].id : nil)
    }

    func setHostWindow(_ window: NSWindow?) {
        hostWindow = window
        guard !isPrivate else { return }
        if window != nil { extensionManager.register(self) }
        else { extensionManager.unregister(self) }
    }

    private func focusHostWindowForPictureInPictureReturn() {
        guard let window = hostWindow else {
            NSApp.activate()
            return
        }

        let needsSpaceMove = !window.isOnActiveSpace
            && !window.styleMask.contains(.fullScreen)
        let originalBehavior = window.collectionBehavior
        if needsSpaceMove {
            // A visible window does not reliably move when moveToActiveSpace
            // is added after it was opened. Joining all Spaces first makes it
            // available on the current desktop before activation.
            window.collectionBehavior.remove(.moveToActiveSpace)
            window.collectionBehavior.insert(.canJoinAllSpaces)
        }

        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)

        // The PiP button belongs to a system process, so a plain activate()
        // request can lack the activation context macOS requires. Workspace
        // handles that handoff through Launch Services for the existing app.
        Task { @MainActor [weak window] in
            let applicationURL = Bundle.main.bundleURL
            if applicationURL.pathExtension == "app" {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                configuration.createsNewApplicationInstance = false
                configuration.allowsRunningApplicationSubstitution = false
                configuration.addsToRecentItems = false
                configuration.promptsUserIfNeeded = false
                _ = try? await NSWorkspace.shared.openApplication(
                    at: applicationURL,
                    configuration: configuration
                )
            } else {
                NSApp.activate()
            }

            guard let window else { return }
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
            if needsSpaceMove {
                try? await Task.sleep(for: .milliseconds(250))
                window.collectionBehavior = originalBehavior
            }
        }
    }

    public func webEngineDidCommit(_ session: WebEngineSession) {
        if handleSideAppEngineDidCommit(session) { return }
        guard let tab = tab(for: session), let committedURL = session.url else { return }
        tab.mediaPlayback = nil
        tab.isShowingRestorationPlaceholder = false
        let previousCacheKey = tab.url.flatMap(FaviconCacheKey.make(for:))
        tab.url = committedURL
        tab.title = session.title
        if let targetIndex = tab.pendingNavigationHistoryIndex {
            _ = tab.navigationHistory.move(
                to: targetIndex,
                committedURL: committedURL,
                title: session.title
            )
        } else if session.committedNavigationWasBackForward {
            if let backIndex = tab.navigationHistory.backIndex,
               tab.navigationHistory.entries[backIndex].url == committedURL {
                _ = tab.navigationHistory.move(
                    to: backIndex,
                    committedURL: committedURL,
                    title: session.title
                )
            } else if let forwardIndex = tab.navigationHistory.forwardIndex,
                      tab.navigationHistory.entries[forwardIndex].url == committedURL {
                _ = tab.navigationHistory.move(
                    to: forwardIndex,
                    committedURL: committedURL,
                    title: session.title
                )
            } else {
                tab.navigationHistory.recordNavigation(
                    url: committedURL,
                    title: session.title
                )
            }
        } else {
            tab.navigationHistory.recordNavigation(
                url: committedURL,
                title: session.title
            )
        }
        tab.pendingNavigationHistoryIndex = nil
        updateNavigationAvailability(for: tab, session: session)
        let currentCacheKey = tab.url.flatMap(FaviconCacheKey.make(for:))
        if previousCacheKey != currentCacheKey {
            tab.faviconURL = nil
            loadRestoredFavicon(for: tab)
        }
        if tab.id == selectedTabID {
            omniboxText = session.url?.absoluteString ?? ""
        }
        cancelStaleMediaPermissionRequests(
            for: tab.id,
            currentTopLevelOrigin: SiteOrigin(url: session.url)
        )
        recordBrowsingHistoryVisit(
            for: tab,
            url: committedURL,
            title: session.title
        )
        persist()
    }

    public func webEngineDidFinish(_ session: WebEngineSession) {
        if handleSideAppEngineDidFinish(session) { return }
        guard let tab = tab(for: session) else { return }
        tab.isShowingRestorationPlaceholder = false
        guard
              let finishedURL = session.url,
              ["http", "https"].contains(finishedURL.scheme?.lowercased() ?? ""),
              let recordTask = tab.browsingHistoryRecordTask
        else { return }

        let title = session.title
        let repository = browsingHistoryRepository
        Task { @MainActor [weak self, weak tab] in
            guard let record = await recordTask.value,
                  let self,
                  let tab,
                  tab.url == finishedURL
            else { return }
            try? await repository.updateTitle(title, for: record.id)
            if isBrowsingHistoryPresented {
                reloadBrowsingHistory()
            }
        }
    }

    public func webEngineDidFailNavigation(_ session: WebEngineSession) {
        if handleSideAppEngineDidFail(session) { return }
        guard let tab = tab(for: session) else { return }
        tab.isShowingRestorationPlaceholder = false
        tab.pendingNavigationHistoryIndex = nil
        updateNavigationAvailability(for: tab, session: session)
    }

    public func webEngineDidCrash(_ session: WebEngineSession) {
        if handleSideAppEngineDidCrash(session) { return }
        if previewTab?.engine === session {
            dismissPreview()
            return
        }
        guard let tab = tab(for: session) else { return }
        tab.mediaPlayback = nil
        tab.hasCameraCapture = false
        tab.hasMicrophoneCapture = false
        tab.pendingNavigationHistoryIndex = nil
        cancelMediaPermissionRequests(for: tab.id)
        tab.lifecycleState = .crashed
        tab.isLoading = false

        if tab.id == selectedTabID, tab.automaticCrashRecoveries == 0 {
            tab.automaticCrashRecoveries += 1
            session.reload(fallbackURL: tab.url)
            tab.lifecycleState = .active
        } else if tab.id != selectedTabID {
            session.invalidate()
            tab.engine = nil
        }
    }

    public func webEngineIsActive(_ session: WebEngineSession) -> Bool {
        isVisibleSplitTab(session.tabID)
            || previewTab?.engine === session
            || isActiveSideAppEngine(session)
    }

    public func webEngine(
        _ session: WebEngineSession,
        requestsMediaPermissionFor origin: SiteOrigin,
        topLevelOrigin: SiteOrigin,
        kind: MediaPermissionKind,
        decisionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        let requestID = UUID()
        let tabID = session.tabID
        let sitePermissionRepository = sitePermissionRepository

        Task { @MainActor [weak self, weak session] in
            let storedDecision = try? await sitePermissionRepository.decision(
                for: origin,
                kind: kind
            )
            guard let self,
                  let session,
                  acceptsMediaPermissionRequests,
                  (tab(for: session)?.engine === session || isActiveSideAppEngine(session)),
                  SiteOrigin(url: session.url) == topLevelOrigin
            else {
                decisionHandler(false)
                return
            }

            if let storedDecision {
                if storedDecision == .deny {
                    decisionHandler(false)
                    return
                }
                if origin.allowsPersistentSensitivePermission {
                    decisionHandler(true)
                    return
                }
            }

            let prompt = MediaPermissionPrompt(
                id: requestID,
                tabID: tabID,
                origin: origin,
                topLevelOrigin: topLevelOrigin,
                kind: kind
            )
            pendingMediaPermissionRequests.append(
                PendingMediaPermissionRequest(
                    prompt: prompt,
                    decisionHandler: decisionHandler
                )
            )
            presentNextMediaPermissionIfPossible()
        }
    }

    public func resolveMediaPermission(_ action: MediaPermissionAction) {
        guard let prompt = mediaPermissionPrompt,
              let index = pendingMediaPermissionRequests.firstIndex(where: {
                  $0.prompt.id == prompt.id
              })
        else { return }

        let request = pendingMediaPermissionRequests.remove(at: index)
        mediaPermissionPrompt = nil

        switch action {
        case .allowOnce:
            request.decisionHandler(true)
            presentNextMediaPermissionIfPossible()
        case .alwaysAllow where prompt.canAlwaysAllow:
            persistPermissionDecision(.allow, for: request)
        case .alwaysAllow:
            request.decisionHandler(true)
            presentNextMediaPermissionIfPossible()
        case .deny:
            persistPermissionDecision(.deny, for: request)
        }
    }

    public func webEngine(
        _ session: WebEngineSession,
        didDiscoverFaviconAt iconURL: URL
    ) {
        if handleSideAppEngineDidDiscoverFavicon(session, iconURL: iconURL) { return }
        guard let tab = tab(for: session), let pageURL = session.url ?? tab.url else {
            return
        }
        let expectedKey = FaviconCacheKey.make(for: pageURL)
        if tab.faviconURL != iconURL {
            tab.faviconURL = iconURL
            persist()
        }
        tab.faviconTask?.cancel()
        let repository = faviconRepository
        tab.faviconTask = Task { @MainActor [weak tab] in
            guard let image = await repository.image(for: iconURL, pageURL: pageURL),
                  !Task.isCancelled,
                  let tab,
                  tab.url.flatMap(FaviconCacheKey.make(for:)) == expectedKey
            else { return }
            tab.favicon = NSImage(
                cgImage: image,
                size: NSSize(width: image.width, height: image.height)
            )
        }
    }

    public func webEngine(
        _ session: WebEngineSession,
        createNewTabWith configuration: WKWebViewConfiguration,
        request: URLRequest?
    ) -> WKWebView? {
        let id = TabID()
        let newTab = BrowserTab(
            snapshot: PersistedTab(
                id: id,
                title: BrowserLocalization.string("new_tab"),
                url: request?.url,
                isPinned: false,
                spaceID: tab(for: session)?.spaceID ?? selectedSpaceID,
                position: nextPosition(in: nil)
            )
        )
        let engine = WebEngineSession(
            tabID: id,
            configuration: configuration,
            websiteDataStore: websiteDataStore,
            downloadManager: downloadManager,
            webExtensionController: isPrivate ? nil : extensionManager.controller,
            initialURL: request?.url
        )
        engine.eventSink = self
        newTab.engine = engine
        newTab.lifecycleState = .active
        newTab.hasLoadedInitialURL = true
        tabs.append(newTab)
        selectTab(id)
        reconcileLifecycle()
        persist()
        return engine.webView
    }

    public func webEngine(
        _ session: WebEngineSession,
        requestsPreviewFor request: URLRequest
    ) {
        guard tab(for: session)?.engine === session,
              let url = request.url
        else { return }

        dismissPreview()
        let preview = BrowserTab(
            snapshot: PersistedTab(
                id: TabID(),
                title: BrowserLocalization.string("new_tab"),
                url: url,
                isPinned: false,
                spaceID: tab(for: session)?.spaceID ?? selectedSpaceID,
                position: 0
            )
        )
        let engine = WebEngineSession(
            tabID: preview.id,
            websiteDataStore: websiteDataStore,
            downloadManager: downloadManager,
            webExtensionController: isPrivate ? nil : extensionManager.controller,
            initialURL: url
        )
        engine.eventSink = self
        preview.engine = engine
        preview.lifecycleState = .active
        preview.hasLoadedInitialURL = true
        if sidebarMode == .autoHide {
            isSidebarVisible = false
        }
        if topBarMode == .autoHide {
            isTopBarVisible = false
        }
        previewTab = preview
        engine.load(request)
    }

    public func webEngineRequestedClose(_ session: WebEngineSession) {
        if handleSideAppEngineRequestedClose(session) { return }
        if previewTab?.engine === session {
            dismissPreview()
        } else {
            closeTab(session.tabID)
        }
    }

    public func webEngine(
        _ session: WebEngineSession,
        didRequestSideAppContext context: SideAppPageContext
    ) {
        guard tab(for: session)?.engine === session else { return }
        Task { @MainActor [weak self] in
            await self?.sendCurrentPageContextToActiveSideApp(
                preextractedContext: context,
                sourceSession: session
            )
        }
    }

    private func presentNextMediaPermissionIfPossible() {
        guard mediaPermissionPrompt == nil else { return }
        mediaPermissionPrompt = pendingMediaPermissionRequests.first {
            $0.prompt.tabID == previewTab?.id
                || $0.prompt.tabID == selectedTabID
                || $0.prompt.tabID == activeSideApp?.engine?.tabID
        }?.prompt
    }

    private func persistPermissionDecision(
        _ decision: SitePermissionDecision,
        for request: PendingMediaPermissionRequest
    ) {
        request.decisionHandler(decision == .allow)
        let repository = sitePermissionRepository
        let prompt = request.prompt
        Task {
            try? await repository.save(
                decision,
                for: prompt.origin,
                kind: prompt.kind
            )
        }
        presentNextMediaPermissionIfPossible()
    }

    private func cancelMediaPermissionRequests(for tabID: TabID) {
        cancelMediaPermissionRequests {
            $0.prompt.tabID == tabID
        }
    }

    private func cancelStaleMediaPermissionRequests(
        for tabID: TabID,
        currentTopLevelOrigin: SiteOrigin?
    ) {
        cancelMediaPermissionRequests {
            $0.prompt.tabID == tabID
                && $0.prompt.topLevelOrigin != currentTopLevelOrigin
        }
    }

    private func cancelAllMediaPermissionRequests() {
        cancelMediaPermissionRequests { _ in true }
    }

    private func cancelMediaPermissionRequests(
        where shouldCancel: (PendingMediaPermissionRequest) -> Bool
    ) {
        let cancelled = pendingMediaPermissionRequests.filter(shouldCancel)
        guard !cancelled.isEmpty else { return }
        let cancelledIDs = Set(cancelled.map(\.prompt.id))
        pendingMediaPermissionRequests.removeAll(where: shouldCancel)
        if let prompt = mediaPermissionPrompt,
           cancelledIDs.contains(prompt.id) {
            mediaPermissionPrompt = nil
        }
        cancelled.forEach { $0.decisionHandler(false) }
        presentNextMediaPermissionIfPossible()
    }

    private func nextPinnedPosition(in spaceID: TabSpaceID) -> Int64 {
        (tabs
            .filter { $0.spaceID == spaceID && $0.isPinned }
            .map(\.position)
            .max() ?? 0) + 1024
    }

    private func appendTab(url: URL) -> TabID {
        let id = TabID()
        tabs.append(
            BrowserTab(
                snapshot: PersistedTab(
                    id: id,
                    title: BrowserLocalization.string("new_tab"),
                    url: url,
                    isPinned: false,
                    spaceID: selectedSpaceID,
                    position: nextPosition(in: nil)
                )
            )
        )
        return id
    }

    private func tab(_ id: TabID) -> BrowserTab? {
        tabs.first { $0.id == id }
    }

    private func splitFolder(containing tabID: TabID) -> TabFolder? {
        guard let folderID = tab(tabID)?.folderID,
              let folder = folder(folderID),
              folder.isSplit
        else { return nil }
        return folder
    }

    private func splitTabs(in folderID: TabFolderID) -> [BrowserTab] {
        tabs
            .filter { $0.folderID == folderID }
            .sorted { $0.position < $1.position }
            .prefix(2)
            .map { $0 }
    }

    private func splitDisplayName(for folderID: TabFolderID) -> String {
        let names = splitTabs(in: folderID).map(\.displayTitle)
        return names.isEmpty ? BrowserLocalization.string("new_tab") : names.joined(separator: " and ")
    }

    private func dissolveSplitContaining(
        _ tabID: TabID
    ) {
        dissolveSplits(containing: [tabID])
    }

    private func dissolveSplits(
        containing movingIDs: Set<TabID>,
        preserveCompleteSplits: Bool = false
    ) {
        let splitIDs = Set(movingIDs.compactMap { splitFolder(containing: $0)?.id })
        for splitID in splitIDs {
            let members = splitTabs(in: splitID)
            let movingMembers = members.filter { movingIDs.contains($0.id) }
            guard !movingMembers.isEmpty,
                  !(preserveCompleteSplits && movingMembers.count == members.count),
                  let split = folder(splitID)
            else { continue }

            let survivors = members.filter { !movingIDs.contains($0.id) }
            for survivor in survivors {
                survivor.isPinned = false
                survivor.folderID = split.parentID
                survivor.position = split.position
            }
            for moving in movingMembers {
                moving.folderID = split.parentID
            }
            folders.removeAll { $0.id == splitID }
        }
    }

    private func tab(for session: WebEngineSession) -> BrowserTab? {
        if previewTab?.engine === session {
            return previewTab
        }
        return tab(session.tabID)
    }

    public func webEngine(_ session: WebEngineSession, requestsConfigurationChangeFor request: URLRequest) -> Bool {
        guard let tab = tab(for: session), let url = request.url else { return false }
        let engine = WebEngineSession(tabID: tab.id, websiteDataStore: websiteDataStore,
            downloadManager: downloadManager, webExtensionController: isPrivate ? nil : extensionManager.controller,
            initialURL: url)
        engine.eventSink = self
        session.invalidate()
        tab.interactionState = nil
        tab.engine = engine
        tab.url = url
        tab.hasLoadedInitialURL = true
        engine.load(request)
        if !isPrivate { extensionManager.sync(self) }
        return true
    }

    private func updateNavigationAvailability(
        for tab: BrowserTab,
        session: WebEngineSession? = nil
    ) {
        let nativeBack = tab.usesPersistedHistoryFallback
            ? false
            : (session?.canGoBack ?? false)
        let nativeForward = tab.usesPersistedHistoryFallback
            ? false
            : (session?.canGoForward ?? false)
        let nextCanGoBack = tab.navigationHistory.backIndex != nil || nativeBack
        if tab.canGoBack != nextCanGoBack {
            tab.canGoBack = nextCanGoBack
        }
        let nextCanGoForward = tab.navigationHistory.forwardIndex != nil || nativeForward
        if tab.canGoForward != nextCanGoForward {
            tab.canGoForward = nextCanGoForward
        }
    }

    @discardableResult
    private func ensureEngine(for tab: BrowserTab, syncExtensions: Bool = true) -> WebEngineSession {
        if let engine = tab.engine { return engine }
        let interval = lifecycleSignposter.beginInterval("Tab restore")
        defer { lifecycleSignposter.endInterval("Tab restore", interval) }
        tab.isShowingRestorationPlaceholder = tab.lifecycleState == .evicted
            && tab.hasLoadedInitialURL
        tab.lifecycleState = .restoring
        let engine = WebEngineSession(
            tabID: tab.id,
            websiteDataStore: websiteDataStore,
            downloadManager: downloadManager,
            webExtensionController: isPrivate ? nil : extensionManager.controller,
            initialURL: tab.url
        )
        engine.eventSink = self
        tab.engine = engine
        if !isPrivate, syncExtensions { extensionManager.sync(self) }
        if let interactionState = tab.interactionState {
            tab.hasLoadedInitialURL = engine.restoreInteractionState(interactionState)
            tab.interactionState = nil
        }
        return engine
    }

    private func activateSelectedTabIfNeeded() {
        defer {
            if !isPrivate { extensionManager.sync(self) }
            syncSideAppContextButton()
        }
        guard let tab = activeTab else { return }
        if tab.isSettings { recordTabActivation(tab.id); return }
        recordTabActivation(tab.id)
        expandFolderPath(containing: tab)
        let engine = ensureEngine(for: tab, syncExtensions: false)
        if pictureInPictureWindowVisible {
            engine.setAutomaticPictureInPictureVisible(true)
        }
        engine.setMediaPlaybackSuspended(false)
        tab.hasDetectedUnsavedForm = false
        tab.lifecycleState = .active
        tab.lastInteractionAt = Date()
        tab.evictionGraceUntil = tab.lastInteractionAt.addingTimeInterval(120)
        if !tab.hasLoadedInitialURL, let url = tab.url {
            tab.hasLoadedInitialURL = true
            engine.load(url)
        }
        engine.refreshMediaPlaybackState()

        for companion in activeSplitTabs where companion.id != tab.id {
            let companionEngine = ensureEngine(for: companion, syncExtensions: false)
            if pictureInPictureWindowVisible {
                companionEngine.setAutomaticPictureInPictureVisible(true)
            }
            companionEngine.setMediaPlaybackSuspended(false)
            companion.lifecycleState = .active
            companion.lastInteractionAt = tab.lastInteractionAt
            companion.evictionGraceUntil = tab.evictionGraceUntil
            if !companion.hasLoadedInitialURL, let url = companion.url {
                companion.hasLoadedInitialURL = true
                companionEngine.load(url)
            }
            companionEngine.refreshMediaPlaybackState()
        }
    }

    private func recordTabActivation(_ id: TabID) {
        tabActivationHistory.removeAll { $0 == id }
        tabActivationHistory.insert(id, at: 0)
        if tabActivationHistory.count > 100 {
            tabActivationHistory.removeLast(tabActivationHistory.count - 100)
        }
    }

    /// Snapshot this order when opening the switcher; previewing must not alter recency.
    var tabSwitcherIDs: [TabID] {
        let current = tabs.filter { $0.spaceID == selectedSpaceID }
        let available = Set(current.map(\.id))
        let recent = tabActivationHistory.filter { available.contains($0) }
        let seen = Set(recent)
        return recent + current.filter { !seen.contains($0.id) }.map(\.id)
    }

    private func mostRecentlyActiveTab(in spaceID: TabSpaceID) -> BrowserTab? {
        tabActivationHistory.lazy
            .compactMap(tab)
            .first { $0.spaceID == spaceID }
    }

    /// Selecting a nested tab should always reveal it in the sidebar.
    private func expandFolderPath(containing tab: BrowserTab) {
        var currentID = tab.folderID
        var visited: Set<TabFolderID> = []
        while let id = currentID,
              visited.insert(id).inserted,
              let current = folder(id) {
            current.isExpanded = true
            currentID = current.parentID
        }
    }

    private func backgroundVisibleTabs() {
        requestAutomaticPictureInPictureForVisibleTabs()
        let now = Date()
        for tab in tabs where tab.lifecycleState == .active {
            tab.lifecycleState = .liveBackground
            tab.evictionGraceUntil = max(
                tab.evictionGraceUntil,
                now.addingTimeInterval(5)
            )
            tab.engine?.refreshMediaPlaybackState()
        }
    }

    public func setApplicationActive(_ isActive: Bool) {
        guard applicationIsActive != isActive else { return }
        applicationIsActive = isActive
        if isActive {
            passkeyAccessManager.refreshState()
        }
        reconcileLifecycle()
    }

    public func setPictureInPictureWindowVisible(_ visible: Bool) {
        guard pictureInPictureWindowVisible != visible else { return }
        pictureInPictureWindowVisible = visible
        if visible {
            for tab in tabs where tab.engine?.isPresentingPictureInPicture == true {
                tab.engine?.setAutomaticPictureInPictureVisible(true)
            }
            for tab in activeSplitTabs {
                tab.engine?.setAutomaticPictureInPictureVisible(true)
            }
            if activeSplitTabs.isEmpty {
                activeTab?.engine?.setAutomaticPictureInPictureVisible(true)
            }
        } else {
            requestAutomaticPictureInPictureForVisibleTabs()
        }
    }

    public func toggleMediaPlayback(for tabID: TabID) {
        tab(tabID)?.engine?.toggleMediaPlayback()
    }

    private func requestAutomaticPictureInPictureForVisibleTabs() {
        let visibleTabs = [activeTab].compactMap { $0 } + activeSplitTabs
        guard let tab = visibleTabs.first(where: { $0.engine?.hasPlayingVideo == true }),
              let engine = tab.engine else { return }
        engine.setAutomaticPictureInPictureVisible(false)
    }

    public func stopLifecycleMonitoring() {
        if !isPrivate { extensionManager.unregister(self) }
        acceptsMediaPermissionRequests = false
        pressureSequence += 1
        sitePermissionManagementTask?.cancel()
        sitePermissionManagementTask = nil
        browsingHistoryManagementTask?.cancel()
        browsingHistoryManagementTask = nil
        clearBrowsingDataTask?.cancel()
        clearBrowsingDataTask = nil
        lifecycleTimerTask?.cancel()
        lifecycleTimerTask = nil
        memoryUsageTask?.cancel()
        memoryUsageTask = nil
        pressureRecoveryTask?.cancel()
        pressureRecoveryTask = nil
        pressureReconcileTask?.cancel()
        pressureReconcileTask = nil
        memoryPressureMonitor?.cancel()
        memoryPressureMonitor = nil
        if let thermalObserver {
            NotificationCenter.default.removeObserver(thermalObserver)
            self.thermalObserver = nil
        }
        cancelAllMediaPermissionRequests()
    }

    private func startLifecycleMonitoring() {
        guard memoryPressureMonitor == nil else { return }
        acceptsMediaPermissionRequests = true

        let monitor = MemoryPressureMonitor { [weak self] pressure in
            self?.handleMemoryPressure(pressure)
        }
        memoryPressureMonitor = monitor
        monitor.start()
        startMemoryMonitoringIfNeeded()

        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reconcileLifecycle()
            }
        }

        lifecycleTimerTask = Task { @MainActor [weak self] in
            var secondsSinceBackgroundRefresh = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.refreshVisibleMediaState()
                secondsSinceBackgroundRefresh += 1
                guard secondsSinceBackgroundRefresh >= 30 else { continue }
                secondsSinceBackgroundRefresh = 0
                self?.refreshBackgroundMediaState { [weak self] in
                    self?.reconcileLifecycle(mediaStateIsFresh: true)
                }
            }
        }
    }

    private func startMemoryMonitoringIfNeeded() {
        guard memoryUsageTask == nil else { return }
        memoryUsageTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let measuredBytes = await Task.detached(priority: .utility) {
                    BrowserMemoryReader.currentBrowserResidentBytes()
                }.value
                guard !Task.isCancelled, let self else { return }
                // WebKit content processes are sandboxed XPC services and are
                // not always visible through libproc. Keep the meter and the
                // lifecycle budget conservative when that happens.
                let residentTabCount = tabs.lazy.filter { $0.engine != nil }.count
                let estimatedBytes = UInt64(residentTabCount) * 192 * 1_048_576
                let bytes = max(measuredBytes, estimatedBytes)
                currentBrowserMemoryBytes = bytes
                memoryStatus.update(
                    bytes: bytes,
                    isEstimated: estimatedBytes > measuredBytes
                )
                reconcileLifecycle(browserMemoryBytes: bytes)
                try? await Task.sleep(for: .seconds(showsMemoryUsage ? 3 : 15))
            }
        }
    }

    private func reloadSitePermissions() {
        sitePermissionManagementTask?.cancel()
        isLoadingSitePermissions = true
        sitePermissionsError = nil
        let repository = sitePermissionRepository
        sitePermissionManagementTask = Task { @MainActor [weak self] in
            do {
                let permissions = try await repository.permissions()
                guard !Task.isCancelled, let self else { return }
                sitePermissions = permissions
                isLoadingSitePermissions = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                isLoadingSitePermissions = false
                sitePermissionsError = BrowserLocalization.string(
                    "load_permissions_failed",
                    error.localizedDescription
                )
            }
        }
    }

    private func reloadBrowsingHistory() {
        browsingHistoryManagementTask?.cancel()
        isLoadingBrowsingHistory = true
        browsingHistoryError = nil
        let repository = browsingHistoryRepository
        let faviconRepository = faviconRepository
        browsingHistoryManagementTask = Task { @MainActor [weak self] in
            do {
                let entries = try await repository.recent(limit: 500)
                guard !Task.isCancelled, let self else { return }
                browsingHistory = entries
                browsingHistoryFavicons = [:]
                isLoadingBrowsingHistory = false

                var imagesByOrigin: [String: NSImage] = [:]
                var checkedOrigins: Set<String> = []
                for entry in entries {
                    guard !Task.isCancelled,
                          let key = FaviconCacheKey.make(for: entry.url)
                    else { continue }
                    if checkedOrigins.insert(key).inserted,
                       let image = await faviconRepository.cachedImage(for: entry.url) {
                        imagesByOrigin[key] = NSImage(
                            cgImage: image,
                            size: NSSize(width: image.width, height: image.height)
                        )
                    }
                }
                guard !Task.isCancelled else { return }
                browsingHistoryFavicons = Dictionary(
                    uniqueKeysWithValues: entries.compactMap { entry in
                        guard let key = FaviconCacheKey.make(for: entry.url),
                              let image = imagesByOrigin[key]
                        else { return nil }
                        return (entry.id, image)
                    }
                )
            } catch {
                guard !Task.isCancelled, let self else { return }
                isLoadingBrowsingHistory = false
                browsingHistoryError = BrowserLocalization.string(
                    "load_history_failed",
                    error.localizedDescription
                )
            }
        }
    }

    private func loadRestoredFavicon(for tab: BrowserTab, allowNetwork: Bool = true) {
        tab.faviconTask?.cancel()
        tab.favicon = nil

        guard let pageURL = tab.url,
              let expectedKey = FaviconCacheKey.make(for: pageURL)
        else { return }

        let storedIconURL = tab.faviconURL.flatMap { iconURL in
            ["http", "https"].contains(iconURL.scheme?.lowercased() ?? "")
                ? iconURL
                : nil
        }
        let fallbackIconURL = URL(
            string: "/favicon.ico",
            relativeTo: pageURL
        )?.absoluteURL
        let iconURL = storedIconURL ?? fallbackIconURL
        let repository = faviconRepository
        tab.faviconTask = Task { @MainActor [weak tab] in
            var image = await repository.cachedImage(for: pageURL)
            if image == nil,
               allowNetwork,
               let iconURL,
               ["http", "https"].contains(iconURL.scheme?.lowercased() ?? "") {
                image = await repository.image(for: iconURL, pageURL: pageURL)
            }
            guard let image,
                  !Task.isCancelled,
                  let tab,
                  tab.url.flatMap(FaviconCacheKey.make(for:)) == expectedKey
            else { return }
            tab.favicon = NSImage(
                cgImage: image,
                size: NSSize(width: image.width, height: image.height)
            )
        }
    }

    private func recordBrowsingHistoryVisit(
        for tab: BrowserTab,
        url: URL,
        title: String
    ) {
        guard !isPrivate,
              ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        else {
            return
        }
        omniboxHistoryNeedsReload = true
        let repository = browsingHistoryRepository
        tab.browsingHistoryRecordTask = Task {
            try? await repository.recordVisit(
                url: url,
                title: title,
                visitedAt: Date()
            )
        }
    }

    private func stopMediaCapture(for origins: Set<SiteOrigin>) {
        guard !origins.isEmpty else { return }
        for tab in tabs {
            guard let engine = tab.engine,
                  let origin = SiteOrigin(url: engine.url),
                  origins.contains(origin)
            else { continue }
            engine.stopMediaCapture()
        }
    }

    private func markSessionReady() {
        isSessionReady = true
        let queuedURLs = pendingExternalURLs
        pendingExternalURLs.removeAll()
        for url in queuedURLs {
            openExternalWebURL(url)
        }
    }

    private func openExternalWebURL(_ url: URL) {
        if activeTab?.url != nil {
            selectTab(appendTab(url: url))
            dismissOmnibox()
            return
        }
        navigate(to: url)
    }

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    private func showDefaultBrowserResult(error: (any Error)?) {
        let alert = NSAlert()
        if let error {
            alert.messageText = BrowserLocalization.string(
                "default_browser_change_failed"
            )
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
        } else {
            if DefaultBrowserService.isDefaultBrowser() {
                alert.messageText = BrowserLocalization.string(
                    "default_browser_changed"
                )
                alert.informativeText = BrowserLocalization.string(
                    "default_browser_links"
                )
            } else {
                alert.messageText = BrowserLocalization.string(
                    "default_browser_not_confirmed"
                )
                alert.informativeText = BrowserLocalization.string(
                    "check_default_browser_settings"
                )
                alert.alertStyle = .warning
            }
        }
        alert.addButton(withTitle: BrowserLocalization.string("ok"))
        alert.runModal()
    }

    private func showPasskeyAccessResult(_ state: PasskeyAccessState) {
        let alert = NSAlert()
        switch state {
        case .authorized:
            if passkeyAccessManager.isDeviceConfiguredForPasskeys {
                alert.messageText = BrowserLocalization.string(
                    "passkeys_available"
                )
                alert.informativeText = BrowserLocalization.string(
                    "passkeys_available_info"
                )
            } else {
                alert.messageText = BrowserLocalization.string(
                    "passkeys_allowed"
                )
                alert.informativeText = BrowserLocalization.string(
                    "passkeys_not_configured"
                )
                alert.alertStyle = .warning
            }
        case .denied:
            alert.messageText = BrowserLocalization.string("passkeys_denied")
            alert.informativeText = BrowserLocalization.string(
                "passkeys_denied_info"
            )
            alert.alertStyle = .warning
        case .notDetermined:
            alert.messageText = BrowserLocalization.string(
                "passkeys_not_determined"
            )
            alert.informativeText = BrowserLocalization.string(
                "passkeys_not_determined_info"
            )
        }
        alert.addButton(withTitle: BrowserLocalization.string("ok"))
        alert.runModal()
    }

    /// Releases all live WKWebView instances when a window closes so WebKit
    /// tears down its WebContent processes promptly.
    public func closeAllEngines() {
        stopLifecycleMonitoring()
        closeAllSideAppEngines()
        if let previewTab {
            dispose(tab: previewTab)
            self.previewTab = nil
        }
        for tab in tabs {
            dispose(tab: tab)
        }
    }

    private func handleMemoryPressure(_ pressure: MemoryPressureLevel) {
        currentPressure = pressure
        lifecycleLogger.notice("Memory pressure changed; reconciling tabs")
        WebViewWarmPool.shared.clear(pauseForPressure: true)
        Task {
            await faviconRepository.clearMemoryCache()
        }
        pressureSequence += 1
        let sequence = pressureSequence

        refreshBackgroundMediaState { [weak self] in
            self?.applyMemoryPressure(pressure, sequence: sequence)
        }

        pressureReconcileTask?.cancel()
        pressureReconcileTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.applyMemoryPressure(pressure, sequence: sequence)
        }
    }

    private func applyMemoryPressure(
        _ pressure: MemoryPressureLevel,
        sequence: Int
    ) {
        guard sequence == pressureSequence,
              appliedPressureSequence != sequence
        else { return }
        appliedPressureSequence = sequence
        pressureReconcileTask?.cancel()
        pressureReconcileTask = nil
        reconcileLifecycle(pressure: pressure, mediaStateIsFresh: true)
        if pressure == .critical {
            pruneOldInteractionStates(keepingMostRecent: 10)
            evictInactiveSideApps(keepingLimit: 0)
            persist()
        } else if pressure == .warning {
            evictInactiveSideApps(keepingLimit: 1)
        }

        pressureRecoveryTask?.cancel()
        pressureRecoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, let self else { return }
            currentPressure = .normal
            WebViewWarmPool.shared.resumeAfterPressure()
            reconcileLifecycle()
        }
    }

    private func pruneOldInteractionStates(keepingMostRecent limit: Int) {
        let evictedWithState = tabs
            .filter { $0.engine == nil && $0.interactionState != nil }
            .sorted { $0.lastInteractionAt > $1.lastInteractionAt }
        for tab in evictedWithState.dropFirst(limit) {
            tab.interactionState = nil
        }
    }

    private func refreshBackgroundMediaState(
        completion: (@MainActor () -> Void)? = nil
    ) {
        let backgroundIDs = tabs
            .filter { $0.id != selectedTabID }
            .map(\.id)
        refreshMediaState(for: backgroundIDs, completion: completion)
    }

    private func refreshVisibleMediaState() {
        for tab in activeSplitTabs {
            tab.engine?.refreshMediaPlaybackState()
        }
    }

    private func refreshMediaState(
        for tabIDs: [TabID],
        timeoutMilliseconds: Int? = nil,
        completion: (@MainActor () -> Void)? = nil
    ) {
        let requestedIDs = Set(tabIDs)
        let engines = tabs.compactMap { tab in
            requestedIDs.contains(tab.id) ? tab.engine : nil
        }
        guard !engines.isEmpty else {
            completion?()
            return
        }

        var didComplete = false
        var timeoutTask: Task<Void, Never>?
        let finish: @MainActor () -> Void = {
            guard !didComplete else { return }
            didComplete = true
            timeoutTask?.cancel()
            completion?()
        }

        if let timeoutMilliseconds {
            timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(timeoutMilliseconds))
                guard !Task.isCancelled else { return }
                finish()
            }
        }

        var remaining = engines.count
        for engine in engines {
            engine.refreshMediaPlaybackState {
                remaining -= 1
                if remaining == 0 {
                    finish()
                }
            }
        }
    }

    private func reconcileLifecycle(
        now: Date = Date(),
        pressure: MemoryPressureLevel? = nil,
        browserMemoryBytes: UInt64? = nil,
        mediaStateIsFresh: Bool = false
    ) {
        let effectivePressure = pressure ?? currentPressure
        let mode = BrowserTabSleepSettings.currentMode()
        let excludedDomains = BrowserTabSleepSettings.excludedDomains()
        let visibleTabIDs = Set(activeSplitTabs.map(\.id)).union(selectedTabID.map { [$0] } ?? [])
        let snapshots = tabs.map { tab in
            let isIdleProtected = (mode.protectsPinnedTabsWhenIdle && tab.isPinned)
                || BrowserTabSleepSettings.isHostExcluded(
                    tab.url?.host,
                    excludedDomains: excludedDomains
                )
            return TabLifecycleSnapshot(
                id: tab.id,
                state: tab.lifecycleState,
                lastInteractionAt: tab.lastInteractionAt,
                protection: protectionReasons(for: tab, now: now, visibleTabIDs: visibleTabIDs),
                isIdleEvictionProtected: isIdleProtected
            )
        }
        let actions = lifecyclePolicy.actions(
            for: snapshots,
            selectedTabID: selectedTabID,
            now: now,
            physicalMemoryBytes: physicalMemoryBytes,
            memoryLimitFraction: BrowserMemoryLimitSettings.currentFraction(),
            browserMemoryBytes: browserMemoryBytes ?? currentBrowserMemoryBytes,
            pressure: effectivePressure,
            thermalState: currentThermalState,
            applicationIsActive: applicationIsActive,
            idleEvictionTimeout: mode.idleEvictionTimeout,
            hotBackgroundTabCount: mode.hotBackgroundTabCount,
            evictOnWarning: mode.evictsOnWarningPressure
        )

        let evictionIDs = actions.compactMap { action -> TabID? in
            guard case let .evict(id) = action else { return nil }
            return id
        }
        if !mediaStateIsFresh, !evictionIDs.isEmpty {
            refreshMediaState(for: evictionIDs, timeoutMilliseconds: 250) { [weak self] in
                self?.reconcileLifecycle(
                    pressure: effectivePressure,
                    browserMemoryBytes: browserMemoryBytes,
                    mediaStateIsFresh: true
                )
            }
            return
        }

        for action in actions {
            switch action {
            case let .suspend(id):
                suspend(tabID: id)
            case let .resume(id):
                resume(tabID: id)
            case let .evict(id):
                evict(tabID: id, allowFormCheck: effectivePressure != .critical)
            }
        }
    }

    private func suspend(tabID: TabID) {
        guard let tab = tab(tabID),
              !isVisibleSplitTab(tab.id),
              tab.lifecycleState == .liveBackground,
              let engine = tab.engine
        else { return }
        tab.lifecycleState = .suspended
        engine.setMediaPlaybackSuspended(true)
    }

    private func resume(tabID: TabID) {
        guard let tab = tab(tabID), let engine = tab.engine else { return }
        engine.setMediaPlaybackSuspended(false)
        tab.lifecycleState = tab.id == selectedTabID ? .active : .liveBackground
    }

    private func evict(tabID: TabID, allowFormCheck: Bool = false) {
        guard let tab = tab(tabID), !isVisibleSplitTab(tab.id) else { return }
        guard canEvict(tab, ignoreUnsavedForm: !allowFormCheck) else { return }
        guard allowFormCheck, let engine = tab.engine else {
            finalizeEviction(tab, ignoreUnsavedForm: !allowFormCheck)
            return
        }
        Task { @MainActor [weak self, weak tab] in
            let hasUnsaved = await engine.hasUnsavedUserInput(timeoutMilliseconds: 150)
            guard let self, let tab, tab.engine === engine else { return }
            if hasUnsaved {
                tab.hasDetectedUnsavedForm = true
                return
            }
            self.finalizeEviction(tab, ignoreUnsavedForm: false)
        }
    }

    private func finalizeEviction(_ tab: BrowserTab, ignoreUnsavedForm: Bool = false) {
        guard !isVisibleSplitTab(tab.id),
              canEvict(tab, ignoreUnsavedForm: ignoreUnsavedForm)
        else { return }
        let interval = lifecycleSignposter.beginInterval("Tab eviction")
        defer { lifecycleSignposter.endInterval("Tab eviction", interval) }

        if let engine = tab.engine {
            tab.url = engine.url ?? tab.url
            if engine.title != BrowserLocalization.string("new_tab") {
                tab.title = engine.title
            }
            tab.interactionState = engine.captureInteractionState()
            engine.invalidate()
        }
        tab.engine = nil
        tab.mediaPlayback = nil
        tab.hasCameraCapture = false
        tab.hasMicrophoneCapture = false
        tab.engineProtectionReasons = []
        tab.hasDetectedUnsavedForm = false
        tab.lifecycleState = .evicted
        tab.isLoading = false
        tab.progress = 0
        updateNavigationAvailability(for: tab)
        lifecycleLogger.debug("Evicted a background tab")
    }

    private func canEvict(_ tab: BrowserTab, ignoreUnsavedForm: Bool = false) -> Bool {
        var reasons = protectionReasons(for: tab, now: Date())
        reasons.remove(.gracePeriod)
        if ignoreUnsavedForm {
            reasons.remove(.unsavedForm)
        }
        return reasons.isEmpty
    }

    private func dispose(tab: BrowserTab) {
        tab.faviconTask?.cancel()
        tab.interactionState = nil
        tab.engine?.invalidate()
        tab.engine = nil
        tab.mediaPlayback = nil
        tab.hasCameraCapture = false
        tab.hasMicrophoneCapture = false
    }

    private func protectionReasons(
        for tab: BrowserTab,
        now: Date,
        visibleTabIDs: Set<TabID>? = nil
    ) -> TabProtectionReason {
        var reasons = tab.engineProtectionReasons
        if visibleTabIDs?.contains(tab.id) ?? isVisibleSplitTab(tab.id) {
            reasons.insert(.active)
        }
        if tab.hasDetectedUnsavedForm {
            reasons.insert(.unsavedForm)
        }
        if now < tab.evictionGraceUntil {
            reasons.insert(.gracePeriod)
        }
        return reasons
    }

    private func isVisibleSplitTab(_ tabID: TabID) -> Bool {
        tabID == selectedTabID || activeSplitTabs.contains { $0.id == tabID }
    }

    private func engineProtectionReasons(
        for session: WebEngineSession
    ) -> TabProtectionReason {
        var reasons: TabProtectionReason = []
        if session.isPlayingMedia { reasons.insert(.audibleMedia) }
        if session.hasActiveCapture { reasons.insert(.capture) }
        if session.isElementFullscreen { reasons.insert(.fullscreen) }
        if session.isPresentingPictureInPicture { reasons.insert(.pictureInPicture) }
        if session.hasPendingUIFlow { reasons.insert(.pendingUIFlow) }
        return reasons
    }

    private var currentThermalState: LifecycleThermalState {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            .nominal
        case .fair:
            .fair
        case .serious:
            .serious
        case .critical:
            .critical
        @unknown default:
            .serious
        }
    }

    private var tabSelectionOrder: [BrowserTab] {
        var result = pinnedTabs

        func appendItems(in parentID: TabFolderID?) {
            for item in sidebarItems(in: parentID) {
                switch item {
                case let .tab(tab):
                    result.append(tab)
                case let .folder(folder):
                    if folder.isExpanded {
                        appendItems(in: folder.id)
                    }
                }
            }
        }

        appendItems(in: nil)
        return result
    }

    private func folder(_ id: TabFolderID) -> TabFolder? {
        folders.first { $0.id == id }
    }

    private func space(_ id: TabSpaceID) -> TabSpace? {
        spaces.first { $0.id == id }
    }

    private func rememberedTabID(in spaceID: TabSpaceID) -> TabID? {
        guard let remembered = space(spaceID)?.lastSelectedTabID,
              tabs.contains(where: { $0.id == remembered && $0.spaceID == spaceID })
        else { return nil }
        return remembered
    }

    private func isFolder(_ candidateID: TabFolderID, descendantOf ancestorID: TabFolderID) -> Bool {
        var currentID: TabFolderID? = candidateID
        var visited: Set<TabFolderID> = []
        while let id = currentID, visited.insert(id).inserted {
            if id == ancestorID { return true }
            currentID = folder(id)?.parentID
        }
        return false
    }

    private func folderSubtreeIDs(rootedAt rootID: TabFolderID) -> Set<TabFolderID> {
        var result: Set<TabFolderID> = [rootID]
        var pending = [rootID]
        while let parentID = pending.popLast() {
            let children = folders
                .filter { $0.parentID == parentID && !result.contains($0.id) }
                .map(\.id)
            result.formUnion(children)
            pending.append(contentsOf: children)
        }
        return result
    }

    private func nextPosition(
        in parentID: TabFolderID?,
        excludingFolderID: TabFolderID? = nil,
        spaceID proposedSpaceID: TabSpaceID? = nil
    ) -> Int64 {
        let spaceID = proposedSpaceID
            ?? parentID.flatMap(folder)?.spaceID
            ?? selectedSpaceID
        let tabPositions = tabs
            .filter {
                $0.spaceID == spaceID && !$0.isPinned && $0.folderID == parentID
            }
            .map(\.position)
        let folderPositions = folders
            .filter {
                $0.spaceID == spaceID
                    && $0.parentID == parentID
                    && $0.id != excludingFolderID
            }
            .map(\.position)
        return (tabPositions + folderPositions).max().map { $0 + 1024 } ?? 1024
    }

    func moveTabs(
        _ ids: Set<TabID>,
        to proposedFolderID: TabFolderID?,
        persistChange: Bool = true
    ) {
        guard !ids.isEmpty,
              proposedFolderID.flatMap(folder)?.isSplit != true
        else { return }
        dissolveSplits(containing: ids)
        let destinationID = proposedFolderID.flatMap(folder) == nil ? nil : proposedFolderID
        let destinationSpaceID = destinationID.flatMap(folder)?.spaceID
        if let destinationID {
            folder(destinationID)?.isExpanded = true
        }
        let orderedTabs = orderedTabs(in: ids)
        let effectiveSpaceID = destinationSpaceID ?? orderedTabs.first?.spaceID ?? selectedSpaceID
        var position = nextPosition(in: destinationID, spaceID: effectiveSpaceID)
        for tab in orderedTabs {
            tab.isPinned = false
            tab.spaceID = effectiveSpaceID
            tab.folderID = destinationID
            tab.position = position
            position += 1024
        }
        if persistChange { persist() }
    }

    private func moveTabs(_ ids: Set<TabID>, toSpace spaceID: TabSpaceID) {
        guard !ids.isEmpty, space(spaceID) != nil else { return }
        let movesActiveTab = selectedTabID.map(ids.contains) == true
        if movesActiveTab { backgroundVisibleTabs() }
        dissolveSplits(containing: ids)
        let movingTabs = orderedTabs(in: ids)
        guard !movingTabs.isEmpty else { return }
        var regularPosition = nextPosition(in: nil, spaceID: spaceID)
        for tab in movingTabs {
            tab.spaceID = spaceID
            tab.folderID = nil
            if tab.isPinned && spaceID != .bookmarks {
                tab.position = nextPinnedPosition(in: spaceID)
            } else {
                tab.isPinned = false
                tab.position = regularPosition
                regularPosition += 1024
            }
        }
        selectedTabIDs.subtract(ids)
        if movesActiveTab {
            selectedTabID = tabs.first(where: { $0.spaceID == selectedSpaceID })?.id
            selectedTabIDs = Set(selectedTabID.map { [$0] } ?? [])
            selectionAnchorID = selectedTabID
            activateSelectedTabIfNeeded()
            if selectedTabID == nil { newTab() }
        }
        reconcileLifecycle()
        persist()
    }

    func moveTabs(_ ids: Set<TabID>, before targetID: TabID?) {
        guard let targetID else {
            moveTabs(ids, to: nil)
            return
        }
        moveTabs(ids, relativeTo: targetID, insertAfter: false)
    }

    func moveTabs(
        _ ids: Set<TabID>,
        relativeTo targetID: TabID,
        insertAfter: Bool,
        persistChange: Bool = true
    ) {
        guard !ids.isEmpty,
              let target = tab(targetID),
              !ids.contains(targetID),
              target.folderID.flatMap(folder)?.isSplit != true
        else { return }
        dissolveSplits(containing: ids)
        let movingTabs = orderedTabs(in: ids)
        guard !movingTabs.isEmpty else { return }

        for tab in movingTabs {
            tab.isPinned = target.isPinned
            tab.spaceID = target.spaceID
            tab.folderID = target.isPinned ? nil : target.folderID
        }

        if target.isPinned {
            var siblings = pinnedTabs.filter { !ids.contains($0.id) }
            var index = siblings.firstIndex { $0.id == targetID } ?? siblings.endIndex
            if insertAfter, index < siblings.endIndex { index += 1 }
            siblings.insert(contentsOf: movingTabs, at: index)
            for (index, tab) in siblings.enumerated() {
                tab.position = Int64(index + 1) * 1024
            }
        } else {
            var items = sidebarItems(in: target.folderID).filter { item in
                if case let .tab(tab) = item { return !ids.contains(tab.id) }
                return true
            }
            var insertionIndex = items.firstIndex { item in
                if case let .tab(tab) = item { return tab.id == targetID }
                return false
            } ?? items.endIndex
            if insertAfter, insertionIndex < items.endIndex { insertionIndex += 1 }
            items.insert(contentsOf: movingTabs.map(SidebarTreeItem.tab), at: insertionIndex)
            assignPositions(to: items)
        }
        if persistChange { persist() }
    }

    func moveTabs(
        _ ids: Set<TabID>,
        relativeTo folderID: TabFolderID,
        insertAfter: Bool,
        persistChange: Bool = true
    ) {
        guard !ids.isEmpty,
              let targetFolder = folder(folderID),
              !targetFolder.isSplit
        else { return }
        dissolveSplits(containing: ids)
        let movingTabs = orderedTabs(in: ids)
        guard !movingTabs.isEmpty else { return }
        for tab in movingTabs {
            tab.isPinned = false
            tab.spaceID = targetFolder.spaceID
            tab.folderID = targetFolder.parentID
        }

        var items = sidebarItems(in: targetFolder.parentID).filter { item in
            if case let .tab(tab) = item { return !ids.contains(tab.id) }
            return true
        }
        var insertionIndex = items.firstIndex { item in
            if case let .folder(folder) = item { return folder.id == folderID }
            return false
        } ?? items.endIndex
        if insertAfter, insertionIndex < items.endIndex { insertionIndex += 1 }
        items.insert(contentsOf: movingTabs.map(SidebarTreeItem.tab), at: insertionIndex)
        assignPositions(to: items)
        if persistChange { persist() }
    }

    @discardableResult
    func moveFolder(
        _ id: TabFolderID,
        relativeTo targetID: TabFolderID,
        insertAfter: Bool,
        persistChange: Bool = true
    ) -> Bool {
        guard let moving = folder(id),
              let target = folder(targetID),
              id != targetID,
              moving.spaceID == target.spaceID,
              !target.isSplit
        else { return false }
        let parentID = target.parentID
        if parentID == id || parentID.map({ isFolder($0, descendantOf: id) }) == true {
            return false
        }
        moving.parentID = parentID
        var items = sidebarItems(in: parentID).filter { item in
            if case let .folder(folder) = item { return folder.id != id }
            return true
        }
        var insertionIndex = items.firstIndex { item in
            if case let .folder(folder) = item { return folder.id == targetID }
            return false
        } ?? items.endIndex
        if insertAfter, insertionIndex < items.endIndex { insertionIndex += 1 }
        items.insert(.folder(moving), at: insertionIndex)
        assignPositions(to: items)
        if persistChange { persist() }
        return true
    }

    func beginDraggingTabs(_ ids: Set<TabID>) {
        draggingTabIDs = ids
        draggingFolderID = nil
    }

    func beginDraggingFolder(_ id: TabFolderID) {
        draggingTabIDs = []
        draggingFolderID = id
        splitDropSide = nil
    }

    func finishDragReordering() {
        splitDropSide = nil
        draggingTabIDs = []
        draggingFolderID = nil
        persist()
    }

    private func orderedTabs(in ids: Set<TabID>) -> [BrowserTab] {
        let visibleTabs = tabSelectionOrder.filter { ids.contains($0.id) }
        let visibleIDs = Set(visibleTabs.map(\.id))
        let hiddenTabs = tabs
            .filter { ids.contains($0.id) && !visibleIDs.contains($0.id) }
            .sorted { $0.position < $1.position }
        return visibleTabs + hiddenTabs
    }

    private func normalizeSiblingPositions(in parentID: TabFolderID?) {
        assignPositions(to: sidebarItems(in: parentID))
    }

    private func normalizeAllSiblingPositions() {
        let originalSpaceID = selectedSpaceID
        for space in spaces {
            selectedSpaceID = space.id
            for (index, tab) in pinnedTabs.enumerated() {
                tab.position = Int64(index + 1) * 1024
            }
            normalizeSiblingPositions(in: nil)
            for folder in folders where folder.spaceID == space.id {
                normalizeSiblingPositions(in: folder.id)
            }
        }
        selectedSpaceID = originalSpaceID
    }

    private func assignPositions(to items: [SidebarTreeItem]) {
        for (index, item) in items.enumerated() {
            let position = Int64(index + 1) * 1024
            switch item {
            case let .tab(tab): tab.position = position
            case let .folder(folder): folder.position = position
            }
        }
    }

    private func sanitizeFolderTree() {
        let validIDs = Set(folders.map(\.id))
        for folder in folders where folder.parentID.map({ parentID in
            !validIDs.contains(parentID) || self.folder(parentID)?.spaceID != folder.spaceID
        }) == true {
            folder.parentID = nil
        }
        for value in folders {
            if let parentID = value.parentID,
               isFolder(parentID, descendantOf: value.id) {
                value.parentID = nil
            }
        }
        for tab in tabs {
            if tab.spaceID == .bookmarks { tab.isPinned = false }
            if tab.isPinned || tab.folderID.map({ folderID in
                !validIDs.contains(folderID) || self.folder(folderID)?.spaceID != tab.spaceID
            }) == true {
                tab.folderID = nil
            }
        }

        let invalidSplits = folders.filter { folder in
            folder.isSplit && splitTabs(in: folder.id).count != 2
        }
        for split in invalidSplits {
            for tab in splitTabs(in: split.id) {
                tab.folderID = split.parentID
                tab.position = split.position
            }
            folders.removeAll { $0.id == split.id }
        }
        for split in folders where split.isSplit {
            split.symbolName = "rectangle.split.2x1"
            split.splitRatio = min(max(split.splitRatio ?? 0.5, 0.2), 0.8)
            split.name = splitDisplayName(for: split.id)
        }
    }

    private static func removeLegacyTabSnapshotCache() {
        guard let cachesURL = FileManager.default.urls(
            for: .cachesDirectory,
            in: .userDomainMask
        ).first else { return }
        let snapshotDirectory = cachesURL
            .appending(path: "Point", directoryHint: .isDirectory)
            .appending(path: "TabSnapshots", directoryHint: .isDirectory)
        Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: snapshotDirectory)
        }
    }

    public func flushSession() async {
        flushSessionImmediately = true
        await persistenceTask?.value
        await flushSideAppsPersistence()
        flushSessionImmediately = false
    }

    private func persist(syncExtensions: Bool = true) {
        if !isPrivate, syncExtensions { extensionManager.sync(self) }
        guard !isPrivate else { return }
        let snapshot = BrowserSessionSnapshot(
            selectedTabID: selectedTabID,
            selectedSpaceID: selectedSpaceID,
            sidebarMode: sidebarMode,
            tabs: tabs.filter { !$0.isSettings }.map(\.snapshot),
            folders: folders.map(\.snapshot),
            spaces: spaces.map(\.snapshot)
        )
        pendingSessionSnapshot = snapshot
        guard persistenceTask == nil else { return }
        persistenceTask = Task {
            while let snapshot = pendingSessionSnapshot {
                if !flushSessionImmediately {
                    try? await Task.sleep(for: .milliseconds(150))
                }
                guard let latest = pendingSessionSnapshot else { break }
                pendingSessionSnapshot = nil
                try? await repository.save(latest)
                _ = snapshot
            }
            persistenceTask = nil
        }
    }
}
