import AppKit
import BrowserCore
import BrowserEngine
import BrowserPersistence
import Foundation
import Testing
@testable import BrowserUI

@Suite("Point MCP server and tools")
@MainActor
struct PointMCPServerTests {
    @Test("Handles MCP initialize, notification, tools/list, and browser read/action tools")
    func fullMCPLifecycleAndTools() async throws {
        let model = makeStandardModel()
        defer { model.closeAllEngines() }
        let server = PointMCPServer()

        // 1. initialize
        let initReply = await call(server, model: model, body: [
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": ["protocolVersion": "2025-03-26"]
        ])
        #expect(initReply.status == 200)
        let initResult = try decodeJSONResult(initReply.body)
        #expect(initResult["protocolVersion"] as? String == "2025-03-26")
        let instructions = initResult["instructions"] as? String ?? ""
        #expect(instructions.contains("get_active_tab"))
        #expect(instructions.contains("this page"))

        // 2. notifications/initialized -> 202 Accepted
        let notifReply = await call(server, model: model, body: [
            "jsonrpc": "2.0",
            "method": "notifications/initialized"
        ])
        #expect(notifReply.status == 202)

        // 3. tools/list
        let listReply = await call(server, model: model, body: [
            "jsonrpc": "2.0",
            "id": 2,
            "method": "tools/list"
        ])
        let tools = try decodeJSONResult(listReply.body)["tools"] as? [[String: Any]]
        #expect(tools?.count == 12)

        // 4. open_tab rejects unsafe URL schemes
        let blockedReply = await callTool(server, model: model, name: "open_tab", arguments: [
            "url": "javascript:alert(1)"
        ])
        #expect(try decodeToolIsError(blockedReply.body) == true)

        // 5. open_tab opens safe https URL
        let openReply = await callTool(server, model: model, name: "open_tab", arguments: [
            "url": "https://swift.org",
            "background": false
        ])
        let openedPayload = try decodeToolPayload(openReply.body)
        let openedTab = openedPayload["tab"] as? [String: Any]
        let tabID = try #require(openedTab?["id"] as? String)
        #expect(openedTab?["url"] as? String == "https://swift.org")

        // 6. get_active_tab & list_tabs
        let activeReply = await callTool(server, model: model, name: "get_active_tab", arguments: [:])
        let activeTab = try decodeToolPayload(activeReply.body)["active_tab"] as? [String: Any]
        #expect(activeTab?["id"] as? String == tabID)

        // 7. create_folder & rename_folder & move_tabs_to_folder
        let folderReply = await callTool(server, model: model, name: "create_folder", arguments: [
            "name": "Research",
            "tab_ids": [tabID]
        ])
        let folderID = try #require(try decodeToolPayload(folderReply.body)["folder_id"] as? String)
        #expect(model.folders.contains { $0.id.rawValue.uuidString == folderID && $0.name == "Research" })

        _ = await callTool(server, model: model, name: "rename_folder", arguments: [
            "folder_id": folderID,
            "name": "Swift Docs"
        ])
        #expect(model.folders.first { $0.id.rawValue.uuidString == folderID }?.name == "Swift Docs")

        _ = await callTool(server, model: model, name: "move_tabs_to_folder", arguments: [
            "tab_ids": [tabID]
        ])
        #expect(model.tabs.first { $0.id.rawValue.uuidString == tabID }?.folderID == nil)

        // 8. list_spaces & move_tabs_to_space & activate_tab & close_tab
        let workSpaceID = model.createSpace()
        model.renameSpace(workSpaceID, to: "Work")
        let spacesReply = await callTool(server, model: model, name: "list_spaces", arguments: [:])
        let spaces = try decodeToolPayload(spacesReply.body)["spaces"] as? [[String: Any]]
        #expect((spaces?.count ?? 0) >= 2)

        _ = await callTool(server, model: model, name: "move_tabs_to_space", arguments: [
            "tab_ids": [tabID],
            "space_id": workSpaceID.rawValue.uuidString
        ])
        #expect(model.tabs.first { $0.id.rawValue.uuidString == tabID }?.spaceID == workSpaceID)

        _ = await callTool(server, model: model, name: "activate_tab", arguments: ["tab_id": tabID])
        #expect(model.selectedSpaceID == workSpaceID)
        #expect(model.selectedTabID?.rawValue.uuidString == tabID)

        _ = await callTool(server, model: model, name: "close_tab", arguments: ["tab_id": tabID])
        #expect(!model.tabs.contains { $0.id.rawValue.uuidString == tabID })
    }

    @Test("Never exposes private windows and supports secret regeneration with URL revocation")
    func privateIsolationAndSecretReset() async throws {
        let privateModel = BrowserWindowModel(
            repository: InMemorySessionRepository(),
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository(),
            isPrivate: true
        )
        defer { privateModel.closeAllEngines() }

        let server = PointMCPServer()
        let reply = await callTool(server, model: privateModel, name: "list_tabs", arguments: [:])
        #expect(try decodeToolIsError(reply.body) == true)

        let suiteName = "PointMCPServiceTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service = PointMCPService(
            defaults: defaults,
            secretStore: InMemoryPointMCPSecretStore()
        )
        let firstURL = try #require(service.capabilityURL)
        service.regenerateCapabilitySecret()
        let secondURL = try #require(service.capabilityURL)
        #expect(firstURL != secondURL)

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        #expect(service.copyCapabilityURL(to: pasteboard))
        #expect(pasteboard.string(forType: .string) == secondURL.absoluteString)
    }

    @Test("Sanitizes unpaired UTF-16 surrogates instead of returning empty JSON object")
    func sanitizesUnpairedSurrogatesInToolResponses() async throws {
        let model = makeStandardModel()
        defer { model.closeAllEngines() }

        let activeTab = try #require(model.activeTab)
        let index = try #require(model.tabs.firstIndex(where: { $0.id == activeTab.id }))
        let loneTitle = NSString(characters: [0x0041, 0xD83D, 0x0042], length: 3) as String
        model.tabs[index].title = loneTitle

        let server = PointMCPServer()
        let activeReply = await callTool(server, model: model, name: "get_active_tab", arguments: [:])
        let activePayload = try decodeToolPayload(activeReply.body)
        let serializedTab = try #require(activePayload["active_tab"] as? [String: Any])
        #expect(!serializedTab.isEmpty)
        #expect((serializedTab["title"] as? String)?.contains("A") == true)
        #expect((serializedTab["title"] as? String)?.contains("B") == true)

        // Verify read_tab_content also sanitizes tab title fallback (e.g. when unloaded) without returning "{}".
        model.tabs[index].engine?.invalidate()
        model.tabs[index].engine = nil
        let readReply = await callTool(server, model: model, name: "read_tab_content", arguments: [
            "tab_id": activeTab.id.rawValue.uuidString
        ])
        let readPayload = try decodeToolPayload(readReply.body)
        #expect(readPayload["tab_id"] as? String == activeTab.id.rawValue.uuidString)
        #expect(readPayload["status"] as? String == "unloaded")
        #expect(readPayload["page_text"] as? String == "")
        #expect(readPayload["content"] == nil)
        #expect((readPayload["title"] as? String)?.contains("A") == true)
        #expect((readPayload["title"] as? String)?.contains("B") == true)
    }

    private func makeStandardModel() -> BrowserWindowModel {
        let model = BrowserWindowModel(
            repository: InMemorySessionRepository(),
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository(),
            isPrivate: false
        )
        model.navigate(to: URL(string: "https://example.com")!)
        return model
    }

    private func call(
        _ server: PointMCPServer,
        model: BrowserWindowModel,
        body: [String: Any]
    ) async -> PointMCPRelayReply {
        let data = try! JSONSerialization.data(withJSONObject: body)
        let text = String(data: data, encoding: .utf8)!
        return await server.handleJSONRPC(text) { model }
    }

    private func callTool(
        _ server: PointMCPServer,
        model: BrowserWindowModel,
        name: String,
        arguments: [String: Any]
    ) async -> PointMCPRelayReply {
        await call(server, model: model, body: [
            "jsonrpc": "2.0",
            "id": UUID().uuidString,
            "method": "tools/call",
            "params": ["name": name, "arguments": arguments]
        ])
    }

    private func decodeJSONResult(_ body: String) throws -> [String: Any] {
        let obj = try #require(try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        return try #require(obj["result"] as? [String: Any])
    }

    private func decodeToolIsError(_ body: String) throws -> Bool {
        let result = try decodeJSONResult(body)
        return (result["isError"] as? Bool) ?? false
    }

    private func decodeToolPayload(_ body: String) throws -> [String: Any] {
        let result = try decodeJSONResult(body)
        #expect(result["isError"] as? Bool == false)
        let content = try #require(result["content"] as? [[String: Any]])
        let text = try #require(content.first?["text"] as? String)
        return try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }
}
