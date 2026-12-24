import BrowserCore
import Foundation

public actor FileSideAppRepository: SideAppRepository {
    private struct StoredSnapshot: Codable {
        let schemaVersion: Int
        let apps: [SideAppItem]
    }

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            )[0]
            self.fileURL = support
                .appending(path: "Browser", directoryHint: .isDirectory)
                .appending(path: "side-apps.json", directoryHint: .notDirectory)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()
    }

    public func load() async throws -> [SideAppItem]? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: fileURL)
        let snapshot = try decoder.decode(StoredSnapshot.self, from: data)
        guard snapshot.schemaVersion == 1 else { return nil }
        return snapshot.apps.sorted { $0.position < $1.position }
    }

    public func save(_ apps: [SideAppItem]) async throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let ordered = apps.sorted { $0.position < $1.position }
        let snapshot = StoredSnapshot(schemaVersion: 1, apps: ordered)
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }
}
