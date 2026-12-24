import AppKit
import BrowserCore
import BrowserPersistence
import Foundation
import Testing
@testable import BrowserUI

@Suite("Side Apps window model")
@MainActor
struct SideAppsWindowModelTests {
    @Test("Restores defaults when empty, supports add/edit/reorder/remove, and persists changes")
    func crudAndPersistence() async throws {
        let sideAppRepository = InMemorySideAppRepository(persistsWithinLifetime: true)
        let model = makeModel(sideAppRepository: sideAppRepository, isPrivate: false)
        defer { model.closeAllEngines() }

        await model.restoreSideApps()
        #expect(model.sortedSideApps.map(\.displayTitle) == ["ChatGPT", "Gemini", "Claude", "Perplexity"])

        // Adding a custom app opens it and persists.
        let added = try model.addSideApp(title: "Linear", urlString: "linear.app", openImmediately: true).get()
        #expect(model.activeSideAppID == added.id)
        #expect(added.url.absoluteString == "https://linear.app")
        #expect(added.activeAIProvider == nil)

        // Invalid URL is rejected cleanly.
        let invalidResult = model.addSideApp(title: "Bad", urlString: "javascript:alert(1)")
        if case .failure(.invalidURL) = invalidResult {
            // expected
        } else {
            Issue.record("Expected invalidURL error")
        }

        // Updating URL to a supported AI chatbot updates provider detection.
        _ = try model.updateSideApp(added.id, title: "DeepSeek", urlString: "https://chat.deepseek.com").get()
        #expect(model.activeSideAppAIProvider == .deepseek)

        // Reordering moves the item left.
        let beforeIndex = model.sortedSideApps.firstIndex { $0.id == added.id }!
        model.moveSideApp(added.id, by: -1)
        let afterIndex = model.sortedSideApps.firstIndex { $0.id == added.id }!
        #expect(afterIndex == beforeIndex - 1)

        // Preset deduplication reuses existing ChatGPT entry instead of duplicating.
        let countBeforePreset = model.sideApps.count
        _ = model.addSideAppPreset(SideAppPreset.defaultApps[0], openImmediately: false)
        #expect(model.sideApps.count == countBeforePreset)

        await model.flushSideAppsPersistence()
        let saved = try await sideAppRepository.load()
        #expect(saved?.count == 5)
        #expect(saved?.contains(where: { $0.title == "DeepSeek" }) == true)

        // Removing the active Side App closes the panel and cleans up engine.
        model.removeSideApp(added.id)
        #expect(model.activeSideAppID == nil)
        #expect(!model.isSideAppPanelOpen)
    }

    @Test("Toggles panel open/closed, remembers last opened Side App, and caps live background engines")
    func toggleAndMemoryEviction() {
        let model = makeModel(isPrivate: true)
        defer { model.closeAllEngines() }

        let apps = model.sortedSideApps
        #expect(apps.count == 4)

        // Opening 4 Side Apps in sequence keeps at most 3 live engines (evicting the oldest inactive one).
        for app in apps {
            model.openSideApp(app.id)
        }
        let liveCount = model.sideApps.filter { $0.engine != nil }.count
        #expect(liveCount <= 3)
        #expect(model.activeSideAppID == apps[3].id)

        // Toggle closes the active app and remembers it for reopen.
        model.toggleLastSideApp()
        #expect(!model.isSideAppPanelOpen)
        model.toggleLastSideApp()
        #expect(model.activeSideAppID == apps[3].id)
    }

    @Test("Clipboard fallback copies formatted context when Side App has no editable composer")
    func clipboardFallbackOnMissingComposer() async {
        let model = makeModel(isPrivate: true)
        defer { model.closeAllEngines() }

        model.navigate(to: URL(string: "https://example.com/article")!)
        let chatGPT = model.sortedSideApps.first { $0.configuredAIProvider == .chatgpt }!
        model.openSideApp(chatGPT.id)

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let context = SideAppPageContext(
            title: "Test Article",
            url: URL(string: "https://example.com/article")!,
            selectedText: "Key quote",
            mainText: "Full article body."
        )
        await model.sendCurrentPageContextToActiveSideApp(
            preextractedContext: context,
            pasteboard: pasteboard
        )

        let copied = pasteboard.string(forType: .string) ?? ""
        #expect(copied.contains("Page title: Test Article"))
        #expect(copied.contains("URL: https://example.com/article"))
        #expect(copied.contains("Key quote"))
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
