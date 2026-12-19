import Darwin
import Foundation

public struct OmniboxSuggestion: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case tab(TabID)
        case search(String)
        case page(URL)
        case site(URL)
    }

    public let id: String
    public let title: String
    public let detail: String
    public let kind: Kind

    public init(id: String, title: String, detail: String, kind: Kind) {
        self.id = id
        self.title = title
        self.detail = detail
        self.kind = kind
    }
}

/// Decodes URLs and normalizes searchable text once, rather than on each keystroke.
public struct OmniboxHistoryIndex: Sendable {
    fileprivate struct Record: Sendable {
        let url: URL
        let urlString: String
        let displayTitle: String
        let search: String?
        let searchKey: String
        let textBytes: [UInt8]
    }

    fileprivate let records: [Record]

    public var isEmpty: Bool { records.isEmpty }

    public init(_ history: [BrowsingHistoryEntry] = []) {
        records = history.compactMap { entry in
            let scheme = entry.url.scheme ?? ""
            guard scheme == "https" || scheme == "http"
                    || scheme.lowercased() == "https" || scheme.lowercased() == "http"
            else { return nil }
            let search = OmniboxSuggestions.searchQuery(in: entry.url)
            let urlString = entry.url.absoluteString
            let searchKey = search.map(OmniboxSuggestions.normalized) ?? ""
            let normalizedText = OmniboxSuggestions.normalized(entry.title + " " + urlString)
            return Record(
                url: entry.url,
                urlString: urlString,
                displayTitle: entry.title.isEmpty ? (entry.url.host ?? urlString) : entry.title,
                search: search,
                searchKey: searchKey,
                textBytes: Array(normalizedText.utf8)
            )
        }
    }
}

/// Local suggestions only. No keystrokes or history are sent to a service.
public enum OmniboxSuggestions {
    private struct SearchEndpointSpec: Sendable {
        let host: String
        let path: String
        let queryParameter: String
    }

    private struct NormalizedSite: Sendable {
        let name: String
        let host: String
        let url: URL
        let urlString: String
        let normalizedAliases: [String]
    }

    private static let searchEndpoints: [SearchEndpointSpec] = SearchEngine.allCases.compactMap { engine in
        guard let rawHost = engine.searchEndpoint.host?.lowercased() else { return nil }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        return SearchEndpointSpec(
            host: host,
            path: engine.searchEndpoint.path,
            queryParameter: engine.queryParameter
        )
    }

    private static let normalizedSites: [NormalizedSite] = [
        ("YouTube", "youtube.com", ["youtube", "ютуб", "ютюб"]),
        ("Google", "google.com", ["google", "гугл"]),
        ("Яндекс", "yandex.ru", ["yandex", "яндекс"]),
        ("Wikipedia", "wikipedia.org", ["wikipedia", "википедия"]),
        ("GitHub", "github.com", ["github", "гитхаб"]),
        ("Reddit", "reddit.com", ["reddit", "реддит"]),
        ("Telegram", "web.telegram.org", ["telegram", "телеграм"]),
        ("VK", "vk.com", ["vk", "вк", "вконтакте"]),
        ("Twitch", "twitch.tv", ["twitch", "твич"]),
        ("ChatGPT", "chatgpt.com", ["chatgpt", "чатгпт"]),
        ("Gmail", "mail.google.com", ["gmail", "джимейл"]),
        ("Ozon", "ozon.ru", ["ozon", "озон"]),
        ("Wildberries", "wildberries.ru", ["wildberries", "вайлдберриз"])
    ].map { name, host, aliases in
        let url = URL(string: "https://" + host + "/")!
        return NormalizedSite(
            name: name,
            host: host,
            url: url,
            urlString: url.absoluteString,
            normalizedAliases: aliases.map(normalized)
        )
    }

    public static func make(
        query: String,
        tabs: [OmniboxSuggestion] = [],
        history: [BrowsingHistoryEntry] = [],
        limit: Int = 8
    ) -> [OmniboxSuggestion] {
        make(query: query, tabs: tabs, index: OmniboxHistoryIndex(history), limit: limit)
    }

    public static func make(
        query: String,
        tabs: [OmniboxSuggestion] = [],
        index: OmniboxHistoryIndex,
        limit: Int = 8
    ) -> [OmniboxSuggestion] {
        guard limit > 0 else { return [] }
        let query = normalized(query)
        let wordBytes: [[UInt8]] = query.isEmpty
            ? []
            : query.split(separator: " ").map { Array($0.utf8) }
        var result: [OmniboxSuggestion] = []
        result.reserveCapacity(min(limit, 3))
        for tab in tabs {
            if query.isEmpty || matches(tab.title + " " + tab.detail, wordBytes: wordBytes) {
                result.append(tab)
                if result.count == 3 { break }
            }
        }
        var seenURLs = Set(result.compactMap { suggestion -> String? in
            guard case .tab = suggestion.kind else { return nil }
            return suggestion.detail
        })
        var seenQueries = Set<String>()
        var searches: [OmniboxSuggestion] = []
        var pages: [OmniboxSuggestion] = []
        searches.reserveCapacity(limit)
        pages.reserveCapacity(limit)
        let remainingSlots = max(0, limit - result.count)

        for record in index.records {
            if let search = record.search {
                if searches.count < remainingSlots {
                    let key = record.searchKey
                    if (query.isEmpty || key.hasPrefix(query)), seenQueries.insert(key).inserted {
                        searches.append(OmniboxSuggestion(
                            id: "search:" + key, title: search, detail: "", kind: .search(search)
                        ))
                    }
                }
            } else if pages.count < remainingSlots {
                if query.isEmpty || bytesContainAll(record.textBytes, needles: wordBytes),
                   seenURLs.insert(record.urlString).inserted {
                    pages.append(OmniboxSuggestion(
                        id: "page:" + record.urlString,
                        title: record.displayTitle,
                        detail: record.urlString,
                        kind: .page(record.url)
                    ))
                }
            }
            if searches.count >= 3 && pages.count >= max(0, remainingSlots - 3) {
                break
            }
        }
        // Reserve room for both remembered queries and visited pages.
        result += searches.prefix(3)
        if !query.isEmpty && result.count < limit {
            for site in normalizedSites where site.normalizedAliases.contains(where: { $0.hasPrefix(query) }) {
                guard seenURLs.insert(site.urlString).inserted else { continue }
                result.append(OmniboxSuggestion(
                    id: "site:" + site.host, title: site.name,
                    detail: site.host, kind: .site(site.url)
                ))
                if result.count >= limit { break }
            }
        }
        result += pages
        result += searches.dropFirst(3)
        return Array(result.prefix(limit))
    }

    public static func highlightedID(
        in suggestions: [OmniboxSuggestion], current: String?, offset: Int
    ) -> String? {
        guard !suggestions.isEmpty else { return nil }
        guard let current, let index = suggestions.firstIndex(where: { $0.id == current }) else {
            return offset > 0 ? suggestions.first?.id : suggestions.last?.id
        }
        let count = suggestions.count
        return suggestions[((index + offset) % count + count) % count].id
    }

    public static func searchQuery(in url: URL) -> String? {
        guard let rawHost = url.host?.lowercased() else { return nil }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        let path = url.path
        guard let engine = searchEndpoints.first(where: { $0.host == host && $0.path == path }) else {
            return nil
        }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        // Search pages also use form encoding, where a literal + means a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")
        guard let query = components.queryItems?.first(where: { $0.name == engine.queryParameter })?.value else {
            return nil
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func matches(_ text: String, wordBytes: [[UInt8]]) -> Bool {
        let haystack = Array(normalized(text).utf8)
        return bytesContainAll(haystack, needles: wordBytes)
    }

    @inline(__always)
    private static func bytesContainAll(_ haystack: [UInt8], needles: [[UInt8]]) -> Bool {
        haystack.withUnsafeBytes { h in
            guard let hBase = h.baseAddress else { return needles.isEmpty }
            for needle in needles {
                if needle.isEmpty { continue }
                if needle.count > h.count { return false }
                let found = needle.withUnsafeBytes { n -> Bool in
                    guard let nBase = n.baseAddress else { return true }
                    return memmem(hBase, h.count, nBase, n.count) != nil
                }
                if !found { return false }
            }
            return true
        }
    }

    fileprivate static func normalized(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 128 }) {
            var out: [UInt8] = []
            out.reserveCapacity(text.utf8.count)
            var lastWasSpace = true
            for byte in text.utf8 {
                if byte == 32 || byte == 9 || byte == 10 || byte == 13 || byte == 11 || byte == 12 {
                    if !lastWasSpace {
                        out.append(32)
                        lastWasSpace = true
                    }
                } else {
                    let lower = (byte >= 65 && byte <= 90) ? (byte + 32) : byte
                    out.append(lower)
                    lastWasSpace = false
                }
            }
            if lastWasSpace, !out.isEmpty { out.removeLast() }
            return String(decoding: out, as: UTF8.self)
        }
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
