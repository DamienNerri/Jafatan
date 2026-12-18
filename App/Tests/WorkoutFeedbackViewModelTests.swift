import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class WorkoutFeedbackViewModelTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!
    /// Nouvelle horloge pour chaque test : lundi 21 décembre, midi.
    private let clock = FakeClock(MealFixtures.mondayNoon)

    private struct Setup {
        let feedback: WorkoutFeedbackViewModel
        let plan: WorkoutPlanViewModel
        let service: FakeWorkoutPlanService
        let store: InMemoryWorkoutPlanStore
    }

    private func makeSetup(offline: Bool = false) -> Setup {
        let clock = self.clock
        let service = FakeWorkoutPlanService(stored: WorkoutFixtures.plan())
        service.isOffline = offline
        let store = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: owner))
        let plan = WorkoutPlanViewModel(ownerId: owner, service: service, store: store,
                                        now: { clock.now }, timeZone: utc)
        let feedback = WorkoutFeedbackViewModel(workout: WorkoutFixtures.strength, planViewModel: plan)
        return Setup(feedback: feedback, plan: plan, service: service, store: store)
    }

    func testInitialState() {
        let feedback = makeSetup().feedback
        XCTAssertEqual(feedback.difficulty, 3)
        XCTAssertEqual(feedback.fatigue, 3)
        XCTAssertEqual(feedback.enjoyment, 3)
        XCTAssertFalse(feedback.pain)
        XCTAssertFalse(feedback.isSent)
        XCTAssertFalse(feedback.isSaving)
        XCTAssertNil(feedback.resultMessage)
        XCTAssertEqual(feedback.exercises.map(\.exerciseName), ["Squat goblet", "Pompes"])
        XCTAssertEqual(WorkoutFeedbackViewModel.label(4, in: WorkoutFeedbackViewModel.difficultyLabels), "4 · Dur")
    }

    func testSubmitSendsFeedbackThenAdjustsAndReloadsPlan() async {
        let setup = makeSetup()
        setup.service.adjustResult = WorkoutAdjustment(direction: "down", adjustedCount: 1, healthMessage: nil)
        setup.service.planAfterAdjust = WorkoutFixtures.adjustedPlan()
        let feedback = setup.feedback
        feedback.difficulty = 5
        feedback.fatigue = 4
        feedback.enjoyment = 2
        feedback.comment = "  Dur mais motivant  "

        await feedback.submit()

        XCTAssertEqual(setup.service.savedFeedback, [
            WorkoutFeedback(workoutId: 1, difficulty: 5, fatigue: 4, enjoyment: 2, comment: "Dur mais motivant"),
        ])
        XCTAssertEqual(setup.service.adjustCalls, [1])
        XCTAssertTrue(feedback.isSent)
        XCTAssertEqual(feedback.resultMessage, WorkoutPlanViewModel.downMessage)
        XCTAssertEqual(setup.plan.infoMessage, WorkoutPlanViewModel.downMessage)
        // Programme relu : séance du jeudi allégée.
        XCTAssertEqual(setup.plan.plan?.workout(id: 3)?.exercises.first?.sets, 1)
        XCTAssertEqual(setup.plan.pendingCount, 0)
        XCTAssertEqual(setup.store.stored?.pendingFeedback, [])
        XCTAssertEqual(setup.store.stored?.pendingAdjust, [])
    }

    func testPainSendsExercisesAndShowsHealthMessage() async {
        let setup = makeSetup()
        let health = "Douleur signalée : on a retiré les exercices concernés et allégé tes prochaines séances. Si elle persiste, parles-en à un professionnel de santé."
        setup.service.adjustResult = WorkoutAdjustment(direction: "pain", adjustedCount: 1, healthMessage: health)
        let feedback = setup.feedback

        // Sans douleur, rien ne se coche.
        feedback.togglePainful(11)
        XCTAssertFalse(feedback.isPainful(11))

        feedback.pain = true
        feedback.togglePainful(11)
        feedback.togglePainful(99)
        feedback.painArea = " Genou droit "
        await feedback.submit()

        XCTAssertEqual(setup.service.savedFeedback.first?.painExerciseIds, [11])
        XCTAssertEqual(setup.service.savedFeedback.first?.painArea, "Genou droit")
        XCTAssertEqual(feedback.resultMessage, health)
        XCTAssertTrue(feedback.resultMessage?.contains("professionnel de santé") ?? false)
    }

    func testPainOffClearsDetails() {
        let feedback = makeSetup().feedback
        feedback.pain = true
        feedback.togglePainful(12)
        feedback.painArea = "Épaule"
        feedback.pain = false
        XCTAssertFalse(feedback.isPainful(12))
        XCTAssertEqual(feedback.painArea, "")
    }

    func testInvalidInputNothingSaved() async {
        let setup = makeSetup()
        let feedback = setup.feedback
        feedback.pain = true
        await feedback.submit()
        XCTAssertEqual(feedback.errorMessage, WorkoutFeedbackInputError.painDetailsMissing.errorDescription)
        XCTAssertFalse(feedback.isSent)
        XCTAssertTrue(setup.service.savedFeedback.isEmpty)
        XCTAssertEqual(setup.plan.pendingCount, 0)

        feedback.pain = false
        feedback.comment = String(repeating: "a", count: 501)
        await feedback.submit()
        XCTAssertEqual(feedback.errorMessage, WorkoutFeedbackInputError.commentTooLong.errorDescription)
        XCTAssertTrue(setup.service.savedFeedback.isEmpty)

        feedback.comment = ""
        await feedback.submit()
        XCTAssertNil(feedback.errorMessage)
        XCTAssertTrue(feedback.isSent)
    }

    func testOfflineQueuedThenSentAndAdjustedOnReconnect() async {
        let setup = makeSetup(offline: true)
        await setup.feedback.submit()

        XCTAssertTrue(setup.feedback.isSent)
        XCTAssertEqual(setup.feedback.resultMessage, WorkoutPlanViewModel.feedbackQueuedMessage)
        XCTAssertEqual(setup.store.stored?.pendingFeedback.map(\.workoutId), [1])
        XCTAssertEqual(setup.store.stored?.pendingAdjust, [1])
        XCTAssertEqual(setup.plan.pendingCount, 2)
        XCTAssertTrue(setup.service.savedFeedback.isEmpty)

        setup.service.isOffline = false
        setup.service.adjustResult = WorkoutAdjustment(direction: "up", adjustedCount: 2, healthMessage: nil)
        await setup.plan.syncPending()
        XCTAssertEqual(setup.service.savedFeedback.count, 1)
        XCTAssertEqual(setup.service.adjustCalls, [1])
        XCTAssertEqual(setup.plan.pendingCount, 0)
        XCTAssertEqual(setup.plan.infoMessage, WorkoutPlanViewModel.upMessage)
    }

    func testAlreadyAdjustedReloadsPlanWithoutError() async {
        let setup = makeSetup()
        setup.service.adjustError = .adjustmentExists
        setup.service.stored = WorkoutFixtures.adjustedPlan()
        await setup.feedback.submit()

        XCTAssertEqual(setup.service.adjustCalls, [1])
        XCTAssertNil(setup.plan.errorMessage)
        XCTAssertEqual(setup.plan.pendingCount, 0)
        XCTAssertEqual(setup.plan.plan?.workout(id: 3)?.exercises.first?.sets, 1)
        XCTAssertEqual(setup.feedback.resultMessage, WorkoutPlanViewModel.noAdjustmentMessage)
    }

    func testNoAdjustmentShowsThanks() async {
        let setup = makeSetup()
        await setup.feedback.submit()
        XCTAssertEqual(setup.feedback.resultMessage, WorkoutPlanViewModel.noAdjustmentMessage)
        XCTAssertNil(setup.plan.infoMessage)
    }

    func testDoubleTapIgnored() async {
        let setup = makeSetup()
        let feedback = setup.feedback
        setup.service.duringSaveFeedback = { await feedback.submit() }
        await feedback.submit()
        XCTAssertEqual(setup.service.savedFeedback.count, 1)
        XCTAssertEqual(setup.service.adjustCalls, [1])
        // Déjà envoyé : un nouvel appui ne renvoie rien.
        await feedback.submit()
        XCTAssertEqual(setup.service.savedFeedback.count, 1)
    }

    func testRejectedFeedbackLeavesQueueWithMessage() async {
        let setup = makeSetup()
        setup.service.feedbackError = .rejected
        setup.service.adjustError = .feedbackMissing
        await setup.feedback.submit()
        // Ressenti refusé : retiré de la file ; l'ajustement, sans ressenti, est abandonné aussi.
        XCTAssertTrue(setup.feedback.isSent)
        XCTAssertEqual(setup.service.adjustCalls, [1])
        XCTAssertEqual(setup.plan.pendingCount, 0)
        XCTAssertEqual(setup.plan.errorMessage, WorkoutPlanServiceError.feedbackMissing.message)
        XCTAssertEqual(setup.feedback.resultMessage, WorkoutPlanServiceError.feedbackMissing.message)
    }

    // MARK: - File débloquée après un refus du serveur

    func testRejectedSetDoesNotBlockQueue() async {
        let setup = makeSetup()
        setup.service.rejectedExerciseIds = [11]
        let rejected = WorkoutFixtures.set(11, 1, reps: 10, load: 16)
        let accepted = WorkoutFixtures.set(12, 1, reps: 12, load: nil)
        await setup.plan.record(rejected)
        await setup.plan.record(accepted)
        await setup.plan.markDone(workoutId: 1)

        XCTAssertEqual(setup.service.savedSets, [accepted])
        XCTAssertEqual(setup.service.doneWorkouts, [1])
        XCTAssertEqual(setup.plan.pendingCount, 0)
        XCTAssertEqual(setup.plan.errorMessage, WorkoutPlanServiceError.rejected.message)
    }

    func testTransientErrorKeepsQueue() async {
        let setup = makeSetup()
        setup.service.feedbackError = .unknown
        await setup.feedback.submit()
        XCTAssertEqual(setup.plan.pendingCount, 2)
        XCTAssertEqual(setup.feedback.resultMessage, WorkoutPlanServiceError.unknown.message)

        setup.service.feedbackError = nil
        await setup.plan.syncPending()
        XCTAssertEqual(setup.plan.pendingCount, 0)
        XCTAssertEqual(setup.service.adjustCalls, [1])
    }

    func testServerCodesMapping() {
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("adjustment_exists"), .adjustmentExists)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("feedback_missing"), .feedbackMissing)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("workout_not_found"), .rejected)
        XCTAssertTrue(WorkoutPlanServiceError.rejected.isPermanent)
        XCTAssertFalse(WorkoutPlanServiceError.network.isPermanent)
        XCTAssertFalse(WorkoutPlanServiceError.unknown.isPermanent)
    }

    func testAdjustmentMessages() {
        XCTAssertNil(WorkoutPlanViewModel.adjustmentMessage(
            WorkoutAdjustment(direction: "up", adjustedCount: 0, healthMessage: nil)))
        XCTAssertEqual(WorkoutPlanViewModel.adjustmentMessage(
            WorkoutAdjustment(direction: "none", adjustedCount: 0, healthMessage: "Prudence")), "Prudence")
    }
}
