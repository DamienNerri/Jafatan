import Foundation
import XCTest
@testable import JafatanCore

final class WeighInStoreTests: XCTestCase {

    private var directory: URL!
    private let owner = UUID()
    private let day = PlanDay(string: "2026-12-17")!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanCoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> FileWeighInStore {
        FileWeighInStore(fileURL: directory.appendingPathComponent("sub/weigh-ins.json"))
    }

    private func weighIn(_ daysAgo: Int, _ kg: Double, at offset: TimeInterval = 0) throws -> WeighIn {
        try WeighIn(day: day.adding(days: -daysAgo), weightKg: kg, measuredAt: t0.addingTimeInterval(offset))
    }

    // MARK: - Fichier

    func testLoadWithoutFileReturnsNil() throws {
        XCTAssertNil(try makeStore().load())
    }

    func testSaveThenLoadRoundTrips() throws {
        let store = makeStore()
        let saved = SavedWeighIns(ownerId: owner, synced: [try weighIn(1, 80)], pending: [try weighIn(0, 79.5)])
        try store.save(saved)
        XCTAssertEqual(try store.load(), saved)
    }

    func testDeleteRemovesTheFile() throws {
        let store = makeStore()
        try store.save(.empty(ownerId: owner))
        try store.delete()
        XCTAssertNil(try store.load())
        XCTAssertNoThrow(try store.delete())
    }

    func testOtherOwnerIsIgnored() throws {
        let store = makeStore()
        try store.save(SavedWeighIns(ownerId: UUID(), synced: [try weighIn(0, 80)], pending: []))
        XCTAssertNil(store.weighIns(for: owner))
    }

    func testUnreadableFileIsIgnored() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.weighIns(for: owner))
    }

    // MARK: - File d'attente hors ligne

    func testPendingIsShownAndWinsForItsDay() throws {
        let saved = SavedWeighIns(ownerId: owner, synced: [try weighIn(1, 80), try weighIn(0, 79, at: 100)], pending: [])
            .adding(pending: try weighIn(0, 78.6))
        XCTAssertEqual(saved.all.map(\.weightKg), [80, 78.6])
        XCTAssertEqual(saved.pending.count, 1)
    }

    func testNewPendingReplacesPendingOfTheSameDay() throws {
        let saved = SavedWeighIns.empty(ownerId: owner)
            .adding(pending: try weighIn(0, 80))
            .adding(pending: try weighIn(0, 79.8, at: 60))
            .adding(pending: try weighIn(2, 81))
        XCTAssertEqual(saved.pending.map(\.weightKg), [81, 79.8])
    }

    func testMarkingSentMovesThePendingToSynced() throws {
        let entry = try weighIn(0, 79.5)
        let saved = SavedWeighIns(ownerId: owner, synced: [try weighIn(0, 80, at: -60)], pending: [entry])
            .markingSent(entry)
        XCTAssertTrue(saved.pending.isEmpty)
        XCTAssertEqual(saved.synced, [entry])
    }

    func testMarkingSentKeepsANewerPendingOfTheSameDay() throws {
        let sent = try weighIn(0, 79.5)
        let newer = try weighIn(0, 79.2, at: 60)
        let saved = SavedWeighIns.empty(ownerId: owner).adding(pending: newer).markingSent(sent)
        XCTAssertEqual(saved.pending, [newer])
        XCTAssertEqual(saved.all, [newer])
    }

    func testReplacingSyncedKeepsPending() throws {
        let pending = try weighIn(0, 79)
        let saved = SavedWeighIns(ownerId: owner, synced: [try weighIn(5, 82)], pending: [pending])
            .replacingSynced([try weighIn(3, 81)])
        XCTAssertEqual(saved.synced.map(\.weightKg), [81])
        XCTAssertEqual(saved.pending, [pending])
        XCTAssertEqual(saved.all.map(\.weightKg), [81, 79])
    }
}
