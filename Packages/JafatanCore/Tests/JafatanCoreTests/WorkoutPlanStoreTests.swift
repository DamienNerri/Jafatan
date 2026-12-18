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

    // MARK: - Ressentis et ajustements en attente (JAF-32)

    func testFeedbackQueuedOncePerWorkoutWithAdjust() {
        let first = WorkoutFeedback(workoutId: 1, difficulty: 3, fatigue: 3, enjoyment: 4)
        let corrected = WorkoutFeedback(workoutId: 1, difficulty: 5, fatigue: 4, enjoyment: 2)
        let cached = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .recordingFeedback(first, at: date)
            .recordingFeedback(corrected, at: date)
        XCTAssertEqual(cached.pendingFeedback, [corrected])
        XCTAssertEqual(cached.pendingAdjust, [1])
        XCTAssertEqual(cached.pendingCount, 2)
        XCTAssertTrue(cached.hasPending)

        // Ressenti envoyé : l'ajustement reste en file jusqu'à sa propre réponse.
        let sent = cached.removingSent(feedback: [corrected], at: date)
        XCTAssertEqual(sent.pendingFeedback, [])
        XCTAssertEqual(sent.pendingAdjust, [1])
        XCTAssertFalse(sent.removingSent(adjusted: [1], at: date).hasPending)
        // Un ressenti corrigé pendant l'envoi reste en file.
        XCTAssertEqual(cached.removingSent(feedback: [first], at: date).pendingFeedback, [corrected])
    }

    func testFeedbackQueueSurvivesRoundTripAndPlanReplacement() throws {
        let store = makeStore()
        let feedback = WorkoutFeedback(workoutId: 1, difficulty: 2, fatigue: 2, enjoyment: 5,
                                       pain: true, painArea: "Genou", painExerciseIds: [11],
                                       comment: "Top")
        let cached = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .recordingFeedback(feedback, at: date)
            .replacingPlan(with: WorkoutTestData.plan(), at: date)
        XCTAssertEqual(cached.pendingFeedback, [feedback])
        XCTAssertEqual(cached.pendingAdjust, [1])
        try store.save(cached)
        XCTAssertEqual(store.cached(for: owner), cached)
        // Lié au compte : un autre compte ne voit pas la file.
        XCTAssertNil(store.cached(for: UUID()))
    }

    func testCacheWrittenBeforeFeedbackStillReadable() throws {
        let store = makeStore()
        let old = CachedWorkoutPlan(ownerId: owner, plan: WorkoutTestData.plan(), savedAt: date)
            .markingDone(workoutId: 1, at: date)
        // Fichier au format JAF-31 : sans pendingFeedback ni pendingAdjust.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        json.removeValue(forKey: "pendingFeedback")
        json.removeValue(forKey: "pendingAdjust")
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: json).write(to: store.fileURL)
        let loaded = store.cached(for: owner)
        XCTAssertEqual(loaded?.pendingDone, [1])
        XCTAssertEqual(loaded?.pendingFeedback, [])
        XCTAssertEqual(loaded?.pendingAdjust, [])
    }
}
