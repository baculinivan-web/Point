import BrowserCore
import Foundation
import OSLog
import Security

public protocol PointMCPSecretStore: Sendable {
    func loadSecret() -> String?
    @discardableResult
    func saveSecret(_ secret: String) -> Bool
    func deleteSecret()
}

public extension PointMCPSecretStore {
    func loadOrCreateSecret() -> String {
        if let existing = loadSecret(), PointMCPRelaySettings.isValidSecret(existing) {
            return existing
        }
        return regenerateSecret()
    }

    @discardableResult
    func regenerateSecret() -> String {
        let token = Self.generateSecretToken()
        _ = saveSecret(token)
        return token
    }

    /// Generates a cryptographically random 256-bit base64url token (43 chars).
    static func generateSecretToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            for index in bytes.indices {
                bytes[index] = UInt8.random(in: 0...255)
            }
        }
        return Data(bytes)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public final class KeychainPointMCPSecretStore: PointMCPSecretStore {
    private let service: String
    private let account: String

    public init(
        service: String = "com.point.browser.mcp",
        account: String = "relay-capability-secret"
    ) {
        self.service = service
        self.account = account
    }

    public func loadSecret() -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8)
        else { return nil }
        return value
    }

    @discardableResult
    public func saveSecret(_ secret: String) -> Bool {
        guard let data = secret.data(using: .utf8) else { return false }
        let baseQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        var addQuery = baseQuery
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    public func deleteSecret() {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public final class InMemoryPointMCPSecretStore: PointMCPSecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var secret: String?

    public init(initialSecret: String? = nil) {
        self.secret = initialSecret
    }

    public func loadSecret() -> String? {
        lock.withLock { secret }
    }

    @discardableResult
    public func saveSecret(_ secret: String) -> Bool {
        lock.withLock {
            self.secret = secret
            return true
        }
    }

    public func deleteSecret() {
        lock.withLock { secret = nil }
    }
}

public struct PointMCPRelayReply: Sendable {
    public let status: Int
    public let contentType: String?
    public let body: String

    public init(status: Int, contentType: String? = "application/json", body: String) {
        self.status = status
        self.contentType = contentType
        self.body = body
    }
}

/// Lightweight WebSocket client (`URLSessionWebSocketTask`) that connects Point
/// to the stateless Cloudflare Workers MCP relay with zero external processes.
@MainActor
public final class PointMCPRelayClient {
    public typealias RequestHandler = @MainActor (String) async -> PointMCPRelayReply
    public typealias StateObserver = @MainActor (PointMCPConnectionState) -> Void

    private struct InboundEnvelope: Decodable {
        let type: String
        let reqId: String?
        let method: String?
        let body: String?
    }

    private struct OutboundEnvelope: Encodable {
        let type = "mcp_response"
        let reqId: String
        let status: Int
        let contentType: String?
        let body: String
    }

    private let session: URLSession
    private let requestHandler: RequestHandler
    private let onStateChange: StateObserver
    private static let logger = Logger(subsystem: "Browser", category: "mcp")

    private var targetWebSocketURL: URL?
    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    private var generation: UInt64 = 0
    private var isRunning = false

    public private(set) var state: PointMCPConnectionState = .disabled {
        didSet {
            if oldValue != state {
                onStateChange(state)
            }
        }
    }

    public init(
        session: URLSession? = nil,
        requestHandler: @escaping RequestHandler,
        onStateChange: @escaping StateObserver
    ) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.waitsForConnectivity = true
            configuration.timeoutIntervalForRequest = 30
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: configuration)
        }
        self.requestHandler = requestHandler
        self.onStateChange = onStateChange
    }

    public func connect(to webSocketURL: URL) {
        if isRunning, targetWebSocketURL == webSocketURL, state == .connected || state == .connecting {
            return
        }
        stopSocketOnly()
        targetWebSocketURL = webSocketURL
        isRunning = true
        reconnectAttempt = 0
        openSocket(url: webSocketURL)
    }

    public func disconnect() {
        isRunning = false
        targetWebSocketURL = nil
        reconnectAttempt = 0
        stopSocketOnly()
        state = .disabled
    }

    private func openSocket(url: URL) {
        generation &+= 1
        let currentGeneration = generation
        state = reconnectAttempt == 0 ? .connecting : .reconnecting(attempt: reconnectAttempt)

        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 2 * 1_048_576
        webSocketTask = task
        task.resume()

        // Confirm socket readiness with an immediate ping, then run receive loop & keepalive.
        task.sendPing { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self, self.generation == currentGeneration, self.isRunning else { return }
                if let error {
                    self.handleDisconnect(error: error, generation: currentGeneration)
                    return
                }
                self.reconnectAttempt = 0
                self.state = .connected
                self.startHeartbeat(for: task, generation: currentGeneration)
            }
        }

        receiveTask = Task { @MainActor [weak self] in
            await self?.runReceiveLoop(task: task, generation: currentGeneration)
        }
    }

    private func runReceiveLoop(task: URLSessionWebSocketTask, generation currentGeneration: UInt64) async {
        while !Task.isCancelled, isRunning, generation == currentGeneration {
            do {
                let message = try await task.receive()
                guard generation == currentGeneration else { return }
                if state != .connected {
                    reconnectAttempt = 0
                    state = .connected
                }
                await handleIncomingMessage(message, on: task, generation: currentGeneration)
            } catch {
                guard !Task.isCancelled, generation == currentGeneration else { return }
                handleDisconnect(error: error, generation: currentGeneration)
                return
            }
        }
    }

    private func handleIncomingMessage(
        _ message: URLSessionWebSocketTask.Message,
        on task: URLSessionWebSocketTask,
        generation currentGeneration: UInt64
    ) async {
        let text: String
        switch message {
        case let .string(value):
            text = value
        case let .data(data):
            guard let decoded = String(data: data, encoding: .utf8) else { return }
            text = decoded
        @unknown default:
            return
        }

        if text == "pong" || text == "ping" {
            if text == "ping" {
                try? await task.send(.string("pong"))
            }
            return
        }

        guard let data = text.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(InboundEnvelope.self, from: data),
              envelope.type == "mcp_request",
              let reqId = envelope.reqId
        else { return }

        let body = envelope.body ?? ""
        Self.logger.notice("relay inbound reqId=\(reqId, privacy: .public) bodyBytes=\(body.utf8.count, privacy: .public)")
        Task { @MainActor [weak self] in
            guard let self else { return }
            let reply = await self.requestHandler(body)
            guard self.generation == currentGeneration, self.webSocketTask === task else {
                Self.logger.error("relay dropping reply reqId=\(reqId, privacy: .public): socket replaced")
                return
            }
            let outbound = OutboundEnvelope(
                reqId: reqId,
                status: reply.status,
                contentType: reply.contentType,
                body: reply.body
            )
            do {
                let encoded = try JSONEncoder().encode(outbound)
                guard let payload = String(data: encoded, encoding: .utf8) else {
                    Self.logger.error("relay UTF-8 decode failed reqId=\(reqId, privacy: .public)")
                    return
                }
                Self.logger.notice("relay outbound reqId=\(reqId, privacy: .public) status=\(reply.status, privacy: .public) payloadBytes=\(encoded.count, privacy: .public)")
                try await task.send(.string(payload))
            } catch {
                Self.logger.error("relay send failed reqId=\(reqId, privacy: .public) err=\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func startHeartbeat(for task: URLSessionWebSocketTask, generation currentGeneration: UInt64) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(45))
                guard !Task.isCancelled,
                      let self,
                      self.isRunning,
                      self.generation == currentGeneration,
                      self.webSocketTask === task
                else { return }
                task.sendPing { [weak self] error in
                    guard let error else { return }
                    Task { @MainActor [weak self] in
                        self?.handleDisconnect(error: error, generation: currentGeneration)
                    }
                }
            }
        }
    }

    private func handleDisconnect(error: any Error, generation currentGeneration: UInt64) {
        guard isRunning, generation == currentGeneration, let url = targetWebSocketURL else { return }
        stopSocketOnly()
        reconnectAttempt += 1
        let delaySeconds = min(30, Int(pow(2.0, Double(min(reconnectAttempt - 1, 5)))))
        if reconnectAttempt >= 3 {
            state = .offline(reason: error.localizedDescription)
        } else {
            state = .reconnecting(attempt: reconnectAttempt)
        }
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard !Task.isCancelled, let self, self.isRunning else { return }
            self.openSocket(url: url)
        }
    }

    private func stopSocketOnly() {
        generation &+= 1
        reconnectTask?.cancel()
        reconnectTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
    }
}
