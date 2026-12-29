import Foundation

public enum PointMCPConnectionState: Equatable, Sendable {
    case disabled
    case connecting
    case connected
    case reconnecting(attempt: Int)
    case offline(reason: String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

public enum PointMCPRelaySettings {
    public static let enabledDefaultsKey = "PointMCPEnabled"
    public static let relayBaseURLDefaultsKey = "PointMCPRelayBaseURL"
    public static let defaultRelayBaseURLString = "https://point-mcp-relay.baculinivan.workers.dev"

    public static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: enabledDefaultsKey)
    }

    public static func setEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledDefaultsKey)
    }

    public static func relayBaseURLString(defaults: UserDefaults = .standard) -> String {
        let stored = defaults.string(forKey: relayBaseURLDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? defaultRelayBaseURLString : stored
    }

    public static func setRelayBaseURLString(
        _ rawValue: String,
        defaults: UserDefaults = .standard
    ) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: relayBaseURLDefaultsKey)
        } else {
            defaults.set(trimmed, forKey: relayBaseURLDefaultsKey)
        }
    }

    /// Validates a relay base URL (`https://...`, or `http://localhost` / `http://127.0.0.1` for dev).
    public static func normalizedBaseURL(from rawInput: String) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(where: \.isWhitespace)
        else { return nil }

        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil,
              components.password == nil
        else { return nil }

        let isLocalDevHost = host == "localhost" || host == "127.0.0.1"
        guard scheme == "https" || (scheme == "http" && isLocalDevHost) else {
            return nil
        }

        components.query = nil
        components.fragment = nil
        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        return components.url
    }

    /// Builds `https://<relay>/m/<secret>` for Remote MCP clients (No Auth capability URL).
    public static func capabilityURL(baseURL: URL, secret: String) -> URL? {
        guard isValidSecret(secret) else { return nil }
        return baseURL
            .appending(path: "m", directoryHint: .isDirectory)
            .appending(path: secret, directoryHint: .notDirectory)
    }

    /// Builds `wss://<relay>/w/<secret>` (or `ws://` for local dev) for Point's WebSocket client.
    public static func webSocketURL(baseURL: URL, secret: String) -> URL? {
        guard isValidSecret(secret),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased()
        else { return nil }

        components.scheme = scheme == "http" ? "ws" : "wss"
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = "\(basePath)/w/\(secret)"
        return components.url
    }

    public static func isValidSecret(_ secret: String) -> Bool {
        guard (32...128).contains(secret.count) else { return false }
        return secret.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_"
        }
    }

    /// Returns a masked preview like `https://relay.dev/m/abcd••••wxyz` for safe display in Settings.
    public static func maskedCapabilityURL(_ url: URL) -> String {
        let secret = url.lastPathComponent
        guard secret.count > 10 else { return url.absoluteString }
        let prefix = secret.prefix(4)
        let suffix = secret.suffix(4)
        let base = url.deletingLastPathComponent().absoluteString
        return "\(base)\(prefix)••••\(suffix)"
    }
}

/// Remote MCP connector integration metadata for mainstream AI web apps.
public struct PointMCPProviderDescriptor: Equatable, Sendable {
    public let provider: SideAppAIProvider
    public let connectorSettingsURL: URL
    public let connectorName: String
    public let setupHintKey: String
    public let hasCaveatNote: Bool

    public static func descriptor(for provider: SideAppAIProvider) -> PointMCPProviderDescriptor? {
        switch provider {
        case .claude:
            PointMCPProviderDescriptor(
                provider: .claude,
                connectorSettingsURL: URL(string: "https://claude.ai/settings/connectors")!,
                connectorName: "Point",
                setupHintKey: "mcp_hint_claude",
                hasCaveatNote: false
            )
        case .chatgpt:
            PointMCPProviderDescriptor(
                provider: .chatgpt,
                connectorSettingsURL: URL(string: "https://chatgpt.com/#settings/Apps")!,
                connectorName: "Point",
                setupHintKey: "mcp_hint_chatgpt",
                hasCaveatNote: false
            )
        case .perplexity:
            PointMCPProviderDescriptor(
                provider: .perplexity,
                connectorSettingsURL: URL(string: "https://www.perplexity.ai/")!,
                connectorName: "Point",
                setupHintKey: "mcp_hint_perplexity",
                hasCaveatNote: false
            )
        case .mistral:
            PointMCPProviderDescriptor(
                provider: .mistral,
                connectorSettingsURL: URL(string: "https://chat.mistral.ai/")!,
                connectorName: "Point",
                setupHintKey: "mcp_hint_mistral",
                hasCaveatNote: false
            )
        case .gemini:
            PointMCPProviderDescriptor(
                provider: .gemini,
                connectorSettingsURL: URL(string: "https://gemini.google.com/customize/connectors")!,
                connectorName: "Point",
                setupHintKey: "mcp_hint_gemini",
                hasCaveatNote: true
            )
        case .deepseek, .grok, .copilot:
            nil
        }
    }
}

public enum PointMCPToolName: String, CaseIterable, Sendable {
    // Read tools
    case listSpaces = "list_spaces"
    case listFolders = "list_folders"
    case listTabs = "list_tabs"
    case getActiveTab = "get_active_tab"
    case readTabContent = "read_tab_content"
    // Action tools
    case openTab = "open_tab"
    case closeTab = "close_tab"
    case activateTab = "activate_tab"
    case createFolder = "create_folder"
    case renameFolder = "rename_folder"
    case moveTabsToFolder = "move_tabs_to_folder"
    case moveTabsToSpace = "move_tabs_to_space"
}

public enum PointMCPProtocol {
    public static let protocolVersion = "2025-03-26"
    public static let supportedProtocolVersions: Set<String> = [
        "2025-03-26",
        "2024-11-05"
    ]
    public static let serverName = "point-browser"
    public static let serverVersion = "0.5.0"

    /// Sent in MCP `initialize.result.instructions` so AI agents know when to query the user's live browser context.
    public static let serverInstructions = """
    Point provides access to the user's current browsing context. \
    When the user refers to "this page", "this website", "this font", "this article", "this tab", \
    or another unspecified object they may be viewing, use get_active_tab (and read_tab_content \
    when you need the page text or highlighted selection) to resolve the reference before asking for clarification. \
    You can also inspect open tabs, folders, and Spaces, or open, close, activate, and organize tabs on request.
    """

    /// Validates that a URL passed to `open_tab` uses a safe web scheme (`http`/`https`) without credentials.
    public static func validatedWebURL(from rawString: String) -> URL? {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.user == nil,
              components.password == nil,
              let host = components.host,
              !host.isEmpty,
              let url = components.url
        else { return nil }
        return url
    }

    public static var toolDefinitions: [[String: Any]] {
        [
            tool(
                name: .listSpaces,
                description: "List all tab Spaces in the active Point browser window, including which Space is currently selected."
            ),
            tool(
                name: .listFolders,
                description: "List tab folders in the active Point browser window. Optionally filter by space_id.",
                properties: [
                    "space_id": prop("string", "Optional Space UUID to filter folders.")
                ]
            ),
            tool(
                name: .listTabs,
                description: "List open tabs in the active Point browser window. Optionally filter by space_id or folder_id.",
                properties: [
                    "space_id": prop("string", "Optional Space UUID to filter tabs."),
                    "folder_id": prop("string", "Optional Folder UUID to filter tabs.")
                ]
            ),
            tool(
                name: .getActiveTab,
                description: "Get the currently active tab (id, title, url, space_id, folder_id) in Point. Call this first whenever the user refers to \"this page\", \"this website\", \"this article\", \"this font\", or another unspecified item they may currently be viewing, before asking for clarification."
            ),
            tool(
                name: .readTabContent,
                description: "Read the cleaned page text, meta description, and highlighted text selection of a tab (defaults to the active tab if tab_id is omitted). Use this after or alongside get_active_tab when answering questions about what the user is currently viewing.",
                properties: [
                    "tab_id": prop("string", "Optional Tab UUID. Defaults to the active tab."),
                    "max_chars": prop("integer", "Maximum number of characters to return (default 12000, max 40000).")
                ]
            ),
            tool(
                name: .openTab,
                description: "Open a new http/https URL in a tab in Point.",
                properties: [
                    "url": prop("string", "The http or https URL to open."),
                    "background": prop("boolean", "If true, open without switching focus to the new tab (default false).")
                ],
                required: ["url"]
            ),
            tool(
                name: .closeTab,
                description: "Close an open tab by its tab_id.",
                properties: [
                    "tab_id": prop("string", "UUID of the tab to close.")
                ],
                required: ["tab_id"]
            ),
            tool(
                name: .activateTab,
                description: "Focus and switch to an existing tab (switching its Space automatically if needed).",
                properties: [
                    "tab_id": prop("string", "UUID of the tab to activate.")
                ],
                required: ["tab_id"]
            ),
            tool(
                name: .createFolder,
                description: "Create a new tab folder in the current Space (or inside a parent folder), optionally moving tabs into it.",
                properties: [
                    "name": prop("string", "Folder name."),
                    "parent_folder_id": prop("string", "Optional parent folder UUID."),
                    "tab_ids": [
                        "type": "array",
                        "items": ["type": "string"],
                        "description": "Optional array of tab UUIDs to place in the new folder."
                    ]
                ],
                required: ["name"]
            ),
            tool(
                name: .renameFolder,
                description: "Rename an existing tab folder.",
                properties: [
                    "folder_id": prop("string", "UUID of the folder to rename."),
                    "name": prop("string", "New folder name.")
                ],
                required: ["folder_id", "name"]
            ),
            tool(
                name: .moveTabsToFolder,
                description: "Move one or more tabs into a folder, or pass folder_id = null to move them to the top level.",
                properties: [
                    "tab_ids": [
                        "type": "array",
                        "items": ["type": "string"],
                        "description": "Array of tab UUIDs to move."
                    ],
                    "folder_id": prop("string", "Destination folder UUID, or omit/null for top level.")
                ],
                required: ["tab_ids"]
            ),
            tool(
                name: .moveTabsToSpace,
                description: "Move one or more tabs into another Space.",
                properties: [
                    "tab_ids": [
                        "type": "array",
                        "items": ["type": "string"],
                        "description": "Array of tab UUIDs to move."
                    ],
                    "space_id": prop("string", "Destination Space UUID.")
                ],
                required: ["tab_ids", "space_id"]
            )
        ]
    }

    private static func tool(
        name: PointMCPToolName,
        description: String,
        properties: [String: Any] = [:],
        required: [String] = []
    ) -> [String: Any] {
        var schema: [String: Any] = [
            "type": "object",
            "properties": properties
        ]
        if !required.isEmpty {
            schema["required"] = required
        }
        return [
            "name": name.rawValue,
            "description": description,
            "inputSchema": schema
        ]
    }

    private static func prop(_ type: String, _ description: String) -> [String: Any] {
        ["type": type, "description": description]
    }
}
