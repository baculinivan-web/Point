import BrowserCore
import BrowserPersistence
import Foundation
import Testing

@Suite("Side Apps persistence")
struct FileSideAppRepositoryTests {
    @Test("Side Apps round-trip in position order")
    func roundTripOrdered() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "SideAppTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appending(path: "side-apps.json")
        let repository = FileSideAppRepository(fileURL: fileURL)

        #expect(try await repository.load() == nil)

        let second = SideAppItem(
            title: "Claude",
            url: URL(string: "https://claude.ai/new")!,
            symbolName: "sun.max.fill",
            position: 2048
        )
        let first = SideAppItem(
            title: "ChatGPT",
            url: URL(string: "https://chatgpt.com")!,
            faviconURL: URL(string: "https://chatgpt.com/favicon.ico"),
            symbolName: "bubble.left.and.text.bubble.right.fill",
            position: 1024
        )

        try await repository.save([second, first])
        let restored = try await FileSideAppRepository(fileURL: fileURL).load()
        #expect(restored == [first, second])
    }

    @Test("Explicitly saving an empty Side Apps list persists as empty rather than missing")
    func emptyListPersistsDistinctFromNil() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "SideAppEmptyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appending(path: "side-apps.json")
        let repository = FileSideAppRepository(fileURL: fileURL)
        try await repository.save([])

        let restored = try await FileSideAppRepository(fileURL: fileURL).load()
        #expect(restored == [])
    }
}
