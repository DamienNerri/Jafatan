import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class OnboardingViewModelTests: XCTestCase {

    /// Enregistre les profils reçus du questionnaire ; peut simuler un échec.
    private final class SaveRecorder {
        struct SaveError: Error {}
        var saved: [UserProfile] = []
        var fail = false

        func save(_ profile: UserProfile) throws {
            if fail { throw SaveError() }
            saved.append(profile)
        }
    }

    private func filledViewModel(recorder: SaveRecorder = SaveRecorder()) -> OnboardingViewModel {
        filledViewModel(save: recorder.save)
    }

    private func filledViewModel(save: @escaping (UserProfile) throws -> Void) -> OnboardingViewModel {
        let viewModel = OnboardingViewModel(save: save)
        viewModel.sex = .male
        viewModel.ageText = "30"
        viewModel.weightText = "80"
        viewModel.heightText = "180"
        viewModel.activity = .moderate
        viewModel.goal = .loseWeight
        viewModel.pace = .moderate
        return viewModel
    }

    func testStartsOnFirstStepWithoutError() {
        let viewModel = OnboardingViewModel(save: { _ in })
        XCTAssertEqual(viewModel.step, .aboutYou)
        XCTAssertTrue(viewModel.isFirstStep)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.profile)
    }

    func testNextIsBlockedWhenAnswerMissing() {
        let viewModel = OnboardingViewModel(save: { _ in })
        viewModel.next()
        XCTAssertEqual(viewModel.step, .aboutYou)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testRejectsMinorWithClearMessage() {
        let viewModel = OnboardingViewModel(save: { _ in })
        viewModel.sex = .female
        viewModel.ageText = "16"
        viewModel.next()
        XCTAssertEqual(viewModel.step, .aboutYou)
        XCTAssertEqual(viewModel.errorMessage, "Ton âge doit être entre 18 et 100 ans : Jafatan est réservé aux adultes.")
    }

    func testRejectsOutOfRangeWeightAndHeight() {
        let viewModel = filledViewModel()
        viewModel.weightText = "12"
        XCTAssertEqual(viewModel.validationError(for: .measurements), "Ton poids doit être entre 30 et 300 kg.")
        viewModel.weightText = "80"
        viewModel.heightText = "260"
        XCTAssertEqual(viewModel.validationError(for: .measurements), "Ta taille doit être entre 120 et 230 cm.")
        viewModel.heightText = "abc"
        XCTAssertEqual(viewModel.validationError(for: .measurements), "Indique ta taille en cm, par exemple 178.")
    }

    func testAcceptsFrenchDecimalComma() {
        let viewModel = filledViewModel()
        viewModel.weightText = "72,5"
        XCTAssertNil(viewModel.validationError(for: .measurements))
        XCTAssertEqual(viewModel.profile?.body.weightKg, 72.5)
    }

    func testFixingTheAnswerClearsErrorAndAdvances() {
        let viewModel = OnboardingViewModel(save: { _ in })
        viewModel.next()
        XCTAssertNotNil(viewModel.errorMessage)
        viewModel.sex = .male
        viewModel.ageText = "30"
        viewModel.next()
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.step, .measurements)
    }

    func testWalksThroughAllStepsAndBack() {
        let viewModel = filledViewModel()
        for _ in 0..<(OnboardingViewModel.Step.allCases.count - 1) {
            viewModel.next()
        }
        XCTAssertEqual(viewModel.step, .summary)
        XCTAssertTrue(viewModel.isLastStep)
        XCTAssertEqual(viewModel.progress, 1, accuracy: 0.0001)
        viewModel.back()
        XCTAssertEqual(viewModel.step, .sportWeek)
        viewModel.back()
        XCTAssertEqual(viewModel.step, .sportLevel)
        viewModel.back()
        XCTAssertEqual(viewModel.step, .foodCooking)
        viewModel.back()
        XCTAssertEqual(viewModel.step, .foodDiet)
        viewModel.back()
        XCTAssertEqual(viewModel.step, .pace)
    }

    func testFoodStepsComeBeforeSummary() {
        let steps = OnboardingViewModel.Step.allCases
        XCTAssertEqual(Array(steps.suffix(5)), [.foodDiet, .foodCooking, .sportLevel, .sportWeek, .summary])
    }

    func testSportStepsHaveValidDefaults() {
        let viewModel = filledViewModel()
        XCTAssertNil(viewModel.validationError(for: .sportLevel))
        XCTAssertNil(viewModel.validationError(for: .sportWeek))
        let sport = viewModel.profile?.sport
        XCTAssertEqual(sport?.level, .beginner)
        XCTAssertEqual(sport?.sessionsPerWeek, 3)
        XCTAssertEqual(sport?.sessionMinutes, 45)
        XCTAssertEqual(sport?.equipment, [.bodyweight])
        XCTAssertEqual(sport?.fixedActivities, [])
    }

    func testInvalidSportValuesBlockTheirStepWithClearMessage() {
        let viewModel = filledViewModel()
        for _ in 0..<OnboardingViewModel.Step.sportLevel.rawValue {
            viewModel.next()
        }
        XCTAssertEqual(viewModel.step, .sportLevel)

        viewModel.sport.sessionsPerWeek = 8
        XCTAssertEqual(viewModel.validationError(for: .sportLevel), "Choisis entre 1 et 7 séances par semaine.")
        XCTAssertNil(viewModel.validationError(for: .sportWeek))
        viewModel.next()
        XCTAssertEqual(viewModel.step, .sportLevel)
        XCTAssertEqual(viewModel.errorMessage, "Choisis entre 1 et 7 séances par semaine.")
        XCTAssertNil(viewModel.profile)

        viewModel.sport.sessionsPerWeek = 3
        viewModel.next()
        XCTAssertEqual(viewModel.step, .sportWeek)

        viewModel.sport.toggle(.bodyweight)
        XCTAssertEqual(
            viewModel.validationError(for: .sportWeek),
            "Choisis au moins un équipement : le poids du corps, ça compte !"
        )
        XCTAssertNil(viewModel.validationError(for: .sportLevel))
        viewModel.next()
        XCTAssertEqual(viewModel.step, .sportWeek)
    }

    func testFinishSavesSportPreferences() throws {
        let recorder = SaveRecorder()
        let viewModel = filledViewModel(recorder: recorder)
        viewModel.sport.level = .advanced
        viewModel.sport.sessionsPerWeek = 5
        viewModel.sport.toggle(.fullGym)
        viewModel.sport.newActivityWeekday = .tuesday
        viewModel.sport.newActivityName = "Piscine"
        viewModel.sport.newActivityMinutes = 60
        viewModel.sport.addFixedActivity()

        let saved = try XCTUnwrap(viewModel.finish())
        let sport = try XCTUnwrap(saved.sport)
        XCTAssertEqual(sport.level, .advanced)
        XCTAssertEqual(sport.sessionsPerWeek, 5)
        XCTAssertEqual(sport.equipment, [.fullGym, .bodyweight])
        XCTAssertEqual(sport.fixedActivities, [try FixedActivity(weekday: .tuesday, name: "Piscine", minutes: 60)])
        XCTAssertEqual(recorder.saved, [saved])
    }

    func testFoodStepsHaveValidDefaults() {
        let viewModel = filledViewModel()
        XCTAssertNil(viewModel.validationError(for: .foodDiet))
        XCTAssertNil(viewModel.validationError(for: .foodCooking))
        XCTAssertEqual(viewModel.profile?.food?.diet, .omnivore)
        XCTAssertEqual(viewModel.profile?.food?.mealsPerDay, 3)
        XCTAssertEqual(viewModel.profile?.food?.maxCookingMinutes, 30)
        XCTAssertEqual(viewModel.profile?.food?.budget, .normal)
        XCTAssertEqual(viewModel.profile?.food?.batchCooking, false)
    }

    func testAbsurdCookingValuesBlockTheStepWithClearMessage() {
        let viewModel = filledViewModel()
        viewModel.food.mealsPerDay = 0
        XCTAssertEqual(viewModel.validationError(for: .foodCooking), "Choisis entre 3 et 5 repas par jour.")
        XCTAssertNil(viewModel.validationError(for: .foodDiet))
        XCTAssertNil(viewModel.profile)

        viewModel.food.mealsPerDay = 3
        viewModel.food.maxCookingMinutes = -10
        XCTAssertEqual(
            viewModel.validationError(for: .foodCooking),
            "Ton temps de cuisine doit être entre 1 et 240 minutes par repas."
        )
    }

    func testFinishSavesFoodPreferences() throws {
        let recorder = SaveRecorder()
        let viewModel = filledViewModel(recorder: recorder)
        viewModel.food.diet = .vegan
        viewModel.food.toggle(.sesame)
        viewModel.food.newRefusedFood = "Olives"
        viewModel.food.addRefusedFood()
        viewModel.food.mealsPerDay = 5
        viewModel.food.batchCooking = true

        let saved = try XCTUnwrap(viewModel.finish())
        let food = try XCTUnwrap(saved.food)
        XCTAssertEqual(food.diet, .vegan)
        XCTAssertEqual(food.allergens, [.sesame])
        XCTAssertEqual(food.refusedFoods, ["Olives"])
        XCTAssertEqual(food.mealsPerDay, 5)
        XCTAssertTrue(food.batchCooking)
        XCTAssertEqual(recorder.saved, [saved])
    }

    func testSummaryTargetsMatchJafatanCore() throws {
        let viewModel = filledViewModel()
        let body = try BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate)
        XCTAssertEqual(viewModel.targets, NutritionCalculator.targets(body, goal: .loseWeight, pace: .moderate))
    }

    func testFinishSavesProfile() {
        let recorder = SaveRecorder()
        let viewModel = filledViewModel(recorder: recorder)
        let saved = viewModel.finish()
        XCTAssertNotNil(saved)
        XCTAssertEqual(recorder.saved, [saved].compactMap { $0 })
    }

    func testFinishReportsSaveFailure() {
        let recorder = SaveRecorder()
        recorder.fail = true
        let viewModel = filledViewModel(recorder: recorder)
        XCTAssertNil(viewModel.finish())
        XCTAssertEqual(viewModel.errorMessage, "Oups, impossible d'enregistrer ton profil. Réessaie !")
    }

    func testFinishRefusesIncompleteProfile() {
        let recorder = SaveRecorder()
        let viewModel = filledViewModel(recorder: recorder)
        viewModel.pace = nil
        XCTAssertNil(viewModel.finish())
        XCTAssertTrue(recorder.saved.isEmpty)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testFinishSucceedsWithoutNetwork() async throws {
        let user = AuthUser(id: UUID())
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore()
        remote.isOffline = true
        let root = RootViewModel(store: store, remote: remote, auth: FakeAuthService(storedUser: user))
        await root.restoreSession()

        let viewModel = filledViewModel(save: { try root.saveLocally($0) })
        let saved = try XCTUnwrap(viewModel.finish())

        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(store.stored?.profile, saved)
        XCTAssertEqual(store.stored?.ownerId, user.id)
        XCTAssertEqual(store.stored?.pendingUpload, true)
    }

    func testPrefillsFromExistingProfile() {
        let existing = Fixtures.profile(goal: .gainMass, pace: .slow, food: Fixtures.food(), sport: Fixtures.sport())
        let viewModel = OnboardingViewModel(save: { _ in }, existing: existing)
        XCTAssertEqual(viewModel.ageText, "30")
        XCTAssertEqual(viewModel.weightText, "80")
        XCTAssertEqual(viewModel.food.diet, .vegetarian)
        XCTAssertEqual(viewModel.sport.level, .intermediate)
        XCTAssertEqual(viewModel.profile, existing)
    }
}
