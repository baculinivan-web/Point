import BrowserCore
import BrowserPersistence
import Foundation
import Testing
@testable import BrowserUI

private actor SlowSessionRepository: SessionRepository {
    private var saved: [BrowserSessionSnapshot] = []
    private var gate: CheckedContinuation<Void, Never>?
    func load() async throws -> BrowserSessionSnapshot? { nil }
    func save(_ snapshot: BrowserSessionSnapshot) async throws {
        if saved.isEmpty {
            await withCheckedContinuation { gate = $0 }
        }
        saved.append(snapshot)
    }
    func isWaiting() -> Bool { gate != nil }
    func release() { gate?.resume(); gate = nil }
    func snapshots() -> [BrowserSessionSnapshot] { saved }
}

@Suite("Session saving")
@MainActor
struct SessionSaveCoalescingTests {
    @Test func savesLatestStateAfterBurstWhileSaveIsInFlight() async throws {
        let repository = SlowSessionRepository()
        let model = BrowserWindowModel(repository: repository,
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository())
        model.navigate(to: URL(string: "about:blank")!)
        for _ in 0..<100 where !(await repository.isWaiting()) {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await repository.isWaiting())
        for _ in 0..<10 { model.createFolder(containing: []) }
        await repository.release()
        for _ in 0..<100 {
            if await repository.snapshots().last?.folders.count == 10 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let snapshots = await repository.snapshots()
        #expect(snapshots.last?.folders.count == 10)
        #expect(snapshots.count <= 2)
    }
}
