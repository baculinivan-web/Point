import AppKit
import BrowserCore
import BrowserEngine
import Foundation
import Observation
import OSLog

/// Handles MCP Streamable HTTP JSON-RPC 2.0 requests against an active standard `BrowserWindowModel`.
@MainActor
public final class PointMCPServer {
    /// Incremented whenever a remote AI client completes an MCP `initialize`, `notifications/initialized`, or `tools/list` request.
    public private(set) var handshakeCount: Int = 0
    private static let logger = Logger(subsystem: "Browser", category: "mcp")

    public init() {}

    public func handleJSONRPC(
        _ rawBody: String,
        windowProvider: @MainActor () -> BrowserWindowModel?
    ) async -> PointMCPRelayReply {
        guard let data = rawBody.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return errorReply(id: nil, code: -32700, message: "Parse error: invalid JSON")
        }

        guard let method = object["method"] as? String else {
            return errorReply(id: object["id"], code: -32600, message: "Invalid Request: missing method")
        }

        let requestID = object["id"]
        let params = object["params"] as? [String: Any] ?? [:]

        // JSON-RPC notifications have no `id` and expect 202 Accepted with empty body.
        if requestID == nil {
            if method == "notifications/initialized" {
                handshakeCount += 1
                return PointMCPRelayReply(status: 202, contentType: nil, body: "")
            }
            if method == "notifications/cancelled" {
                return PointMCPRelayReply(status: 202, contentType: nil, body: "")
            }
            return PointMCPRelayReply(status: 202, contentType: nil, body: "")
        }

        switch method {
        case "initialize":
            handshakeCount += 1
            let requestedVersion = params["protocolVersion"] as? String
            let negotiatedVersion = requestedVersion.flatMap {
                PointMCPProtocol.supportedProtocolVersions.contains($0) ? $0 : nil
            } ?? PointMCPProtocol.protocolVersion
            let result: [String: Any] = [
                "protocolVersion": negotiatedVersion,
                "capabilities": [
                    "tools": ["listChanged": false]
                ],
                "serverInfo": [
                    "name": PointMCPProtocol.serverName,
                    "version": PointMCPProtocol.serverVersion
                ],
                "instructions": PointMCPProtocol.serverInstructions
            ]
            return successReply(id: requestID, result: result)

        case "ping":
            return successReply(id: requestID, result: [:])

        case "tools/list":
            handshakeCount += 1
            return successReply(
                id: requestID,
                result: ["tools": PointMCPProtocol.toolDefinitions]
            )

        case "tools/call":
            guard let rawName = params["name"] as? String,
                  let toolName = PointMCPToolName(rawValue: rawName)
            else {
                return errorReply(id: requestID, code: -32602, message: "Unknown MCP tool")
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let argKeys = arguments.keys.sorted().joined(separator: ",")
            Self.logger.notice("tools/call name=\(rawName, privacy: .public) argKeys=[\(argKeys, privacy: .public)]")
            guard let model = windowProvider(), !model.isPrivate else {
                Self.logger.error("tools/call rejected: no active standard window name=\(rawName, privacy: .public)")
                return toolErrorReply(id: requestID, message: "No active standard Point browser window is available.")
            }
            let reply = await executeTool(toolName, arguments: arguments, id: requestID, in: model)
            Self.logger.notice("tools/call reply name=\(rawName, privacy: .public) status=\(reply.status, privacy: .public) bodyBytes=\(reply.body.utf8.count, privacy: .public) isEmptyObj=\(reply.body == "{}", privacy: .public)")
            return reply

        default:
            return errorReply(id: requestID, code: -32601, message: "Method not found: \(method)")
        }
    }

    private func executeTool(
        _ tool: PointMCPToolName,
        arguments: [String: Any],
        id: Any?,
        in model: BrowserWindowModel
    ) async -> PointMCPRelayReply {
        switch tool {
        case .listSpaces:
            let items: [[String: Any]] = model.sortedSpaces.map { space in
                [
                    "id": space.id.rawValue.uuidString,
                    "name": space.name,
                    "is_selected": space.id == model.selectedSpaceID,
                    "is_bookmarks": space.id == .bookmarks
                ]
            }
            return toolJSONReply(id: id, payload: [
                "selected_space_id": model.selectedSpaceID.rawValue.uuidString,
                "spaces": items
            ])

        case .listFolders:
            let spaceFilter = parseSpaceID(arguments["space_id"])
            let filtered = model.folders
                .filter { !$0.isSplit && (spaceFilter == nil || $0.spaceID == spaceFilter) }
                .sorted { $0.position < $1.position }
            let items: [[String: Any]] = filtered.map { folder in
                var entry: [String: Any] = [
                    "id": folder.id.rawValue.uuidString,
                    "name": folder.name,
                    "space_id": folder.spaceID.rawValue.uuidString,
                    "is_expanded": folder.isExpanded,
                    "tab_count": model.tabCount(in: folder.id)
                ]
                if let parentID = folder.parentID {
                    entry["parent_folder_id"] = parentID.rawValue.uuidString
                }
                return entry
            }
            return toolJSONReply(id: id, payload: ["folders": items])

        case .listTabs:
            let spaceFilter = parseSpaceID(arguments["space_id"])
            let folderFilter = parseFolderID(arguments["folder_id"])
            let filtered = model.tabs
                .filter { tab in
                    guard !tab.isSettings else { return false }
                    if let spaceFilter, tab.spaceID != spaceFilter { return false }
                    if let folderFilter, tab.folderID != folderFilter { return false }
                    return true
                }
                .sorted { $0.position < $1.position }
            return toolJSONReply(id: id, payload: [
                "active_tab_id": model.selectedTabID?.rawValue.uuidString as Any,
                "tabs": filtered.map { serializeTab($0, isActive: $0.id == model.selectedTabID) }
            ])

        case .getActiveTab:
            guard let tab = model.activeTab, !tab.isSettings else {
                return toolJSONReply(id: id, payload: ["active_tab": NSNull()])
            }
            return toolJSONReply(id: id, payload: [
                "active_tab": serializeTab(tab, isActive: true)
            ])

        case .readTabContent:
            let targetTab: BrowserTab?
            if let tabID = parseTabID(arguments["tab_id"]) {
                targetTab = model.tabs.first { $0.id == tabID && !$0.isSettings }
            } else {
                targetTab = model.activeTab.flatMap { $0.isSettings ? nil : $0 }
            }
            guard let targetTab else {
                Self.logger.error("read_tab_content tab not found")
                return toolErrorReply(id: id, message: "Tab not found.")
            }
            let maxChars = min(max((arguments["max_chars"] as? Int) ?? 12_000, 256), 40_000)
            guard let engine = targetTab.engine else {
                Self.logger.notice("read_tab_content unloaded tabID=\(targetTab.id.rawValue.uuidString, privacy: .public) urlHost=\(targetTab.url?.host ?? "", privacy: .public)")
                return toolJSONReply(id: id, payload: [
                    "tab_id": targetTab.id.rawValue.uuidString,
                    "title": targetTab.displayTitle,
                    "url": targetTab.url?.absoluteString ?? "",
                    "status": "unloaded",
                    "page_text": ""
                ])
            }
            let context = await engine.extractReadablePageContent(maxLength: maxChars)
            Self.logger.notice("read_tab_content extracted tabID=\(targetTab.id.rawValue.uuidString, privacy: .public) hasContext=\(context != nil, privacy: .public) urlHost=\(context?.url.host ?? targetTab.url?.host ?? "", privacy: .public) titleLen=\(context?.title.count ?? 0, privacy: .public) mainLen=\(context?.mainText?.count ?? 0, privacy: .public) selLen=\(context?.selectedText?.count ?? 0, privacy: .public) metaLen=\(context?.metaDescription?.count ?? 0, privacy: .public) maxChars=\(maxChars, privacy: .public)")
            return toolJSONReply(id: id, payload: [
                "tab_id": targetTab.id.rawValue.uuidString,
                "title": context?.title ?? targetTab.displayTitle,
                "url": context?.url.absoluteString ?? targetTab.url?.absoluteString ?? "",
                "selected_text": context?.selectedText ?? "",
                "meta_description": context?.metaDescription ?? "",
                "page_text": context?.mainText ?? ""
            ])

        default:
            return await executeActionTool(tool, arguments: arguments, id: id, in: model)
        }
    }

    private func executeActionTool(
        _ tool: PointMCPToolName,
        arguments: [String: Any],
        id: Any?,
        in model: BrowserWindowModel
    ) async -> PointMCPRelayReply {
        switch tool {
        case .openTab:
            guard let rawURL = arguments["url"] as? String,
                  let url = PointMCPProtocol.validatedWebURL(from: rawURL)
            else {
                return toolErrorReply(id: id, message: "Invalid URL. Only http and https URLs without credentials are allowed.")
            }
            let background = (arguments["background"] as? Bool) ?? false
            let tab = model.openTab(url: url, inBackground: background)
            return toolJSONReply(id: id, payload: [
                "opened": true,
                "tab": serializeTab(tab, isActive: tab.id == model.selectedTabID)
            ])

        case .closeTab:
            guard let tabID = parseTabID(arguments["tab_id"]),
                  model.tabs.contains(where: { $0.id == tabID && !$0.isSettings })
            else {
                return toolErrorReply(id: id, message: "Tab not found.")
            }
            model.closeTab(tabID)
            return toolJSONReply(id: id, payload: [
                "closed": true,
                "tab_id": tabID.rawValue.uuidString
            ])

        case .activateTab:
            guard let tabID = parseTabID(arguments["tab_id"]),
                  let tab = model.tabs.first(where: { $0.id == tabID && !$0.isSettings })
            else {
                return toolErrorReply(id: id, message: "Tab not found.")
            }
            if tab.spaceID != model.selectedSpaceID {
                model.selectSpace(tab.spaceID)
            }
            model.selectTab(tab.id)
            return toolJSONReply(id: id, payload: [
                "activated": true,
                "tab": serializeTab(tab, isActive: true)
            ])

        case .createFolder:
            let name = (arguments["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else {
                return toolErrorReply(id: id, message: "Folder name cannot be empty.")
            }
            let parentID = parseFolderID(arguments["parent_folder_id"])
            let tabIDs = parseTabIDSet(arguments["tab_ids"]).filter { tabID in
                model.tabs.contains { $0.id == tabID && !$0.isSettings }
            }
            let folderID = model.createFolder(
                inside: parentID,
                containing: tabIDs
            )
            model.renameFolder(folderID, to: name)
            return toolJSONReply(id: id, payload: [
                "created": true,
                "folder_id": folderID.rawValue.uuidString,
                "name": name
            ])

        case .renameFolder:
            guard let folderID = parseFolderID(arguments["folder_id"]),
                  model.folders.contains(where: { $0.id == folderID && !$0.isSplit })
            else {
                return toolErrorReply(id: id, message: "Folder not found.")
            }
            let name = (arguments["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else {
                return toolErrorReply(id: id, message: "Folder name cannot be empty.")
            }
            model.renameFolder(folderID, to: name)
            return toolJSONReply(id: id, payload: [
                "renamed": true,
                "folder_id": folderID.rawValue.uuidString,
                "name": name
            ])

        case .moveTabsToFolder:
            let tabIDs = parseTabIDSet(arguments["tab_ids"]).filter { tabID in
                model.tabs.contains { $0.id == tabID && !$0.isSettings }
            }
            guard !tabIDs.isEmpty else {
                return toolErrorReply(id: id, message: "No valid tab_ids provided.")
            }
            let folderID = parseFolderID(arguments["folder_id"])
            if let folderID, !model.folders.contains(where: { $0.id == folderID && !$0.isSplit }) {
                return toolErrorReply(id: id, message: "Destination folder not found.")
            }
            model.moveTabs(tabIDs, to: folderID)
            return toolJSONReply(id: id, payload: [
                "moved": tabIDs.count,
                "folder_id": folderID?.rawValue.uuidString as Any
            ])

        case .moveTabsToSpace:
            let tabIDs = parseTabIDSet(arguments["tab_ids"]).filter { tabID in
                model.tabs.contains { $0.id == tabID && !$0.isSettings }
            }
            guard !tabIDs.isEmpty else {
                return toolErrorReply(id: id, message: "No valid tab_ids provided.")
            }
            guard let spaceID = parseSpaceID(arguments["space_id"]),
                  model.spaces.contains(where: { $0.id == spaceID })
            else {
                return toolErrorReply(id: id, message: "Destination Space not found.")
            }
            for tabID in tabIDs {
                model.moveTab(tabID, toSpace: spaceID)
            }
            return toolJSONReply(id: id, payload: [
                "moved": tabIDs.count,
                "space_id": spaceID.rawValue.uuidString
            ])

        default:
            return errorReply(id: id, code: -32601, message: "Unhandled tool")
        }
    }

    private func serializeTab(_ tab: BrowserTab, isActive: Bool) -> [String: Any] {
        var entry: [String: Any] = [
            "id": tab.id.rawValue.uuidString,
            "title": tab.displayTitle,
            "url": tab.url?.absoluteString ?? "",
            "space_id": tab.spaceID.rawValue.uuidString,
            "is_pinned": tab.isPinned,
            "is_active": isActive,
            "is_loaded": tab.engine != nil
        ]
        if let folderID = tab.folderID {
            entry["folder_id"] = folderID.rawValue.uuidString
        }
        return entry
    }

    private func parseTabID(_ raw: Any?) -> TabID? {
        (raw as? String).flatMap(UUID.init(uuidString:)).map(TabID.init)
    }

    private func parseFolderID(_ raw: Any?) -> TabFolderID? {
        (raw as? String).flatMap(UUID.init(uuidString:)).map(TabFolderID.init)
    }

    private func parseSpaceID(_ raw: Any?) -> TabSpaceID? {
        (raw as? String).flatMap(UUID.init(uuidString:)).map(TabSpaceID.init)
    }

    private func parseTabIDSet(_ raw: Any?) -> Set<TabID> {
        guard let array = raw as? [String] else { return [] }
        return Set(array.compactMap(UUID.init(uuidString:)).map(TabID.init))
    }

    private func toolJSONReply(id: Any?, payload: [String: Any]) -> PointMCPRelayReply {
        guard let prettyText = serializeJSON(payload) else {
            Self.logger.error("toolJSONReply serializeJSON returned nil keys=\(payload.keys.sorted().joined(separator: ","), privacy: .public)")
            return toolErrorReply(id: id, message: "Failed to serialize tool response payload.")
        }
        Self.logger.notice("toolJSONReply ok textBytes=\(prettyText.utf8.count, privacy: .public)")
        return successReply(id: id, result: [
            "content": [
                ["type": "text", "text": prettyText]
            ],
            "isError": false
        ])
    }

    private func toolErrorReply(id: Any?, message: String) -> PointMCPRelayReply {
        successReply(id: id, result: [
            "content": [
                ["type": "text", "text": message]
            ],
            "isError": true
        ])
    }

    private func successReply(id: Any?, result: [String: Any]) -> PointMCPRelayReply {
        let body = serializeJSON([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "result": result
        ]) ?? "{}"
        return PointMCPRelayReply(status: 200, contentType: "application/json", body: body)
    }

    private func errorReply(id: Any?, code: Int, message: String) -> PointMCPRelayReply {
        let body = serializeJSON([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": ["code": code, "message": message]
        ]) ?? "{}"
        return PointMCPRelayReply(status: 200, contentType: "application/json", body: body)
    }

    private func serializeJSON(_ object: [String: Any]) -> String? {
        guard let sanitized = Self.sanitizeJSONValue(object) as? [String: Any] else {
            Self.logger.error("serializeJSON sanitizeJSONValue returned non-dict")
            return nil
        }
        guard JSONSerialization.isValidJSONObject(sanitized) else {
            Self.logger.error("serializeJSON isValidJSONObject=false keys=\(sanitized.keys.sorted().joined(separator: ","), privacy: .public)")
            return nil
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: sanitized, options: [.sortedKeys])
            guard let string = String(data: data, encoding: .utf8) else {
                Self.logger.error("serializeJSON UTF-8 decode failed bytes=\(data.count, privacy: .public)")
                return nil
            }
            return string
        } catch {
            Self.logger.error("serializeJSON threw: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func sanitizeJSONValue(_ value: Any) -> Any {
        if let string = value as? String {
            return String(decoding: string.utf16, as: UTF16.self)
        }
        if let dict = value as? [String: Any] {
            var sanitized: [String: Any] = [:]
            sanitized.reserveCapacity(dict.count)
            for (key, entry) in dict {
                let safeKey = String(decoding: key.utf16, as: UTF16.self)
                sanitized[safeKey] = sanitizeJSONValue(entry)
            }
            return sanitized
        }
        if let array = value as? [Any] {
            return array.map(sanitizeJSONValue)
        }
        return value
    }
}

public enum PointMCPAutoConnectOverlayState: Equatable, Sendable {
    case hidden
    case connecting(providerName: String)
    case signInRequired(providerName: String)
    case succeeded(providerName: String, alreadyConnected: Bool)
    case needsAttention(providerName: String, title: String, guidance: String)
}

/// Shared coordinator managing Point's MCP relay connection, Keychain capability secret,
/// active standard window lookup, and one-click AI connector auto-setup.
@MainActor
@Observable
public final class PointMCPService {
    public static let shared = PointMCPService()

    public private(set) var isEnabled: Bool
    public private(set) var relayBaseURLString: String
    public private(set) var connectionState: PointMCPConnectionState = .disabled
    public private(set) var isAutoConnecting = false
    public private(set) var autoConnectOverlayState: PointMCPAutoConnectOverlayState = .hidden
    public private(set) var isAutoConnectOverlayRevealed = false
    public private(set) var awaitingSignInProvider: SideAppAIProvider?
    public private(set) var lastAutoConnectMessage: String?

    public var shouldShowAutoConnectOverlay: Bool {
        autoConnectOverlayState != .hidden && !isAutoConnectOverlayRevealed
    }

    public var shouldShowSignInBanner: Bool {
        awaitingSignInProvider != nil && !shouldShowAutoConnectOverlay
    }

    public func revealAutoConnectOverlay() {
        isAutoConnectOverlayRevealed = true
        if case .needsAttention = autoConnectOverlayState {
            autoConnectOverlayState = .hidden
        }
    }

    public func beginSignInFlow() {
        guard let model = pendingSignInModel ?? activeStandardWindow(),
              let provider = awaitingSignInProvider ?? model.configuredSideAppAIProvider
        else { return }
        awaitingSignInProvider = provider
        pendingSignInModel = model
        isAutoConnectOverlayRevealed = true
        autoConnectOverlayState = .hidden
        model.openSideApp()
        startWatchingForSignIn(provider: provider, in: model)
    }

    public func continueAfterSignIn() {
        guard let model = pendingSignInModel ?? activeStandardWindow() else { return }
        cancelSignInWatch()
        connectToSelectedAI(in: model)
    }

    public func cancelSignInWait() {
        cancelSignInWatch()
        if case .signInRequired = autoConnectOverlayState {
            autoConnectOverlayState = .hidden
        }
        lastAutoConnectMessage = nil
    }

    public func retryLastAutoConnect() {
        guard let model = activeStandardWindow() else { return }
        connectToSelectedAI(in: model)
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let secretStore: any PointMCPSecretStore
    @ObservationIgnored private let server = PointMCPServer()
    @ObservationIgnored private var relayClient: PointMCPRelayClient?
    @ObservationIgnored private var cachedSecret: String?
    @ObservationIgnored private var standardWindows: [WeakWindowBox] = []
    @ObservationIgnored private var autoConnectTask: Task<Void, Never>?
    @ObservationIgnored private var signInWatchTask: Task<Void, Never>?
    @ObservationIgnored private weak var pendingSignInModel: BrowserWindowModel?

    private final class WeakWindowBox {
        weak var value: BrowserWindowModel?
        init(_ value: BrowserWindowModel) { self.value = value }
    }

    public init(
        defaults: UserDefaults = .standard,
        secretStore: any PointMCPSecretStore = KeychainPointMCPSecretStore()
    ) {
        self.defaults = defaults
        self.secretStore = secretStore
        self.isEnabled = PointMCPRelaySettings.isEnabled(defaults: defaults)
        self.relayBaseURLString = PointMCPRelaySettings.relayBaseURLString(defaults: defaults)
    }

    public var relayBaseURL: URL? {
        PointMCPRelaySettings.normalizedBaseURL(from: relayBaseURLString)
    }

    public var capabilityURL: URL? {
        guard let baseURL = relayBaseURL else { return nil }
        return PointMCPRelaySettings.capabilityURL(baseURL: baseURL, secret: currentSecret())
    }

    public var maskedCapabilityURL: String {
        guard let url = capabilityURL else { return "" }
        return PointMCPRelaySettings.maskedCapabilityURL(url)
    }

    public func registerWindow(_ model: BrowserWindowModel) {
        guard !model.isPrivate else { return }
        standardWindows.removeAll { $0.value == nil || $0.value === model }
        standardWindows.insert(WeakWindowBox(model), at: 0)
        if isEnabled {
            startIfEnabled()
        }
    }

    public func unregisterWindow(_ model: BrowserWindowModel) {
        standardWindows.removeAll { $0.value == nil || $0.value === model }
    }

    public func startIfEnabled() {
        guard isEnabled else {
            relayClient?.disconnect()
            connectionState = .disabled
            return
        }
        guard let baseURL = relayBaseURL,
              let wsURL = PointMCPRelaySettings.webSocketURL(baseURL: baseURL, secret: currentSecret())
        else {
            connectionState = .offline(reason: BrowserLocalization.string("mcp_invalid_relay_url"))
            return
        }
        ensureRelayClient().connect(to: wsURL)
    }

    public func stop() {
        autoConnectTask?.cancel()
        autoConnectTask = nil
        cancelSignInWatch()
        relayClient?.disconnect()
        connectionState = .disabled
    }

    public func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        PointMCPRelaySettings.setEnabled(enabled, defaults: defaults)
        if enabled {
            startIfEnabled()
        } else {
            relayClient?.disconnect()
            connectionState = .disabled
        }
    }

    @discardableResult
    public func setRelayBaseURL(_ rawValue: String) -> Bool {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            PointMCPRelaySettings.setRelayBaseURLString("", defaults: defaults)
            relayBaseURLString = PointMCPRelaySettings.defaultRelayBaseURLString
            if isEnabled { startIfEnabled() }
            return true
        }
        guard let normalized = PointMCPRelaySettings.normalizedBaseURL(from: trimmed) else {
            return false
        }
        PointMCPRelaySettings.setRelayBaseURLString(normalized.absoluteString, defaults: defaults)
        relayBaseURLString = normalized.absoluteString
        if isEnabled { startIfEnabled() }
        return true
    }

    public func resetRelayBaseURLToDefault() {
        _ = setRelayBaseURL("")
    }

    @discardableResult
    public func copyCapabilityURL(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let url = capabilityURL else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(url.absoluteString, forType: .string)
    }

    /// Regenerates the 256-bit capability secret in Keychain, immediately revoking the previous URL.
    public func regenerateCapabilitySecret() {
        cachedSecret = secretStore.regenerateSecret()
        if isEnabled {
            relayClient?.disconnect()
            startIfEnabled()
        }
    }

    /// One-click auto-connect for supported Remote MCP AI providers (Claude, ChatGPT, Gemini).
    public func connectToSelectedAI(
        in model: BrowserWindowModel,
        pasteboard: NSPasteboard = .general
    ) {
        guard !model.isPrivate,
              let provider = model.configuredSideAppAIProvider,
              let descriptor = PointMCPProviderDescriptor.descriptor(for: provider)
        else { return }

        guard relayBaseURL != nil else {
            lastAutoConnectMessage = BrowserLocalization.string("mcp_invalid_relay_url")
            return
        }

        autoConnectTask?.cancel()
        cancelSignInWatch()
        isAutoConnectOverlayRevealed = false
        autoConnectOverlayState = .connecting(providerName: provider.displayName)
        isAutoConnecting = true
        lastAutoConnectMessage = BrowserLocalization.string(
            "mcp_autoconnect_loading",
            provider.displayName
        )

        // Prevent `openSideApp()` from firing a competing load of the root URL before we load settings.
        model.sideApp.hasLoadedInitialURL = true
        model.openSideApp()
        let engine = model.ensureSideAppEngine(for: model.sideApp)
        let baselineFinishCount = engine.navigationFinishCount
        let handshakeBaseline = server.handshakeCount
        let alreadyOnSettings = engine.url.map { current in
            current.host?.lowercased() == descriptor.connectorSettingsURL.host?.lowercased()
                && current.path.lowercased() == descriptor.connectorSettingsURL.path.lowercased()
        } ?? false
        if !alreadyOnSettings || engine.isLoading {
            engine.load(descriptor.connectorSettingsURL)
        }

        autoConnectTask = Task { @MainActor [weak self, weak model, weak engine] in
            defer {
                self?.isAutoConnecting = false
            }
            guard let engine else {
                self?.autoConnectOverlayState = .hidden
                return
            }

            if !alreadyOnSettings || engine.isLoading {
                _ = await engine.waitForPageReady(
                    afterFinishCount: baselineFinishCount,
                    targetURL: descriptor.connectorSettingsURL,
                    timeoutSeconds: 20
                )
            }
            guard !Task.isCancelled, let self, let model else { return }

            // Ask the user to sign in to the chat app before enabling the relay or running connector setup.
            if await engine.detectMCPSignInRequired(provider: provider) {
                self.showSignInRequired(provider: provider, in: model)
                return
            }

            if !self.isEnabled {
                self.setEnabled(true)
            }
            guard let mcpURL = self.capabilityURL else {
                self.lastAutoConnectMessage = BrowserLocalization.string("mcp_invalid_relay_url")
                self.autoConnectOverlayState = .hidden
                return
            }

            // Ensure the relay WebSocket is online before the AI provider probes our MCP endpoint.
            let relayWaitStart = ContinuousClock.now
            while !self.connectionState.isConnected && relayWaitStart.duration(to: .now) < .seconds(3) {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
            }

            self.lastAutoConnectMessage = BrowserLocalization.string(
                "mcp_autoconnect_configuring",
                provider.displayName
            )

            var status = await engine.runMCPAutoConnect(
                provider: provider,
                mcpURL: mcpURL,
                timeoutMilliseconds: 20_000
            )

            // If a late redirect cancelled JS evaluation mid-flight, wait for the redirected page and retry once.
            if case .fallbackNeeded(let reason) = status, reason == "evaluation_failed" {
                let retryBaseline = engine.navigationFinishCount
                _ = await engine.waitForPageReady(
                    afterFinishCount: retryBaseline,
                    targetURL: engine.url ?? descriptor.connectorSettingsURL,
                    timeoutSeconds: 12
                )
                guard !Task.isCancelled else { return }
                if await engine.detectMCPSignInRequired(provider: provider) {
                    self.showSignInRequired(provider: provider, in: model)
                    return
                }
                status = await engine.runMCPAutoConnect(
                    provider: provider,
                    mcpURL: mcpURL,
                    timeoutMilliseconds: 20_000
                )
            }

            guard !Task.isCancelled else { return }
            switch status {
            case .signInRequired:
                self.showSignInRequired(provider: provider, in: model)
            case .connected(let domVerified):
                if !domVerified && self.server.handshakeCount == handshakeBaseline {
                    let confirmWaitStart = ContinuousClock.now
                    while self.server.handshakeCount == handshakeBaseline
                        && confirmWaitStart.duration(to: .now) < .seconds(2) {
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !Task.isCancelled else { return }
                    }
                }
                let confirmed = domVerified || self.server.handshakeCount > handshakeBaseline
                if confirmed {
                    let message = BrowserLocalization.string("mcp_autoconnect_done", provider.displayName)
                    self.lastAutoConnectMessage = message
                    await self.finishWithSuccessOverlay(
                        provider: provider,
                        alreadyConnected: false,
                        toastMessage: message,
                        in: model,
                        engine: engine
                    )
                } else {
                    _ = self.copyCapabilityURL(to: pasteboard)
                    let message = BrowserLocalization.string("mcp_autoconnect_confirm", provider.displayName)
                    self.lastAutoConnectMessage = message
                    self.showNeedsAttentionOverlay(
                        provider: provider,
                        descriptor: descriptor,
                        titleKey: "mcp_overlay_confirm_title",
                        in: model,
                        toastMessage: message
                    )
                }
            case .alreadyConnected:
                let message = BrowserLocalization.string("mcp_autoconnect_already", provider.displayName)
                self.lastAutoConnectMessage = message
                await self.finishWithSuccessOverlay(
                    provider: provider,
                    alreadyConnected: true,
                    toastMessage: message,
                    in: model,
                    engine: engine
                )
            case .awaitingConfirmation:
                _ = self.copyCapabilityURL(to: pasteboard)
                let message = BrowserLocalization.string("mcp_autoconnect_confirm", provider.displayName)
                self.lastAutoConnectMessage = message
                self.showNeedsAttentionOverlay(
                    provider: provider,
                    descriptor: descriptor,
                    titleKey: "mcp_overlay_confirm_title",
                    in: model,
                    toastMessage: message
                )
            case .fallbackNeeded(let reason):
                _ = self.copyCapabilityURL(to: pasteboard)
                let message = BrowserLocalization.string("mcp_autoconnect_fallback", provider.displayName)
                self.lastAutoConnectMessage = message
                let titleKey = reason == "connection_error"
                    ? "mcp_overlay_error_title"
                    : "mcp_overlay_manual_title"
                self.showNeedsAttentionOverlay(
                    provider: provider,
                    descriptor: descriptor,
                    titleKey: titleKey,
                    in: model,
                    toastMessage: message
                )
            }
        }
    }

    private func finishWithSuccessOverlay(
        provider: SideAppAIProvider,
        alreadyConnected: Bool,
        toastMessage: String,
        in model: BrowserWindowModel,
        engine: WebEngineSession
    ) async {
        let startedAt = ContinuousClock.now
        if !isAutoConnectOverlayRevealed {
            autoConnectOverlayState = .succeeded(
                providerName: provider.displayName,
                alreadyConnected: alreadyConnected
            )
        }
        let homeBaseline = engine.navigationFinishCount
        engine.load(provider.defaultURL)
        if !isAutoConnectOverlayRevealed {
            _ = await engine.waitForPageReady(
                afterFinishCount: homeBaseline,
                targetURL: provider.defaultURL,
                timeoutSeconds: 3.5
            )
            // Keep the success burst visible long enough for the checkmark & sparkle animation to settle.
            let elapsed = startedAt.duration(to: .now)
            if elapsed < .milliseconds(1150) {
                try? await Task.sleep(for: .milliseconds(1150) - elapsed)
            }
        }
        guard !Task.isCancelled else { return }
        autoConnectOverlayState = .hidden
        model.showToast(toastMessage)
    }

    private func showSignInRequired(
        provider: SideAppAIProvider,
        in model: BrowserWindowModel
    ) {
        let message = BrowserLocalization.string("mcp_autoconnect_signin_required", provider.displayName)
        awaitingSignInProvider = provider
        pendingSignInModel = model
        lastAutoConnectMessage = message
        autoConnectOverlayState = .signInRequired(providerName: provider.displayName)
        isAutoConnectOverlayRevealed = false
    }

    private func startWatchingForSignIn(
        provider: SideAppAIProvider,
        in model: BrowserWindowModel
    ) {
        signInWatchTask?.cancel()
        guard let engine = model.sideApp.engine else { return }
        signInWatchTask = Task { @MainActor [weak self, weak model, weak engine] in
            let deadline = ContinuousClock.now + .seconds(600)
            while !Task.isCancelled && ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(1200))
                guard !Task.isCancelled, let self, let model, let engine else { return }
                guard self.awaitingSignInProvider == provider else { return }
                guard model.configuredSideAppAIProvider == provider else {
                    self.cancelSignInWatch()
                    return
                }
                guard !engine.isLoading,
                      let currentURL = engine.url,
                      PointMCPAutoConnectAdapter.isProviderAppURL(currentURL, for: provider)
                else { continue }

                let stillNeedsSignIn = await engine.detectMCPSignInRequired(provider: provider)
                guard !Task.isCancelled, self.awaitingSignInProvider == provider else { return }
                if !stillNeedsSignIn {
                    // Brief settle to avoid triggering on a mid-login redirect bounce.
                    try? await Task.sleep(for: .milliseconds(800))
                    guard !Task.isCancelled, self.awaitingSignInProvider == provider else { return }
                    guard !engine.isLoading,
                          let settledURL = engine.url,
                          PointMCPAutoConnectAdapter.isProviderAppURL(settledURL, for: provider)
                    else { continue }
                    let confirmedSignedOut = await engine.detectMCPSignInRequired(provider: provider)
                    guard !Task.isCancelled, self.awaitingSignInProvider == provider else { return }
                    if !confirmedSignedOut {
                        self.cancelSignInWatch()
                        self.connectToSelectedAI(in: model)
                        return
                    }
                }
            }
        }
    }

    private func cancelSignInWatch() {
        signInWatchTask?.cancel()
        signInWatchTask = nil
        awaitingSignInProvider = nil
        pendingSignInModel = nil
    }

    private func showNeedsAttentionOverlay(
        provider: SideAppAIProvider,
        descriptor: PointMCPProviderDescriptor,
        titleKey: String,
        in model: BrowserWindowModel,
        toastMessage: String
    ) {
        if isAutoConnectOverlayRevealed {
            autoConnectOverlayState = .hidden
        } else {
            let title = BrowserLocalization.string(titleKey, provider.displayName)
            let guidance = BrowserLocalization.string(descriptor.setupHintKey)
            autoConnectOverlayState = .needsAttention(
                providerName: provider.displayName,
                title: title,
                guidance: guidance
            )
        }
        model.showToast(toastMessage)
    }

    func activeStandardWindow() -> BrowserWindowModel? {
        standardWindows.removeAll { $0.value == nil }
        if let key = standardWindows.first(where: { $0.value?.hostWindow?.isKeyWindow == true })?.value {
            return key
        }
        return standardWindows.first?.value
    }

    private func currentSecret() -> String {
        if let cachedSecret, PointMCPRelaySettings.isValidSecret(cachedSecret) {
            return cachedSecret
        }
        let resolved = secretStore.loadOrCreateSecret()
        cachedSecret = resolved
        return resolved
    }

    private func ensureRelayClient() -> PointMCPRelayClient {
        if let relayClient { return relayClient }
        let client = PointMCPRelayClient(
            requestHandler: { [weak self] rawBody in
                guard let self else {
                    return PointMCPRelayReply(status: 503, body: "{\"error\":\"unavailable\"}")
                }
                return await self.server.handleJSONRPC(rawBody) { [weak self] in
                    self?.activeStandardWindow()
                }
            },
            onStateChange: { [weak self] newState in
                self?.connectionState = newState
            }
        )
        relayClient = client
        return client
    }
}
