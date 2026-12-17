import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class WorkoutSessionViewModelTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!
    /// Nouvelle horloge pour chaque test : lundi 21 décembre, midi.
    private let clock = FakeClock(MealFixtures.mondayNoon)

    private struct Setup {
        let session: WorkoutSessionViewModel
        let plan: WorkoutPlanViewModel
        let service: FakeWorkoutPlanService
        let store: InMemoryWorkoutPlanStore
        let screen: FakeScreenAwake
        let notifications: FakeTimerNotifications
    }

    private func makeSetup(
        doneSets: [DoneSet] = [],
        offline: Bool = false,
        screen: FakeScreenAwake? = nil,
        notifications: FakeTimerNotifications? = nil
    ) -> Setup {
        let clock = self.clock
        let screen = screen ?? FakeScreenAwake()
        let notifications = notifications ?? FakeTimerNotifications()
        let service = FakeWorkoutPlanService(stored: WorkoutFixtures.plan(doneSets: doneSets))
        service.isOffline = offline
        let store = InMemoryWorkoutPlanStore(
            stored: WorkoutFixtures.cached(owner: owner, plan: WorkoutFixtures.plan(doneSets: doneSets)))
        let plan = WorkoutPlanViewModel(ownerId: owner, service: service, store: store,
                                        now: { clock.now }, timeZone: utc)
        let session = plan.sessionViewModel(for: WorkoutFixtures.strength, screen: screen,
                                            notifications: notifications)!
        return Setup(session: session, plan: plan, service: service, store: store,
                     screen: screen, notifications: notifications)
    }

    // MARK: - Progression

    func testStartsOnFirstSetWithPlannedValues() {
        let session = makeSetup().session
        XCTAssertEqual(session.currentExercise?.exerciseName, "Squat goblet")
        XCTAssertEqual(session.currentSetNumber, 1)
        XCTAssertEqual(session.progressText, "Exercice 1 sur 2 · Série 1 sur 2")
        XCTAssertEqual(session.repsText, "10")
        XCTAssertEqual(session.loadText, "16")
        XCTAssertFalse(session.isFinished)
        XCTAssertTrue(session.canGoToNextExercise)
    }

    func testNextSetNextExerciseThenFinish() async {
        let setup = makeSetup()
        let session = setup.session

        // Série suivante, préremplie avec la saisie précédente.
        session.repsText = "9"
        session.loadText = "17,5"
        await session.completeSet()
        XCTAssertEqual(session.currentSetNumber, 2)
        XCTAssertTrue(session.isSetDone(1))
        XCTAssertEqual(session.doneText(setNumber: 1), "9 × 17,5 kg")
        XCTAssertEqual(session.repsText, "9")
        XCTAssertEqual(session.loadText, "17,5")

        // Exercice suivant, prérempli avec ses valeurs prévues (poids du corps).
        await session.completeSet()
        XCTAssertEqual(session.currentExercise?.exerciseName, "Pompes")
        XCTAssertEqual(session.repsText, "12")
        XCTAssertEqual(session.loadText, "")
        XCTAssertFalse(session.canGoToNextExercise)

        // Fin : séance marquée faite, séries enregistrées et envoyées.
        await session.completeSet()
        XCTAssertTrue(session.isFinished)
        XCTAssertEqual(setup.service.savedSets.count, 3)
        XCTAssertEqual(setup.service.savedSets.last, WorkoutFixtures.set(12, 1, reps: 12, load: nil))
        XCTAssertEqual(setup.service.doneWorkouts, [1])
        XCTAssertEqual(setup.plan.plan?.workout(id: 1)?.status, .done)
        XCTAssertEqual(setup.plan.pendingCount, 0)
    }

    func testNextExerciseSkipsRemainingSets() {
        let session = makeSetup().session
        session.nextExercise()
        XCTAssertEqual(session.currentExercise?.exerciseName, "Pompes")
        XCTAssertEqual(session.currentSetNumber, 1)
        // Dernier exercice : pas d'exercice suivant.
        session.nextExercise()
        XCTAssertEqual(session.currentExercise?.exerciseName, "Pompes")
        XCTAssertFalse(session.isFinished)
    }

    func testResumesAfterSetsAlreadyDone() {
        let done = [WorkoutFixtures.set(11, 1, reps: 8, load: 18)]
        let session = makeSetup(doneSets: done).session
        XCTAssertEqual(session.currentSetNumber, 2)
        XCTAssertEqual(session.repsText, "8")
        XCTAssertEqual(session.loadText, "18")
    }

    // MARK: - Saisie

    func testAbsurdInputRefusedAndNothingQueued() async {
        let setup = makeSetup()
        let session = setup.session
        session.repsText = "101"
        await session.completeSet()
        XCTAssertEqual(session.inputError, WorkoutSetInputError.repsInvalid.errorDescription)
        XCTAssertEqual(session.currentSetNumber, 1)
        XCTAssertEqual(setup.plan.pendingCount, 0)
        XCTAssertTrue(setup.service.savedSets.isEmpty)
        XCTAssertFalse(session.isResting)

        session.repsText = "10"
        session.loadText = "500,5"
        await session.completeSet()
        XCTAssertEqual(session.inputError, WorkoutSetInputError.loadInvalid.errorDescription)
        XCTAssertTrue(setup.service.savedSets.isEmpty)

        session.loadText = "-5"
        await session.completeSet()
        XCTAssertEqual(session.inputError, WorkoutSetInputError.loadInvalid.errorDescription)

        session.repsText = ""
        session.loadText = "16"
        await session.completeSet()
        XCTAssertEqual(session.inputError, WorkoutSetInputError.repsMissing.errorDescription)
        XCTAssertTrue(setup.service.savedSets.isEmpty)
        XCTAssertNil(setup.store.stored?.pendingSets.first)

        // Saisie corrigée : acceptée, l'erreur disparaît.
        session.repsText = "0"
        await session.completeSet()
        XCTAssertNil(session.inputError)
        XCTAssertEqual(setup.service.savedSets, [WorkoutFixtures.set(11, 1, reps: 0, load: 16)])
    }

    func testOfflineSetQueuedThenSentOnReconnect() async {
        let setup = makeSetup(offline: true)
        await setup.session.completeSet()
        XCTAssertEqual(setup.plan.pendingCount, 1)
        XCTAssertEqual(setup.store.stored?.pendingSets, [WorkoutFixtures.set(11, 1, reps: 10, load: 16)])
        XCTAssertTrue(setup.service.savedSets.isEmpty)
        XCTAssertEqual(setup.session.currentSetNumber, 2)

        setup.service.isOffline = false
        await setup.plan.syncPending()
        XCTAssertEqual(setup.service.savedSets, [WorkoutFixtures.set(11, 1, reps: 10, load: 16)])
        XCTAssertEqual(setup.plan.pendingCount, 0)
    }

    // MARK: - Minuteur de repos et écran allumé

    func testRestTimerScheduledOnSetAndCancelledOnExit() async {
        let setup = makeSetup()
        let session = setup.session
        session.start()
        await session.completeSet()

        XCTAssertTrue(session.isResting)
        XCTAssertEqual(session.restText(at: clock.now), "1:30")
        XCTAssertEqual(setup.notifications.scheduled.count, 1)
        XCTAssertEqual(setup.notifications.scheduled.first?.id, WorkoutSessionViewModel.restNotificationId)
        XCTAssertEqual(setup.notifications.scheduled.first?.after, 90)

        clock.advance(90)
        XCTAssertTrue(session.isRestFinished(at: clock.now))
        XCTAssertEqual(session.restText(at: clock.now), WorkoutSessionViewModel.restDoneText)

        session.stop()
        XCTAssertFalse(session.isResting)
        XCTAssertEqual(setup.notifications.cancelled, [WorkoutSessionViewModel.restNotificationId])
    }

    func testSkipRestCancelsNotification() async {
        let setup = makeSetup()
        await setup.session.completeSet()
        setup.session.skipRest()
        XCTAssertFalse(setup.session.isResting)
        XCTAssertEqual(setup.notifications.cancelled, [WorkoutSessionViewModel.restNotificationId])
    }

    func testRestPermissionExplanationThenSchedule() async {
        let notifications = FakeTimerNotifications(status: .notDetermined, grants: true)
        let setup = makeSetup(notifications: notifications)
        await setup.session.completeSet()
        XCTAssertTrue(setup.session.showsPermissionExplanation)
        XCTAssertTrue(notifications.scheduled.isEmpty)

        await setup.session.confirmPermission()
        XCTAssertFalse(setup.session.showsPermissionExplanation)
        XCTAssertEqual(notifications.requestCount, 1)
        XCTAssertEqual(notifications.scheduled.count, 1)
    }

    func testRestDeniedShowsNotice() async {
        let notifications = FakeTimerNotifications(status: .denied)
        let setup = makeSetup(notifications: notifications)
        await setup.session.completeSet()
        XCTAssertTrue(setup.session.isResting)
        XCTAssertEqual(setup.session.notice, WorkoutSessionViewModel.deniedNotice)
        XCTAssertTrue(notifications.scheduled.isEmpty)
    }

    func testScreenStaysAwakeDuringSessionOnly() async {
        let screen = FakeScreenAwake(isIdleTimerDisabled: false)
        let setup = makeSetup(screen: screen)
        setup.session.start()
        XCTAssertTrue(screen.isIdleTimerDisabled)
        setup.session.start()
        XCTAssertEqual(screen.writes, [true])

        setup.session.stop()
        XCTAssertFalse(screen.isIdleTimerDisabled)
        setup.session.stop()
        XCTAssertEqual(screen.writes, [true, false])
    }

    func testFinishRestoresScreenAndCancelsRest() async {
        let screen = FakeScreenAwake(isIdleTimerDisabled: false)
        let setup = makeSetup(screen: screen)
        let session = setup.session
        session.start()
        await session.completeSet()
        await session.completeSet()
        XCTAssertTrue(session.isResting)
        await session.completeSet()

        XCTAssertTrue(session.isFinished)
        XCTAssertFalse(session.isResting)
        XCTAssertFalse(screen.isIdleTimerDisabled)
        XCTAssertTrue(setup.notifications.cancelled.contains(WorkoutSessionViewModel.restNotificationId))
    }

    // MARK: - Fin de séance et ressenti (JAF-32)

    func testFinishEarlyOnLastExercise() async {
        let setup = makeSetup()
        let session = setup.session
        XCTAssertFalse(session.canFinishEarly)
        session.nextExercise()
        XCTAssertTrue(session.canFinishEarly)

        await session.finish()
        XCTAssertTrue(session.isFinished)
        XCTAssertFalse(session.canFinishEarly)
        XCTAssertEqual(setup.service.doneWorkouts, [1])
        // Une seule fois.
        await session.finish()
        XCTAssertEqual(setup.service.doneWorkouts, [1])

        let feedback = session.makeFeedbackViewModel()
        XCTAssertEqual(feedback.workout.id, 1)
        XCTAssertFalse(feedback.isSent)
    }

    func testDoubleTapOnCompleteSetIgnored() async {
        let setup = makeSetup()
        let session = setup.session
        setup.service.duringSaveSets = { await session.completeSet() }
        await session.completeSet()
        XCTAssertEqual(setup.service.savedSets, [WorkoutFixtures.set(11, 1, reps: 10, load: 16)])
        XCTAssertEqual(session.currentSetNumber, 2)
        XCTAssertFalse(session.isSaving)
    }
}
