import Foundation

public struct SideAppID: Hashable, Codable, Sendable, Identifiable {
    public let rawValue: UUID

    public var id: UUID { rawValue }

    public init(_ rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

/// Popular AI chatbots recognized inside Side Apps for automatic page-context transfer.
public enum SideAppAIProvider: String, Codable, CaseIterable, Sendable, Identifiable {
    case chatgpt
    case gemini
    case claude
    case perplexity
    case deepseek
    case grok
    case mistral
    case copilot

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .chatgpt: "ChatGPT"
        case .gemini: "Gemini"
        case .claude: "Claude"
        case .perplexity: "Perplexity"
        case .deepseek: "DeepSeek"
        case .grok: "Grok"
        case .mistral: "Le Chat"
        case .copilot: "Copilot"
        }
    }

    public var defaultURL: URL {
        switch self {
        case .chatgpt: URL(string: "https://chatgpt.com")!
        case .gemini: URL(string: "https://gemini.google.com/app")!
        case .claude: URL(string: "https://claude.ai/new")!
        case .perplexity: URL(string: "https://www.perplexity.ai")!
        case .deepseek: URL(string: "https://chat.deepseek.com")!
        case .grok: URL(string: "https://grok.com")!
        case .mistral: URL(string: "https://chat.mistral.ai")!
        case .copilot: URL(string: "https://copilot.microsoft.com")!
        }
    }

    public var symbolName: String {
        switch self {
        case .chatgpt: "bubble.left.and.text.bubble.right.fill"
        case .gemini: "sparkles"
        case .claude: "sun.max.fill"
        case .perplexity: "magnifyingglass.circle.fill"
        case .deepseek: "brain.head.profile"
        case .grok: "bolt.circle.fill"
        case .mistral: "wind"
        case .copilot: "paperplane.circle.fill"
        }
    }

    /// Ordered CSS selectors targeting the prompt composer for each provider.
    /// Generic fallbacks are evaluated automatically if none of these match.
    public var primaryComposerSelectors: [String] {
        switch self {
        case .chatgpt:
            [
                "#prompt-textarea",
                "div.ProseMirror[contenteditable='true']",
                "div[contenteditable='true'][data-virtualkeyboard='true']",
                "form textarea"
            ]
        case .gemini:
            [
                "rich-textarea .ql-editor[contenteditable='true']",
                ".ql-editor[contenteditable='true']",
                "rich-textarea div[contenteditable='true']",
                "div[contenteditable='true'][role='textbox']"
            ]
        case .claude:
            [
                "div.ProseMirror[contenteditable='true']",
                "[data-testid='chat-input']",
                "fieldset div[contenteditable='true']",
                "div[contenteditable='true'][role='textbox']"
            ]
        case .perplexity:
            [
                "#ask-input",
                "div[contenteditable='true'][role='textbox']",
                "textarea[placeholder]",
                "textarea"
            ]
        case .deepseek:
            [
                "#chat-input",
                "textarea[id*='chat']",
                "textarea"
            ]
        case .grok:
            [
                "div.ProseMirror[contenteditable='true']",
                "form textarea",
                "textarea",
                "div[contenteditable='true'][role='textbox']"
            ]
        case .mistral:
            [
                "div.ProseMirror[contenteditable='true']",
                "form textarea",
                "textarea",
                "div[contenteditable='true'][role='textbox']"
            ]
        case .copilot:
            [
                "#userInput",
                "textarea[name='searchbox']",
                "textarea",
                "div[contenteditable='true'][role='textbox']"
            ]
        }
    }

    /// Detects a supported AI chatbot provider from a web URL.
    /// Non-web schemes and unrelated auth subdomains return `nil`.
    public static func detect(for url: URL?) -> SideAppAIProvider? {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let rawHost = url.host?.lowercased()
        else { return nil }

        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        if host == "chatgpt.com" || host == "chat.openai.com" {
            return .chatgpt
        }
        if host == "gemini.google.com" {
            return .gemini
        }
        if host == "claude.ai" {
            return .claude
        }
        if host == "perplexity.ai" {
            return .perplexity
        }
        if host == "chat.deepseek.com" {
            return .deepseek
        }
        if host == "grok.com" {
            return .grok
        }
        if host == "chat.mistral.ai" {
            return .mistral
        }
        if host == "copilot.microsoft.com" {
            return .copilot
        }
        return nil
    }
}

public struct SideAppPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let url: URL
    public let symbolName: String
    public let aiProvider: SideAppAIProvider?

    public init(
        id: String,
        title: String,
        url: URL,
        symbolName: String,
        aiProvider: SideAppAIProvider? = nil
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.symbolName = symbolName
        self.aiProvider = aiProvider ?? SideAppAIProvider.detect(for: url)
    }

    /// Built-in Side Apps shown on first launch.
    public static let defaultApps: [SideAppPreset] = [
        SideAppPreset(
            id: "chatgpt",
            title: SideAppAIProvider.chatgpt.displayName,
            url: SideAppAIProvider.chatgpt.defaultURL,
            symbolName: SideAppAIProvider.chatgpt.symbolName,
            aiProvider: .chatgpt
        ),
        SideAppPreset(
            id: "gemini",
            title: SideAppAIProvider.gemini.displayName,
            url: SideAppAIProvider.gemini.defaultURL,
            symbolName: SideAppAIProvider.gemini.symbolName,
            aiProvider: .gemini
        ),
        SideAppPreset(
            id: "claude",
            title: SideAppAIProvider.claude.displayName,
            url: SideAppAIProvider.claude.defaultURL,
            symbolName: SideAppAIProvider.claude.symbolName,
            aiProvider: .claude
        ),
        SideAppPreset(
            id: "perplexity",
            title: SideAppAIProvider.perplexity.displayName,
            url: SideAppAIProvider.perplexity.defaultURL,
            symbolName: SideAppAIProvider.perplexity.symbolName,
            aiProvider: .perplexity
        )
    ]

    /// Full quick-add catalog offered in the Add Side App popover.
    public static let catalog: [SideAppPreset] = defaultApps + [
        SideAppPreset(
            id: "deepseek",
            title: SideAppAIProvider.deepseek.displayName,
            url: SideAppAIProvider.deepseek.defaultURL,
            symbolName: SideAppAIProvider.deepseek.symbolName,
            aiProvider: .deepseek
        ),
        SideAppPreset(
            id: "grok",
            title: SideAppAIProvider.grok.displayName,
            url: SideAppAIProvider.grok.defaultURL,
            symbolName: SideAppAIProvider.grok.symbolName,
            aiProvider: .grok
        ),
        SideAppPreset(
            id: "mistral",
            title: SideAppAIProvider.mistral.displayName,
            url: SideAppAIProvider.mistral.defaultURL,
            symbolName: SideAppAIProvider.mistral.symbolName,
            aiProvider: .mistral
        ),
        SideAppPreset(
            id: "copilot",
            title: SideAppAIProvider.copilot.displayName,
            url: SideAppAIProvider.copilot.defaultURL,
            symbolName: SideAppAIProvider.copilot.symbolName,
            aiProvider: .copilot
        ),
        SideAppPreset(
            id: "telegram",
            title: "Telegram",
            url: URL(string: "https://web.telegram.org")!,
            symbolName: "paperplane.fill"
        ),
        SideAppPreset(
            id: "notion",
            title: "Notion",
            url: URL(string: "https://www.notion.so")!,
            symbolName: "doc.text.fill"
        ),
        SideAppPreset(
            id: "translate",
            title: "Google Translate",
            url: URL(string: "https://translate.google.com")!,
            symbolName: "character.book.closed.fill"
        ),
        SideAppPreset(
            id: "linear",
            title: "Linear",
            url: URL(string: "https://linear.app")!,
            symbolName: "checklist"
        )
    ]
}

public struct SideAppItem: Codable, Equatable, Identifiable, Sendable {
    public let id: SideAppID
    public var title: String
    public var url: URL
    public var faviconURL: URL?
    public var symbolName: String?
    public var position: Int64

    public init(
        id: SideAppID = SideAppID(),
        title: String,
        url: URL,
        faviconURL: URL? = nil,
        symbolName: String? = nil,
        position: Int64
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.faviconURL = faviconURL
        self.symbolName = symbolName
        self.position = position
    }

    public var aiProvider: SideAppAIProvider? {
        SideAppAIProvider.detect(for: url)
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let provider = aiProvider { return provider.displayName }
        return url.host ?? url.absoluteString
    }

    public var fallbackSymbolName: String {
        if let symbolName, !symbolName.isEmpty { return symbolName }
        return aiProvider?.symbolName ?? "app.fill"
    }

    /// Parses and validates a user-entered Side App URL.
    /// Accepts bare domains (prefixing `https://`), `localhost`, IPv4, and explicit `http`/`https` URLs.
    /// Rejects non-web schemes and embedded credentials.
    public static func normalizeURL(_ rawInput: String) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: \.isWhitespace)
        else { return nil }

        let candidate: String
        if trimmed.contains("://") {
            candidate = trimmed
        } else {
            candidate = "https://\(trimmed)"
        }

        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host,
              !host.isEmpty,
              looksLikeValidHost(host),
              let url = components.url
        else { return nil }

        return url
    }

    public static func defaultTitle(for url: URL) -> String {
        if let provider = SideAppAIProvider.detect(for: url) {
            return provider.displayName
        }
        guard let rawHost = url.host else { return url.absoluteString }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        let primaryLabel = host.split(separator: ".").first.map(String.init) ?? host
        guard let first = primaryLabel.first else { return host }
        return first.uppercased() + primaryLabel.dropFirst()
    }

    public static func makeDefaultItem() -> SideAppItem {
        let preset = SideAppPreset.defaultApps[0]
        return SideAppItem(
            id: SideAppID(),
            title: preset.title,
            url: preset.url,
            symbolName: preset.symbolName,
            position: 1024
        )
    }

    public static func makeDefaultItems() -> [SideAppItem] {
        SideAppPreset.defaultApps.enumerated().map { index, preset in
            SideAppItem(
                id: SideAppID(),
                title: preset.title,
                url: preset.url,
                symbolName: preset.symbolName,
                position: Int64(index + 1) * 1024
            )
        }
    }

    private static func looksLikeValidHost(_ rawHost: String) -> Bool {
        let host = rawHost.lowercased()
        if host == "localhost" { return true }
        if host.contains(":") { return true } // IPv6 host extracted by URLComponents
        let ipv4Parts = host.split(separator: ".", omittingEmptySubsequences: false)
        if ipv4Parts.count == 4, ipv4Parts.allSatisfy({ part in
            guard let value = Int(part) else { return false }
            return (0...255).contains(value)
        }) {
            return true
        }
        return host.contains(".")
            && !host.hasPrefix(".")
            && !host.hasSuffix(".")
            && host.unicodeScalars.allSatisfy { scalar in
                CharacterSet.letters.contains(scalar)
                    || CharacterSet.decimalDigits.contains(scalar)
                    || scalar == "-"
                    || scalar == "."
            }
    }
}

public protocol SideAppRepository: Sendable {
    /// Returns `nil` when no custom list has been persisted yet (use defaults).
    func load() async throws -> [SideAppItem]?
    func save(_ apps: [SideAppItem]) async throws
}

public struct SideAppPageContext: Equatable, Sendable {
    public let title: String
    public let url: URL
    public let selectedText: String?
    public let mainText: String?
    public let metaDescription: String?

    public init(
        title: String,
        url: URL,
        selectedText: String? = nil,
        mainText: String? = nil,
        metaDescription: String? = nil
    ) {
        self.title = title
        self.url = url
        self.selectedText = selectedText
        self.mainText = mainText
        self.metaDescription = metaDescription
    }

    public var hasSelection: Bool {
        guard let selectedText else { return false }
        return !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Formats extracted web page context into a clean, bounded prompt block for AI chatbots.
public enum SideAppContextFormatter {
    public static let defaultMaxSelectionLength = 4_000
    public static let defaultMaxMainTextLength = 8_000

    public static func format(
        _ context: SideAppPageContext,
        maxSelectionLength: Int = defaultMaxSelectionLength,
        maxMainTextLength: Int = defaultMaxMainTextLength
    ) -> String {
        let cleanTitle = normalizeInlineText(context.title)
        let titleLine = cleanTitle.isEmpty ? (context.url.host ?? context.url.absoluteString) : cleanTitle

        var sections: [String] = []
        sections.append(
            """
            Page title: \(titleLine)
            URL: \(context.url.absoluteString)
            """
        )

        if let description = context.metaDescription.map(normalizeInlineText),
           !description.isEmpty {
            sections.append("Summary: \(truncate(description, limit: 400))")
        }

        let cleanedSelection = context.selectedText.map(normalizeMultilineText) ?? ""
        if !cleanedSelection.isEmpty {
            sections.append(
                """
                Selected text:
                \(truncate(cleanedSelection, limit: maxSelectionLength))
                """
            )
        }

        let cleanedMainText = context.mainText.map(normalizeMultilineText) ?? ""
        if !cleanedMainText.isEmpty {
            // When the user highlighted a specific passage, keep the surrounding page context
            // more compact so the selection remains the focal point of the prompt.
            let bodyBudget = cleanedSelection.isEmpty
                ? maxMainTextLength
                : min(maxMainTextLength, 3_500)
            if bodyBudget > 0 {
                sections.append(
                    """
                    Page content:
                    \(truncate(cleanedMainText, limit: bodyBudget))
                    """
                )
            }
        }

        return sections.joined(separator: "\n\n") + "\n\n"
    }

    private static func normalizeInlineText(_ value: String) -> String {
        value
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func normalizeMultilineText(_ value: String) -> String {
        let unified = value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [String] = []
        var consecutiveEmpty = 0
        for rawLine in unified.components(separatedBy: "\n") {
            let cleaned = rawLine
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            if cleaned.isEmpty {
                consecutiveEmpty += 1
                if consecutiveEmpty == 1, !lines.isEmpty {
                    lines.append("")
                }
            } else {
                consecutiveEmpty = 0
                lines.append(cleaned)
            }
        }
        while lines.last == "" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n")
    }

    private static func truncate(_ text: String, limit: Int) -> String {
        guard limit > 0, text.count > limit else { return text }
        let cutoffIndex = text.index(text.startIndex, offsetBy: limit)
        let prefix = text[..<cutoffIndex]
        if let lastSpace = prefix.lastIndex(where: \.isWhitespace),
           prefix.distance(from: prefix.startIndex, to: lastSpace) > limit / 2 {
            return String(prefix[..<lastSpace]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return String(prefix).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

public enum SideAppSettings {
    public static let panelWidthDefaultsKey = "BrowserSideAppPanelWidth"
    public static let defaultPanelWidth = 420.0
    public static let panelWidthRange = 320.0...760.0
    public static let resizeHandleWidth: Double = 10.0

    public static let pageContextButtonEnabledDefaultsKey =
        "BrowserSideAppPageContextButtonEnabled"

    public static func clampPanelWidth(_ width: Double) -> Double {
        min(max(width, panelWidthRange.lowerBound), panelWidthRange.upperBound)
    }

    public static func isPageContextButtonEnabled(
        defaults: UserDefaults = .standard
    ) -> Bool {
        guard defaults.object(forKey: pageContextButtonEnabledDefaultsKey) != nil else {
            return true
        }
        return defaults.bool(forKey: pageContextButtonEnabledDefaultsKey)
    }

    public static func setPageContextButtonEnabled(
        _ enabled: Bool,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: pageContextButtonEnabledDefaultsKey)
    }
}
