import BrowserCore
import Foundation
import Testing

@Suite("Side Apps core logic")
struct SideAppsCoreTests {
    @Test("Detects popular AI chatbot providers and ignores non-chat or auth hosts")
    func detectsSupportedAIProviders() {
        #expect(SideAppAIProvider.detect(for: URL(string: "https://chatgpt.com/c/123")) == .chatgpt)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://chat.openai.com")) == .chatgpt)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://gemini.google.com/app")) == .gemini)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://claude.ai/new")) == .claude)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://www.perplexity.ai/search")) == .perplexity)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://perplexity.ai")) == .perplexity)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://chat.deepseek.com")) == .deepseek)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://grok.com")) == .grok)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://chat.mistral.ai/chat")) == .mistral)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://copilot.microsoft.com")) == .copilot)

        // Auth subdomains, generic sites, and non-web schemes must not trigger AI mode.
        #expect(SideAppAIProvider.detect(for: URL(string: "https://accounts.google.com/signin")) == nil)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://auth.openai.com")) == nil)
        #expect(SideAppAIProvider.detect(for: URL(string: "https://www.notion.so")) == nil)
        #expect(SideAppAIProvider.detect(for: URL(string: "file:///tmp/chatgpt.com")) == nil)
        #expect(SideAppAIProvider.detect(for: nil) == nil)
    }

    @Test("Normalizes valid Side App URLs and rejects unsafe inputs")
    func normalizesURLs() {
        #expect(SideAppItem.normalizeURL("chatgpt.com")?.absoluteString == "https://chatgpt.com")
        #expect(SideAppItem.normalizeURL("https://claude.ai/new")?.absoluteString == "https://claude.ai/new")
        #expect(SideAppItem.normalizeURL("http://localhost:3000/app")?.absoluteString == "http://localhost:3000/app")
        #expect(SideAppItem.normalizeURL("127.0.0.1:8080")?.absoluteString == "https://127.0.0.1:8080")

        #expect(SideAppItem.normalizeURL("") == nil)
        #expect(SideAppItem.normalizeURL("   ") == nil)
        #expect(SideAppItem.normalizeURL("not a url") == nil)
        #expect(SideAppItem.normalizeURL("javascript:alert(1)") == nil)
        #expect(SideAppItem.normalizeURL("file:///etc/passwd") == nil)
        #expect(SideAppItem.normalizeURL("https://user:pass@example.com") == nil)
    }

    @Test("Formats page context cleanly with selection, content, and bounded truncation")
    func formatsPageContext() {
        let context = SideAppPageContext(
            title: "  Point   Browser  ",
            url: URL(string: "https://example.com/article")!,
            selectedText: "Important   highlighted   passage",
            mainText: "First paragraph.\n\n\n\nSecond   paragraph with extra text.",
            metaDescription: "Short summary."
        )
        let formatted = SideAppContextFormatter.format(
            context,
            maxSelectionLength: 100,
            maxMainTextLength: 200
        )

        #expect(formatted.contains("Page title: Point Browser"))
        #expect(formatted.contains("URL: https://example.com/article"))
        #expect(formatted.contains("Summary: Short summary."))
        #expect(formatted.contains("Selected text:\nImportant highlighted passage"))
        #expect(formatted.contains("Page content:\nFirst paragraph.\n\nSecond paragraph with extra text."))

        let longBody = String(repeating: "word ", count: 200)
        let truncated = SideAppContextFormatter.format(
            SideAppPageContext(
                title: "Long",
                url: URL(string: "https://example.com")!,
                mainText: longBody
            ),
            maxMainTextLength: 60
        )
        #expect(truncated.contains("…"))
    }

    @Test("Settings clamp panel width and default context button to enabled")
    func settingsBehavior() {
        #expect(SideAppSettings.clampPanelWidth(100) == SideAppSettings.panelWidthRange.lowerBound)
        #expect(SideAppSettings.clampPanelWidth(2000) == SideAppSettings.panelWidthRange.upperBound)
        #expect(SideAppSettings.clampPanelWidth(450) == 450)

        let suiteName = "SideAppSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(SideAppSettings.isPageContextButtonEnabled(defaults: defaults))
        SideAppSettings.setPageContextButtonEnabled(false, defaults: defaults)
        #expect(!SideAppSettings.isPageContextButtonEnabled(defaults: defaults))
    }
}
