import AppKit
import BrowserCore
import BrowserEngine
import Foundation
import Observation

public enum SideAppValidationError: Error, Equatable, Sendable {
    case invalidURL

    public var localizedMessage: String {
        switch self {
        case .invalidURL:
            BrowserLocalization.string("side_apps_invalid_url")
        }
    }
}

@MainActor
@Observable
public final class BrowserSideApp: Identifiable {
    public nonisolated let id: SideAppID
    public var title: String
    public var url: URL
    public var faviconURL: URL?
    public var symbolName: String?
    public var position: Int64

    public var currentURL: URL?
    public var currentTitle: String?
    public var isLoading = false
    public var progress: Double = 0
    public var canGoBack = false
    public var canGoForward = false
    public var engine: WebEngineSession?
    public var favicon: NSImage?

    @ObservationIgnored var interactionState: Any?
    @ObservationIgnored var hasLoadedInitialURL = false
    @ObservationIgnored var lastUsedAt = Date.distantPast
    @ObservationIgnored var faviconTask: Task<Void, Never>?

    public init(item: SideAppItem) {
        self.id = item.id
        self.title = item.title
        self.url = item.url
        self.faviconURL = item.faviconURL
        self.symbolName = item.symbolName
        self.position = item.position
    }

    public var snapshot: SideAppItem {
        SideAppItem(
            id: id,
            title: title,
            url: url,
            faviconURL: faviconURL,
            symbolName: symbolName,
            position: position
        )
    }

    public var effectiveURL: URL {
        currentURL ?? url
    }

    /// Detects the AI provider based on the live URL (so auth pages don't trigger false positives,
    /// while navigating to a supported AI chatbot inside any Side App works automatically).
    public var activeAIProvider: SideAppAIProvider? {
        SideAppAIProvider.detect(for: effectiveURL)
    }

    public var configuredAIProvider: SideAppAIProvider? {
        SideAppAIProvider.detect(for: url)
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let provider = activeAIProvider ?? configuredAIProvider {
            return provider.displayName
        }
        return url.host ?? url.absoluteString
    }

    public var fallbackSymbolName: String {
        if let symbolName, !symbolName.isEmpty { return symbolName }
        return (activeAIProvider ?? configuredAIProvider)?.symbolName ?? "app.fill"
    }
}
