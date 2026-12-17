import Foundation
import XCTest
@testable import JafatanCore

final class WorkoutPlanStoreTests: XCTestCase {

    private var directory: URL!
    private let owner = UUID()
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanCoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> FileWorkoutPlanStore {
        FileWorkoutPlanStore(fileURL: directory.appendingPathComponent("sub/workout-plan.json"))
    }

    func testMissingFileReturnsNil() throws {
        XCTAssertNil(try makeStore().load())
        XCTAssertNil(makeStore().cached(for: owner))
    }

    func testRoundTripKeepsPendingQueue() throws {
        let store = makeStore()
        let set = WorkoutTestData.set(11, 1, reps: 10, load: 16)
        let cached = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .recording(set, at: date)
            .markingDone(workoutId: 1, at: date)
        try store.save(cached)
        let loaded = store.cached(for: owner)
        XCTAssertEqual(loaded, cached)
        XCTAssertEqual(loaded?.pendingSets, [set])
        XCTAssertEqual(loaded?.pendingDone, [1])
        XCTAssertTrue(loaded?.hasPending ?? false)
    }

    func testOtherAccountSeesNothing() throws {
        let store = makeStore()
        try store.save(CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date))
        XCTAssertNil(store.cached(for: UUID()))
        XCTAssertNotNil(store.cached(for: owner))
    }

    func testUnreadableFileReturnsNil() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.cached(for: owner))
    }

    func testDelete() throws {
        let store = makeStore()
        try store.save(CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date))
        try store.delete()
        XCTAssertNil(try store.load())
        // Deuxième suppression : sans erreur.
        try store.delete()
    }

    // MARK: - File d'envoi

    func testRecordingUpdatesPlanAndQueue() {
        let first = WorkoutTestData.set(11, 1, reps: 10, load: 16)
        let corrected = WorkoutTestData.set(11, 1, reps: 9, load: 16, at: 30)
        let cached = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .recording(first, at: date)
            .recording(corrected, at: date)
        XCTAssertEqual(cached.pendingSets, [corrected])
        XCTAssertEqual(cached.plan.doneSets, [corrected])
    }

    func testMarkingDoneOnlyOnce() {
        let cached = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .markingDone(workoutId: 1, at: date)
            .markingDone(workoutId: 1, at: date)
        XCTAssertEqual(cached.pendingDone, [1])
        XCTAssertEqual(cached.plan.workout(id: 1)?.status, .done)
    }

    func testRemovingSentKeepsNewerEntries() {
        let sent = WorkoutTestData.set(11, 1, reps: 10, load: 16)
        let other = WorkoutTestData.set(11, 2, reps: 10, load: 16, at: 60)
        let cached = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .recording(sent, at: date)
            .recording(other, at: date)
            .markingDone(workoutId: 1, at: date)
        let after = cached.removingSent(sets: [sent], done: [], at: date)
        XCTAssertEqual(after.pendingSets, [other])
        XCTAssertEqual(after.pendingDone, [1])
        // La série corrigée pendant l'envoi n'est pas retirée.
        let corrected = cached.recording(WorkoutTestData.set(11, 1, reps: 7, load: 16, at: 90), at: date)
        XCTAssertEqual(corrected.removingSent(sets: [sent], done: [1], at: date).pendingSets.count, 2)
        XCTAssertFalse(cached.removingSent(sets: [sent, other], done: [1], at: date).hasPending)
    }

    func testReplacingPlanKeepsPendingOnTop() {
        let pending = WorkoutTestData.set(11, 1, reps: 10, load: 16)
        let cached = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .recording(pending, at: date)
            .markingDone(workoutId: 1, at: date)
        let remote = WorkoutTestData.plan(doneSets: [WorkoutTestData.set(12, 1, reps: 12, load: nil)])
        let merged = cached.replacingPlan(with: remote, at: date)
        XCTAssertEqual(merged.plan.doneSets.count, 2)
        XCTAssertEqual(merged.plan.workout(id: 1)?.status, .done)
        XCTAssertEqual(merged.pendingSets, [pending])
    }
}
