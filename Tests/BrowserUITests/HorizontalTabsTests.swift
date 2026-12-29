import BrowserCore
import BrowserPersistence
import CoreGraphics
import Foundation
import Testing
@testable import BrowserUI

@Suite("Horizontal tabs and layout modes")
@MainActor
struct HorizontalTabsTests {
    @Test
    func tabBarPreferencesPersistLayoutAndStyle() {
        let suiteName = "HorizontalTabsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = BrowserTabBarPreferences(defaults: defaults)
        #expect(prefs.layout == .vertical)
        #expect(prefs.horizontalStyle == .standard)
        #expect(!prefs.showsGlassWindowFrame)
        #expect(!prefs.showsGlassFrameWithHiddenSidebar)

        prefs.layout = .horizontal
        prefs.horizontalStyle = .minimal
        prefs.showsGlassWindowFrame = true
        prefs.showsGlassFrameWithHiddenSidebar = true

        let reloaded = BrowserTabBarPreferences(defaults: defaults)
        #expect(reloaded.layout == .horizontal)
        #expect(reloaded.horizontalStyle == .minimal)
        #expect(reloaded.showsGlassWindowFrame)
        #expect(reloaded.showsGlassFrameWithHiddenSidebar)
    }

    @Test
    func sidebarAutoHidesWhileHorizontalBarStaysPinned() {
        let (model, cleanup) = makeModel()
        defer { cleanup() }

        #expect(model.tabBarLayout == .vertical)
        #expect(model.sidebarMode == .pinned)
        #expect(model.topBarMode == .pinned)
        #expect(model.showsWindowTrafficLights)

        model.toggleChromeMode()
        #expect(model.sidebarMode == .autoHide)
        #expect(!model.isSidebarVisible)
        #expect(!model.showsWindowTrafficLights)

        model.setTabBarLayout(.horizontal)
        #expect(model.topBarMode == .pinned)
        #expect(model.isTopBarVisible)
        #expect(model.showsWindowTrafficLights)

        // Horizontal tab bar does not have a hidden / auto-hide mode.
        model.toggleChromeMode()
        model.toggleTopBarMode()
        model.hideAutoHideTopBar()
        #expect(model.topBarMode == .pinned)
        #expect(model.isTopBarVisible)
        #expect(model.showsWindowTrafficLights)

        model.presentDownloads()
        #expect(model.isTopBarVisible)
        #expect(model.isDownloadsPresented)
    }

    @Test
    func visualIndexAndAdjacentTabNavigationRespectPinnedOrder() {
        let (model, cleanup) = makeModel()
        defer { cleanup() }

        let first = open(URL(string: "https://first.example")!, in: model)
        let second = open(URL(string: "https://second.example")!, in: model)
        let third = open(URL(string: "https://third.example")!, in: model)
        model.setPinned(true, for: third)

        // Visual order: pinned (third), then first, then second.
        #expect(model.orderedSpaceTabs.map(\.id) == [third, first, second])

        model.selectTab(atVisualIndex: 1)
        #expect(model.selectedTabID == third)

        model.selectTab(atVisualIndex: 2)
        #expect(model.selectedTabID == first)

        model.selectTab(atVisualIndex: 9)
        #expect(model.selectedTabID == second)

        model.selectAdjacentTab(by: 1)
        #expect(model.selectedTabID == third)

        model.selectAdjacentTab(by: -1)
        #expect(model.selectedTabID == second)
    }

    @Test
    func splitDropSideExcludesTopBarRegion() {
        let (model, cleanup) = makeModel()
        defer { cleanup() }

        model.webSurfaceFrame = CGRect(x: 0, y: 0, width: 1000, height: 700)
        let topBarFrame = CGRect(x: 0, y: 0, width: 1000, height: 76)

        #expect(model.splitDropSide(at: CGPoint(x: 200, y: 40), excludingTopBar: topBarFrame) == nil)
        #expect(model.splitDropSide(at: CGPoint(x: 200, y: 200), excludingTopBar: topBarFrame) == .left)
        #expect(model.splitDropSide(at: CGPoint(x: 800, y: 200), excludingTopBar: topBarFrame) == .right)
    }

    @Test
    func switchingBetweenVerticalStandardAndMinimalPreservesFoldersAndSplits() {
        let (model, cleanup) = makeModel()
        defer { cleanup() }

        let a = open(URL(string: "https://a.example")!, in: model)
        let b = open(URL(string: "https://b.example")!, in: model)
        let c = open(URL(string: "https://c.example")!, in: model)
        let folderID = model.createFolder(containing: [a])
        model.selectTab(b)
        model.createSplit(with: c, placingOn: .right)

        model.dispatch(.setTabBarLayout(.horizontal))
        model.dispatch(.setHorizontalTabBarStyle(.minimal))
        #expect(model.tabBarLayout == .horizontal)
        #expect(model.horizontalTabBarStyle == .minimal)
        #expect(model.tabs.first { $0.id == a }?.folderID == folderID)
        #expect(model.activeSplitTabs.map(\.id) == [b, c])

        model.dispatch(.setHorizontalTabBarStyle(.standard))
        model.dispatch(.toggleTabBarLayout)
        #expect(model.tabBarLayout == .vertical)
        #expect(model.tabs.first { $0.id == a }?.folderID == folderID)
        #expect(model.activeSplitTabs.map(\.id) == [b, c])
    }

    @Test
    func trafficLightLayoutCentersCleanlyAndPreventsOverlapAcrossModes() {
        let verticalPinned = WindowTrafficLightLayout.metrics(
            tabBarLayout: .vertical,
            horizontalStyle: .standard,
            isFloatingChrome: false
        )
        #expect(verticalPinned.leadingX == 16)
        #expect(verticalPinned.centerYFromTop == 19)
        #expect(verticalPinned.requiredTitlebarHeight(baseHeight: 32) == 32)

        let verticalFloating = WindowTrafficLightLayout.metrics(
            tabBarLayout: .vertical,
            horizontalStyle: .standard,
            isFloatingChrome: true
        )
        #expect(verticalFloating.leadingX == SidebarLayout.floatingInset + 14)
        #expect(verticalFloating.centerYFromTop == SidebarLayout.floatingInset + 19)
        #expect(verticalFloating.requiredTitlebarHeight(baseHeight: 32) >= 36)

        let standardPinned = WindowTrafficLightLayout.metrics(
            tabBarLayout: .horizontal,
            horizontalStyle: .standard,
            isFloatingChrome: false
        )
        #expect(standardPinned.centerYFromTop == TopTabBarLayout.standardTabRowHeight / 2)

        let minimalPinned = WindowTrafficLightLayout.metrics(
            tabBarLayout: .horizontal,
            horizontalStyle: .minimal,
            isFloatingChrome: false
        )
        #expect(minimalPinned.centerYFromTop == TopTabBarLayout.minimalTotalHeight / 2)

        let zoomRightEdge = standardPinned.leadingX
            + WindowTrafficLightLayout.defaultButtonPitch * 2
            + WindowTrafficLightLayout.defaultButtonSize.width
        let standardInset = WindowTrafficLightLayout.horizontalLeadingInset(
            style: .standard,
            isFloating: false,
            isFullScreen: false
        )
        #expect(standardInset >= zoomRightEdge + WindowTrafficLightLayout.trailingBreathingRoom)
        #expect(
            WindowTrafficLightLayout.horizontalLeadingInset(
                style: .standard,
                isFloating: false,
                isFullScreen: true
            ) == 10
        )

        let unflippedOrigin = standardPinned.origin(
            forButtonIndex: 0,
            buttonSize: CGSize(width: 14, height: 14),
            buttonPitch: 23,
            superviewHeight: 32,
            isSuperviewFlipped: false
        )
        #expect(unflippedOrigin == CGPoint(x: 15, y: 5))

        let flippedOrigin = standardPinned.origin(
            forButtonIndex: 2,
            buttonSize: CGSize(width: 14, height: 14),
            buttonPitch: 23,
            superviewHeight: 32,
            isSuperviewFlipped: true
        )
        #expect(flippedOrigin == CGPoint(x: 61, y: 13))
    }

    @Test
    func inlineOmniboxAppliesToStandardHorizontalBarOnly() {
        let (model, cleanup) = makeModel()
        defer { cleanup() }

        #expect(!model.usesInlineTopOmnibox)

        model.setTabBarLayout(.horizontal)
        model.setHorizontalTabBarStyle(.standard)
        #expect(model.usesInlineTopOmnibox)

        model.presentOmnibox(clearText: false)
        #expect(model.isOmniboxPresented)
        #expect(model.isTopBarVisible)
        #expect(model.usesInlineTopOmnibox)

        model.setHorizontalTabBarStyle(.minimal)
        #expect(!model.usesInlineTopOmnibox)
    }

    @Test
    func glassWindowFrameHidesWhenSidebarIsAutoHiddenUnlessOptedIn() {
        let (model, cleanup) = makeModel()
        defer { cleanup() }

        #expect(!model.isGlassWindowFrameActive)

        model.setShowsGlassWindowFrame(true)
        #expect(model.isGlassWindowFrameActive)

        model.toggleSidebarMode()
        #expect(model.sidebarMode == .autoHide)
        #expect(!model.isGlassWindowFrameActive)

        model.setShowsGlassFrameWithHiddenSidebar(true)
        #expect(model.isGlassWindowFrameActive)

        model.setShowsGlassFrameWithHiddenSidebar(false)
        model.setTabBarLayout(.horizontal)
        #expect(model.isGlassWindowFrameActive)
    }

    @Test
    func openingSideAppEnablesGlassWindowFrameForDivider() {
        let (model, cleanup) = makeModel()
        defer { cleanup() }

        #expect(!model.showsGlassWindowFrame)
        #expect(!model.isGlassWindowFrameActive)

        model.openSideApp()
        #expect(model.isSideAppPanelOpen)
        #expect(model.isGlassWindowFrameActive)

        model.toggleSidebarMode()
        #expect(model.sidebarMode == .autoHide)
        #expect(model.isGlassWindowFrameActive)

        model.closeSideApp()
        #expect(!model.isSideAppPanelOpen)
        #expect(!model.isGlassWindowFrameActive)
    }

    private func makeModel() -> (BrowserWindowModel, () -> Void) {
        let suiteName = "HorizontalTabsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let preferences = BrowserTabBarPreferences(defaults: defaults)
        let model = BrowserWindowModel(
            repository: InMemorySessionRepository(),
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository(),
            isPrivate: true,
            tabBarPreferences: preferences
        )
        return (model, { defaults.removePersistentDomain(forName: suiteName) })
    }

    private func open(_ url: URL, in model: BrowserWindowModel) -> TabID {
        if model.selectedTabID == nil {
            model.navigate(to: url)
        } else {
            model.newTab()
            model.omniboxText = url.absoluteString
            model.submitOmnibox()
        }
        return model.selectedTabID!
    }
}
