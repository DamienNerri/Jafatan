import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class WorkoutPlanViewModelTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!
    /// Nouvelle horloge pour chaque test (XCTest crée une instance par test) : lundi 21 décembre, midi.
    private let clock = FakeClock(MealFixtures.mondayNoon)

    private func makeViewModel(
        service: WorkoutPlanService? = FakeWorkoutPlanService(),
        store: InMemoryWorkoutPlanStore = InMemoryWorkoutPlanStore(),
        onNeedSportPreferences: @escaping () -> Void = {}
    ) -> WorkoutPlanViewModel {
        let clock = self.clock
        return WorkoutPlanViewModel(
            ownerId: owner,
            service: service,
            store: store,
            now: { clock.now },
            timeZone: utc,
            onNeedSportPreferences: onNeedSportPreferences
        )
    }

    // MARK: - Chargement

    func testNoPlanShowsGenerateCard() async {
        let viewModel = makeViewModel()
        await viewModel.load()
        XCTAssertNil(viewModel.plan)
        XCTAssertEqual(viewModel.todayWorkout, .noPlan)
        XCTAssertTrue(viewModel.dayModels.isEmpty)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testLoadShowsWeekAndCachesIt() async {
        let service = FakeWorkoutPlanService(stored: WorkoutFixtures.plan())
        let store = InMemoryWorkoutPlanStore()
        let viewModel = makeViewModel(service: service, store: store)
        await viewModel.load()

        XCTAssertEqual(service.planCalls, [WorkoutFixtures.monday])
        XCTAssertEqual(viewModel.plan?.id, 7)
        XCTAssertEqual(store.stored?.ownerId, owner)
        XCTAssertEqual(viewModel.dayModels.count, 7)
        XCTAssertEqual(viewModel.dayModels[0].label, "Aujourd'hui · Lundi 21 décembre")
        XCTAssertEqual(viewModel.dayModels[1].workouts.first?.title, "Piscine")
        XCTAssertTrue(viewModel.dayModels[2].isRest)
    }

    func testTodayWorkoutOnHome() async {
        let viewModel = makeViewModel(service: FakeWorkoutPlanService(stored: WorkoutFixtures.plan()))
        await viewModel.load()
        XCTAssertEqual(viewModel.todayWorkout, .workouts([WorkoutFixtures.strength]))

        // Mercredi : jour de repos.
        clock.advance(2 * 24 * 3600)
        XCTAssertEqual(viewModel.todayWorkout, .rest)

        // Mardi : activité fixe, sans mode séance.
        clock.advance(-24 * 3600)
        guard case let .workouts(workouts) = viewModel.todayWorkout else {
            return XCTFail("Activité fixe attendue")
        }
        XCTAssertEqual(workouts.map(\.title), ["Piscine"])
        XCTAssertFalse(workouts[0].canStartSession)
    }

    func testOfflineShowsCachedPlan() async {
        let service = FakeWorkoutPlanService()
        service.isOffline = true
        let store = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: owner))
        let viewModel = makeViewModel(service: service, store: store)
        XCTAssertEqual(viewModel.plan?.id, 7)

        await viewModel.load()
        XCTAssertEqual(viewModel.plan?.id, 7)
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.todayWorkout, .workouts([WorkoutFixtures.strength]))
    }

    func testCacheOfAnotherAccountIgnored() {
        let store = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: UUID()))
        let viewModel = makeViewModel(store: store)
        XCTAssertNil(viewModel.plan)
        XCTAssertEqual(viewModel.todayWorkout, .noPlan)
    }

    func testPlanOfPreviousWeekNotShown() async {
        let lastWeek = WorkoutFixtures.plan(id: 3, weekStart: WorkoutFixtures.monday.adding(days: -7))
        let store = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: owner, plan: lastWeek))
        let viewModel = makeViewModel(store: store)
        XCTAssertNil(viewModel.plan)
        await viewModel.load()
        // Rien en attente : l'ancien programme est oublié.
        XCTAssertNil(store.stored)
    }

    // MARK: - Génération

    func testGenerateSuccess() async {
        let service = FakeWorkoutPlanService()
        service.planAfterGenerate = WorkoutFixtures.plan()
        let viewModel = makeViewModel(service: service)
        await viewModel.generate()

        XCTAssertEqual(service.generateCalls, [WorkoutFixtures.monday])
        XCTAssertEqual(viewModel.plan?.id, 7)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.infoMessage)
        XCTAssertFalse(viewModel.isGenerating)
    }

    func testGenerateCappedShowsRestMessage() async {
        let service = FakeWorkoutPlanService()
        service.planAfterGenerate = WorkoutFixtures.plan()
        service.sessionsCapped = true
        let viewModel = makeViewModel(service: service)
        await viewModel.generate()
        XCTAssertEqual(viewModel.infoMessage, WorkoutPlanViewModel.cappedMessage)
        viewModel.dismissInfo()
        XCTAssertNil(viewModel.infoMessage)
    }

    func testGeneratePlanExistsReloads() async {
        let service = FakeWorkoutPlanService(stored: WorkoutFixtures.plan())
        service.generateError = .planExists
        let viewModel = makeViewModel(service: service)
        await viewModel.generate()
        XCTAssertEqual(viewModel.plan?.id, 7)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testGenerateSportPreferencesMissingOpensEditor() async {
        let service = FakeWorkoutPlanService()
        service.generateError = .sportPreferencesMissing
        var opened = 0
        let viewModel = makeViewModel(service: service, onNeedSportPreferences: { opened += 1 })
        await viewModel.generate()
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(viewModel.errorMessage, WorkoutPlanServiceError.sportPreferencesMissing.message)
        XCTAssertNil(viewModel.plan)
    }

    func testGenerateUnprocessableErrors() async {
        for error in [WorkoutPlanServiceError.noRestDay, .planInvalid, .profileMissing] {
            let service = FakeWorkoutPlanService()
            service.generateError = error
            let viewModel = makeViewModel(service: service)
            await viewModel.generate()
            XCTAssertEqual(viewModel.errorMessage, error.message)
            XCTAssertNil(viewModel.plan)
        }
    }

    func testGenerateAIUnavailable() async {
        let service = FakeWorkoutPlanService()
        service.generateError = .aiUnavailable
        let viewModel = makeViewModel(service: service)
        await viewModel.generate()
        XCTAssertEqual(viewModel.errorMessage, WorkoutPlanServiceError.aiUnavailable.message)
        XCTAssertFalse(viewModel.isGenerating)
        viewModel.dismissError()
        XCTAssertNil(viewModel.errorMessage)
    }

    func testGenerateWithoutNetwork() async {
        let service = FakeWorkoutPlanService()
        service.isOffline = true
        let viewModel = makeViewModel(service: service)
        await viewModel.generate()
        XCTAssertEqual(viewModel.errorMessage, WorkoutPlanServiceError.network.message)
        XCTAssertFalse(viewModel.isGenerating)

        let noService = makeViewModel(service: nil)
        await noService.generate()
        XCTAssertEqual(noService.errorMessage, WorkoutPlanServiceError.network.message)
    }

    func testServerCodesMapping() {
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("plan_exists"), .planExists)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("sport_preferences_missing"), .sportPreferencesMissing)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("no_rest_day"), .noRestDay)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("plan_invalid"), .planInvalid)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("profile_missing"), .profileMissing)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("profile_invalid"), .profileMissing)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode("ai_unavailable"), .aiUnavailable)
        XCTAssertEqual(WorkoutPlanServiceError.fromServerCode(nil), .unknown)
    }

    // MARK: - Saisies hors ligne

    func testSetRecordedOfflineIsQueuedThenSentOnReconnect() async {
        let service = FakeWorkoutPlanService(stored: WorkoutFixtures.plan())
        let store = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: owner))
        let viewModel = makeViewModel(service: service, store: store)
        service.isOffline = true

        let set = WorkoutFixtures.set(11, 1, reps: 10, load: 16)
        await viewModel.record(set)
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertEqual(viewModel.pendingCount, 1)
        XCTAssertEqual(store.stored?.pendingSets, [set])
        XCTAssertEqual(viewModel.plan?.doneSets, [set])
        XCTAssertTrue(service.savedSets.isEmpty)

        // Retour du réseau : la file part avant la relecture du programme, puis est vidée.
        service.isOffline = false
        await viewModel.load()
        XCTAssertEqual(service.savedSets, [set])
        XCTAssertEqual(viewModel.pendingCount, 0)
        XCTAssertEqual(store.stored?.pendingSets, [])
        XCTAssertFalse(viewModel.isOffline)
        XCTAssertEqual(viewModel.plan?.doneSets, [set])
    }

    func testPendingKeptWhenServerStillUnreachable() async {
        let service = FakeWorkoutPlanService(stored: WorkoutFixtures.plan())
        service.isOffline = true
        let set = WorkoutFixtures.set(11, 1, reps: 10, load: 16)
        let store = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: owner, pendingSets: [set]))
        let viewModel = makeViewModel(service: service, store: store)
        await viewModel.load()
        XCTAssertEqual(viewModel.pendingCount, 1)
        // Le programme n'est pas relu : la saisie locale n'est pas écrasée.
        XCTAssertTrue(service.planCalls.isEmpty)
        XCTAssertEqual(viewModel.plan?.doneSets, [set])
    }

    func testMarkDoneSentAndShown() async {
        let service = FakeWorkoutPlanService(stored: WorkoutFixtures.plan())
        let store = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: owner))
        let viewModel = makeViewModel(service: service, store: store)
        await viewModel.markDone(workoutId: 1)
        XCTAssertEqual(service.doneWorkouts, [1])
        XCTAssertEqual(viewModel.plan?.workout(id: 1)?.status, .done)
        XCTAssertEqual(viewModel.pendingCount, 0)
    }

    // MARK: - Textes

    func testSummaries() {
        XCTAssertEqual(WorkoutPlanViewModel.summary(WorkoutFixtures.strength), "Renforcement · 45 min · 2 exercices")
        XCTAssertEqual(WorkoutPlanViewModel.summary(WorkoutFixtures.swimming), "Activité fixe · 60 min")
        XCTAssertEqual(WorkoutPlanViewModel.exerciseDetail(WorkoutFixtures.squat), "2 × 10 · 16 kg · repos 1 min 30")
        XCTAssertEqual(WorkoutPlanViewModel.exerciseDetail(WorkoutFixtures.pushUp), "1 × 12 · poids du corps · repos 1 min")
        XCTAssertEqual(WorkoutPlanViewModel.restLabel(45), "45 s")
        XCTAssertEqual(WorkoutPlanViewModel.restLabel(65), "1 min 05")
        XCTAssertEqual(WorkoutPlanViewModel.statusText(WorkoutFixtures.strength.with(status: .done)), "Faite ✓")
        XCTAssertNil(WorkoutPlanViewModel.statusText(WorkoutFixtures.strength))
    }

    func testSessionOnlyForGeneratedWorkouts() async {
        let viewModel = makeViewModel(service: FakeWorkoutPlanService(stored: WorkoutFixtures.plan()))
        await viewModel.load()
        let screen = FakeScreenAwake()
        let notifications = FakeTimerNotifications()
        XCTAssertNotNil(viewModel.sessionViewModel(for: WorkoutFixtures.strength, screen: screen, notifications: notifications))
        XCTAssertNil(viewModel.sessionViewModel(for: WorkoutFixtures.swimming, screen: screen, notifications: notifications))
    }
}
