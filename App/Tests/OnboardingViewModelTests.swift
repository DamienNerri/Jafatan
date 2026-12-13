import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class OnboardingViewModelTests: XCTestCase {

    private func filledViewModel(store: ProfileStore = InMemoryProfileStore()) -> OnboardingViewModel {
        let viewModel = OnboardingViewModel(store: store)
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
        let viewModel = OnboardingViewModel(store: InMemoryProfileStore())
        XCTAssertEqual(viewModel.step, .aboutYou)
        XCTAssertTrue(viewModel.isFirstStep)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.profile)
    }

    func testNextIsBlockedWhenAnswerMissing() {
        let viewModel = OnboardingViewModel(store: InMemoryProfileStore())
        viewModel.next()
        XCTAssertEqual(viewModel.step, .aboutYou)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testRejectsMinorWithClearMessage() {
        let viewModel = OnboardingViewModel(store: InMemoryProfileStore())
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
        let viewModel = OnboardingViewModel(store: InMemoryProfileStore())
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
        XCTAssertEqual(viewModel.step, .pace)
    }

    func testSummaryTargetsMatchJafatanCore() throws {
        let viewModel = filledViewModel()
        let body = try BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate)
        XCTAssertEqual(viewModel.targets, NutritionCalculator.targets(body, goal: .loseWeight, pace: .moderate))
    }

    func testFinishSavesProfile() {
        let store = InMemoryProfileStore()
        let viewModel = filledViewModel(store: store)
        let saved = viewModel.finish()
        XCTAssertNotNil(saved)
        XCTAssertEqual(store.stored, saved)
        XCTAssertEqual(store.saveCount, 1)
    }

    func testFinishReportsSaveFailure() {
        let store = InMemoryProfileStore()
        store.failOnSave = true
        let viewModel = filledViewModel(store: store)
        XCTAssertNil(viewModel.finish())
        XCTAssertEqual(viewModel.errorMessage, "Oups, impossible d'enregistrer ton profil. Réessaie !")
    }

    func testFinishRefusesIncompleteProfile() {
        let store = InMemoryProfileStore()
        let viewModel = filledViewModel(store: store)
        viewModel.pace = nil
        XCTAssertNil(viewModel.finish())
        XCTAssertNil(store.stored)
        XCTAssertNotNil(viewModel.errorMessage)
    }

    func testPrefillsFromExistingProfile() {
        let existing = Fixtures.profile(goal: .gainMass, pace: .slow)
        let viewModel = OnboardingViewModel(store: InMemoryProfileStore(), existing: existing)
        XCTAssertEqual(viewModel.ageText, "30")
        XCTAssertEqual(viewModel.weightText, "80")
        XCTAssertEqual(viewModel.profile, existing)
    }

    func testProfileSurvivesRestartWithFileStore() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanTests-\(UUID().uuidString)/profile.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let viewModel = filledViewModel(store: FileProfileStore(fileURL: url))
        let saved = try XCTUnwrap(viewModel.finish())

        // Nouveau lancement : un nouveau RootViewModel relit le fichier.
        let root = RootViewModel(store: FileProfileStore(fileURL: url), auth: FakeAuthService())
        root.load()
        XCTAssertEqual(root.profile, saved)
    }
}
