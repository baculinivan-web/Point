import AppKit
import BrowserCore
import WebKit

extension BrowserShortcutAction {
    @MainActor
    func isAvailable(in model: BrowserWindowModel?) -> Bool {
        guard let model else { return self == .newWindow }
        let tab = model.activeTab
        switch self {
        case .closeWindow: return model.hostWindow != nil
        case .closeTab: return tab != nil || model.previewTab != nil
        case .duplicateTab, .bookmarkTab, .copyAddress: return tab?.url != nil
        case .pinTab: return tab?.isSettings == false && model.selectedSpaceID != .bookmarks
        case .moveToWindow: return !model.isPrivate && tab?.isSettings == false
        case .sleepTab: return !backgroundSelection(in: model, suspended: false).isEmpty
        case .wakeTab: return !backgroundSelection(in: model, suspended: true).isEmpty
        case .splitWithNextTab:
            return splitCandidate(in: model) != nil
        case .focusOtherPane: return !model.activeSplitTabs.isEmpty
        case .expandPreview, .closePreview: return model.previewTab != nil
        case .previousSpace: return model.canSwitchSpace(by: -1)
        case .nextSpace: return model.canSwitchSpace(by: 1)
        case .showBookmarks: return model.spaces.contains { $0.id == .bookmarks }
        case .folderFromSelection, .moveOutOfFolder: return tab?.isSettings == false
        case .sidebar: return model.tabBarLayout == .vertical && model.previewTab == nil
        case .downloads: return model.previewTab == nil
        case .back, .forward, .reload, .hardReload: return tab?.isSettings == false
        case .find, .stop, .zoomIn, .zoomOut, .resetZoom: return tab?.engine != nil
        case .sideAppReload, .sideAppHome, .sideAppInTab: return model.isSideAppPanelOpen
        default: return true
        }
    }

    @MainActor
    func perform(in model: BrowserWindowModel?) {
        guard isAvailable(in: model) else { return }
        guard let model else {
            NSApp.sendAction(#selector(NSWindowController.newWindowForTab(_:)), to: nil, from: nil)
            return
        }
        if let index = Self.numberedTabs.firstIndex(of: self) {
            model.selectTab(atVisualIndex: index + 1)
            return
        }

        let tab = model.activeTab
        switch self {
        case .newTab: model.newTab()
        case .newWindow, .privateWindow: model.openWindowRequest?(self == .privateWindow)
        case .closeWindow: model.hostWindow?.performClose(nil)
        case .closeTab:
            if model.previewTab != nil { model.dismissPreview() }
            else if let tab { model.closeTab(tab.id) }
        case .reopenTab: model.reopenClosedTab()
        case .duplicateTab: if let url = tab?.url { _ = model.openTab(url: url, inBackground: false) }
        case .previousTab: model.selectAdjacentTab(by: -1)
        case .nextTab: model.selectAdjacentTab(by: 1)
        case .recentForward: model.selectMostRecentOtherTab()
        case .recentBackward: model.selectMostRecentOtherTab(backwards: true)
        case .pinTab: if let tab { model.setPinned(!tab.isPinned, for: tab.id) }
        case .bookmarkTab: if let tab { model.saveTabAsBookmark(tab.id) }
        case .moveToWindow: model.transferSelectedTabsToNewWindow()
        case .sleepTab: backgroundSelection(in: model, suspended: false).forEach(model.sleepTab)
        case .wakeTab: backgroundSelection(in: model, suspended: true).forEach(model.wakeTab)
        case .splitWithNextTab:
            if let candidate = splitCandidate(in: model) { model.createSplit(with: candidate, placingOn: .right) }
        case .focusOtherPane:
            if let companion = model.activeSplitTabs.first(where: { $0.id != tab?.id }) {
                model.selectTab(companion.id)
            }
        case .expandPreview: model.expandPreviewToTab()
        case .closePreview: model.dismissPreview()
        case .previousSpace: model.switchSpace(by: -1)
        case .nextSpace: model.switchSpace(by: 1)
        case .newSpace: model.createSpace()
        case .showBookmarks: model.selectSpace(.bookmarks)
        case .newFolder: model.createFolder()
        case .folderFromSelection: model.createFolderFromSelection()
        case .moveOutOfFolder: model.moveSelectedTabs(to: nil)
        case .address: model.presentOmnibox()
        case .find: model.isFindPresented = true
        case .copyAddress: model.copyActivePageURL()
        case .back: if let tab { model.dispatch(.goBack(tab.id)) }
        case .forward: if let tab { model.dispatch(.goForward(tab.id)) }
        case .reload, .hardReload:
            if let tab { model.dispatch(.reload(tab.id, bypassCache: self == .hardReload)) }
        case .stop: tab?.engine?.stop()
        case .zoomIn, .zoomOut, .resetZoom:
            if let webView = tab?.engine?.webView {
                let factor = self == .zoomIn ? 1.2 : 1 / 1.2
                webView.pageZoom = self == .resetZoom ? 1 : min(3, max(0.5, webView.pageZoom * factor))
                let percentage = Double(webView.pageZoom).formatted(.percent.precision(.fractionLength(0)))
                model.showToast(
                    BrowserLocalization.string("page_zoom_status", percentage), symbol: "magnifyingglass"
                )
            }
        case .sidebar: model.toggleChromeMode()
        case .toggleLayout: model.toggleTabBarLayout()
        case .verticalTabs: model.setTabBarLayout(.vertical)
        case .horizontalTabs, .minimalTabs:
            model.setHorizontalTabBarStyle(self == .minimalTabs ? .minimal : .standard)
            model.setTabBarLayout(.horizontal)
        case .windowFrame: model.toggleGlassWindowFrame()
        case .memoryUsage: model.toggleMemoryUsageDisplay()
        case .sideApp: model.toggleSideApp()
        case .sideAppSettings: model.presentSettings(.sideApp)
        case .sideAppReload: model.sideAppReload()
        case .sideAppHome: model.sideAppGoHome()
        case .sideAppInTab: model.openSideAppInTab()
        case .settings: model.presentSettings()
        case .shortcutSettings: model.presentSettings(.shortcuts)
        case .extensions: model.presentSettings(.extensions)
        case .history: model.presentBrowsingHistory()
        case .downloads: model.toggleDownloads()
        case .sitePermissions: model.presentSitePermissions()
        case .clearData: model.presentClearBrowsingData()
        case .defaultBrowser: model.makeDefaultBrowser()
        case .passkeys: model.requestPasskeyAccess()
        case .tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8, .lastTab: break
        }
    }

    @MainActor
    private func backgroundSelection(in model: BrowserWindowModel, suspended: Bool) -> [TabID] {
        model.tabs.filter {
            model.selectedTabIDs.contains($0.id) && $0.id != model.selectedTabID
                && $0.lifecycleState == (suspended ? .suspended : .liveBackground)
        }.map(\.id)
    }

    @MainActor
    private func splitCandidate(in model: BrowserWindowModel) -> TabID? {
        let tabs = model.orderedSpaceTabs.filter { !$0.isSettings }
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == model.selectedTabID }) else {
            return nil
        }
        let candidate = tabs[(index + 1) % tabs.count].id
        return model.canCreateSplit(with: candidate) ? candidate : nil
    }
}

private extension BrowserWindowModel {
    func selectMostRecentOtherTab(backwards: Bool = false) {
        let switcher = TabSwitcherState()
        switcher.advance(in: self, backwards: backwards)
        switcher.commit(in: self)
    }
}
