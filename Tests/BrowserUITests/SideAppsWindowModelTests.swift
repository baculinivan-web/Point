import BrowserCore
import BrowserPersistence
import Foundation
import Testing
@testable import BrowserUI

@Suite("Side App window model")
@MainActor
struct SideAppsWindowModelTests {
    @Test("Manages a single configured Side App with preset selection, custom URL, and persistence")
    func singleSideAppConfigurationAndPersistence() async throws {
        let sideAppRepository = InMemorySideAppRepository(persistsWithinLifetime: true)
        let model = makeModel(sideAppRepository: sideAppRepository, isPrivate: false)
        defer { model.closeAllEngines() }

        await model.restoreSideApps()
        #expect(model.sideApp.displayTitle == "ChatGPT")
        #expect(model.configuredSideAppAIProvider == .chatgpt)
        #expect(!model.isSideAppPanelOpen)

        // Switching to another preset updates the single Side App and persists.
        let claudePreset = SideAppPreset.defaultApps.first { $0.aiProvider == .claude }!
        model.selectSideAppPreset(claudePreset)
        #expect(model.sideApp.displayTitle == "Claude")
        #expect(model.sideApp.url == claudePreset.url)
        #expect(model.configuredSideAppAIProvider == .claude)

        // Invalid custom URL is rejected without overwriting the existing selection.
        let invalidResult = model.configureSideApp(title: "Bad", urlString: "javascript:alert(1)")
        if case .failure(.invalidURL) = invalidResult {
            // expected
        } else {
            Issue.record("Expected invalidURL error")
        }
        #expect(model.sideApp.displayTitle == "Claude")

        // Valid custom URL replaces the single Side App cleanly.
        try model.configureSideApp(title: "Linear", urlString: "linear.app").get()
        #expect(model.sideApp.displayTitle == "Linear")
        #expect(model.sideApp.url.absoluteString == "https://linear.app")
        #expect(model.configuredSideAppAIProvider == nil)

        await model.flushSideAppsPersistence()
        let saved = try await sideAppRepository.load()
        #expect(saved?.count == 1)
        #expect(saved?.first?.title == "Linear")
        #expect(saved?.first?.url.absoluteString == "https://linear.app")
    }

    @Test("Toggles panel open and closed lazily, and evicts engine when closed under pressure")
    func toggleAndEviction() {
        let model = makeModel(isPrivate: true)
        defer { model.closeAllEngines() }

        #expect(model.sideApp.engine == nil)
        model.toggleSideApp()
        #expect(model.isSideAppPanelOpen)
        #expect(model.sideApp.engine != nil)

        model.toggleSideApp()
        #expect(!model.isSideAppPanelOpen)
        model.evictInactiveSideApp()
        #expect(model.sideApp.engine == nil)
    }

    private func makeModel(
        sideAppRepository: (any SideAppRepository)? = nil,
        isPrivate: Bool
    ) -> BrowserWindowModel {
        BrowserWindowModel(
            repository: InMemorySessionRepository(),
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository(),
            sideAppRepository: sideAppRepository,
            isPrivate: isPrivate
        )
    }
}
