import BrowserCore
import BrowserPersistence
import Foundation
import Testing
@testable import BrowserUI

@Suite("Browser window tab navigation")
@MainActor
struct BrowserWindowNavigationTests {
    @Test
    func settingsOpenAsReusableTab() {
        let model = makeModel()
        let first = open(URL(string: "https://first.example")!, in: model)
        model.presentSettings()
        let settings = model.selectedTabID
        #expect(settings != first)
        #expect(model.activeTab?.isSettings == true)
        model.selectTab(first)
        #expect(model.activeTab?.isSettings == false)
        model.presentSettings(.performance)
        #expect(model.selectedTabID == settings)
        #expect(model.presentedSettingsSection == .performance)
        model.dismissSettings()
        #expect(model.selectedTabID == first)
    }

    @Test
    func settingsCannotBeAddedToSplitInEitherDirection() {
        let model = makeModel()
        let page = open(URL(string: "https://first.example")!, in: model)
        model.presentSettings()
        let settings = model.selectedTabID!
        #expect(!model.canCreateSplit(with: page))
        model.selectTab(page)
        #expect(!model.canCreateSplit(with: settings))
    }

    @Test
    func restoringEmptySelectedSpaceOpensNewTabComposer() async throws {
        let repository = InMemorySessionRepository(persistsWithinLifetime: true)
        let emptySpace = TabSpaceID()
        let snapshot = BrowserSessionSnapshot(
            selectedTabID: TabID(), selectedSpaceID: emptySpace, sidebarMode: .pinned,
            tabs: [PersistedTab(id: TabID(), title: "Page", url: URL(string: "https://first.example")!, isPinned: false, spaceID: .default, position: 1024)],
            spaces: [.default, PersistedTabSpace(id: emptySpace, name: "Empty", position: 2048)]
        )
        try await repository.save(snapshot)
        let model = BrowserWindowModel(repository: repository,
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository(), isPrivate: true)
        await model.restoreSession()
        #expect(model.selectedSpaceID == emptySpace)
        #expect(model.isComposingNewTab)
    }

    @Test
    func closingSelectedTabReturnsToMostRecentlyActiveTab() {
        let model = makeModel()
        let first = open(URL(string: "https://first.example")!, in: model)
        _ = open(URL(string: "https://second.example")!, in: model)
        let third = open(URL(string: "https://third.example")!, in: model)

        model.selectTab(first)
        model.selectTab(third)
        model.closeTab(third)

        #expect(model.selectedTabID == first)
    }

    @Test
    func selectingNestedTabExpandsItsFolderPath() {
        let model = makeModel()
        let nestedTab = open(URL(string: "https://nested.example")!, in: model)
        let otherTab = open(URL(string: "https://other.example")!, in: model)
        let parentID = model.createFolder(containing: [nestedTab])
        let childID = model.createFolder(inside: parentID, containing: [nestedTab])

        model.toggleFolder(childID)
        model.toggleFolder(parentID)
        model.selectTab(otherTab)
        model.selectTab(nestedTab)

        #expect(model.folders.first { $0.id == parentID }?.isExpanded == true)
        #expect(model.folders.first { $0.id == childID }?.isExpanded == true)
    }

    private func makeModel() -> BrowserWindowModel {
        BrowserWindowModel(
            repository: InMemorySessionRepository(),
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository(),
            isPrivate: true
        )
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
