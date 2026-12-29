import BrowserCore
import Foundation
import Testing

@Suite("Point MCP core protocol and relay config")
struct PointMCPCoreTests {
    @Test("Normalizes relay base URLs and builds capability & WebSocket URLs")
    func relayURLHelpers() {
        let httpsBase = PointMCPRelaySettings.normalizedBaseURL(from: "https://relay.point.dev///")
        #expect(httpsBase?.absoluteString == "https://relay.point.dev")

        let bareBase = PointMCPRelaySettings.normalizedBaseURL(from: "relay.point.dev")
        #expect(bareBase?.absoluteString == "https://relay.point.dev")

        let localhost = PointMCPRelaySettings.normalizedBaseURL(from: "http://localhost:8787/")
        #expect(localhost?.absoluteString == "http://localhost:8787")

        // Non-localhost plain http and credentialed URLs must be rejected.
        #expect(PointMCPRelaySettings.normalizedBaseURL(from: "http://example.com") == nil)
        #expect(PointMCPRelaySettings.normalizedBaseURL(from: "https://user:pass@relay.point.dev") == nil)
        #expect(PointMCPRelaySettings.normalizedBaseURL(from: "javascript:alert(1)") == nil)

        let secret = String(repeating: "A", count: 43)
        let capURL = PointMCPRelaySettings.capabilityURL(baseURL: httpsBase!, secret: secret)
        #expect(capURL?.absoluteString == "https://relay.point.dev/m/\(secret)")

        let wsURL = PointMCPRelaySettings.webSocketURL(baseURL: httpsBase!, secret: secret)
        #expect(wsURL?.absoluteString == "wss://relay.point.dev/w/\(secret)")

        let localWS = PointMCPRelaySettings.webSocketURL(baseURL: localhost!, secret: secret)
        #expect(localWS?.absoluteString == "ws://localhost:8787/w/\(secret)")

        let masked = PointMCPRelaySettings.maskedCapabilityURL(capURL!)
        #expect(masked.contains("AAAA••••AAAA"))
        #expect(!masked.contains(secret))

        // Short or unsafe secrets are rejected.
        #expect(!PointMCPRelaySettings.isValidSecret("too-short"))
        #expect(!PointMCPRelaySettings.isValidSecret(String(repeating: "/", count: 43)))
    }

    @Test("Provides Remote MCP descriptors for Claude, ChatGPT, and Gemini")
    func providerDescriptors() {
        let supported: [SideAppAIProvider] = [.claude, .chatgpt, .gemini]
        for provider in supported {
            let descriptor = PointMCPProviderDescriptor.descriptor(for: provider)
            #expect(descriptor != nil)
            #expect(descriptor?.connectorName == "Point")
            #expect(descriptor?.connectorSettingsURL.scheme == "https")
        }
        #expect(PointMCPProviderDescriptor.descriptor(for: .claude)?.connectorSettingsURL.absoluteString == "https://claude.ai/plugins/yours")
        #expect(PointMCPProviderDescriptor.descriptor(for: .chatgpt)?.connectorSettingsURL.absoluteString == "https://chatgpt.com/plugins")
        #expect(PointMCPProviderDescriptor.descriptor(for: .gemini)?.connectorSettingsURL.absoluteString == "https://gemini.google.com/customize/connectors")
        #expect(PointMCPProviderDescriptor.descriptor(for: .gemini)?.hasCaveatNote == true)
        #expect(PointMCPProviderDescriptor.descriptor(for: .claude)?.hasCaveatNote == false)
        #expect(PointMCPProtocol.serverInstructions.contains("get_active_tab"))
        #expect(PointMCPProtocol.serverInstructions.contains("this page"))
    }

    @Test("Validates safe http/https URLs for open_tab and defines all 12 MCP tools")
    func toolValidationAndCatalog() {
        #expect(PointMCPProtocol.validatedWebURL(from: "https://apple.com")?.absoluteString == "https://apple.com")
        #expect(PointMCPProtocol.validatedWebURL(from: "http://localhost:3000")?.absoluteString == "http://localhost:3000")
        #expect(PointMCPProtocol.validatedWebURL(from: "javascript:alert(1)") == nil)
        #expect(PointMCPProtocol.validatedWebURL(from: "file:///etc/passwd") == nil)
        #expect(PointMCPProtocol.validatedWebURL(from: "https://user:pass@example.com") == nil)

        let definedNames = Set(PointMCPProtocol.toolDefinitions.compactMap { $0["name"] as? String })
        let expectedNames = Set(PointMCPToolName.allCases.map(\.rawValue))
        #expect(definedNames == expectedNames)
        #expect(definedNames.count == 12)
    }
}
