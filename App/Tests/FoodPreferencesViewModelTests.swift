import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class FoodPreferencesViewModelTests: XCTestCase {

    /// Enregistre les préférences reçues ; peut simuler un échec.
    private final class SaveRecorder {
        struct SaveError: Error {}
        var saved: [FoodPreferences] = []
        var fail = false

        func save(_ preferences: FoodPreferences) throws {
            if fail { throw SaveError() }
            saved.append(preferences)
        }
    }

    func testStartsWithValidDefaults() {
        let viewModel = FoodPreferencesViewModel()
        XCTAssertEqual(viewModel.diet, .omnivore)
        XCTAssertEqual(viewModel.mealsPerDay, 3)
        XCTAssertEqual(viewModel.maxCookingMinutes, 30)
        XCTAssertEqual(viewModel.budget, .normal)
        XCTAssertFalse(viewModel.batchCooking)
        XCTAssertNil(viewModel.validationError)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNotNil(viewModel.preferences)
    }

    func testPrefillsFromExistingPreferences() {
        let existing = Fixtures.food()
        let viewModel = FoodPreferencesViewModel(existing: existing)
        XCTAssertEqual(viewModel.diet, .vegetarian)
        XCTAssertEqual(viewModel.refusedFoods, ["brocoli"])
        XCTAssertEqual(viewModel.allergens, [.peanuts])
        XCTAssertEqual(viewModel.preferences, existing)
    }

    func testRejectsAbsurdValuesWithClearMessage() {
        let recorder = SaveRecorder()
        let viewModel = FoodPreferencesViewModel(save: recorder.save)

        viewModel.mealsPerDay = 0
        XCTAssertNil(viewModel.submit())
        XCTAssertEqual(viewModel.errorMessage, "Choisis entre 3 et 5 repas par jour.")

        viewModel.mealsPerDay = 3
        viewModel.maxCookingMinutes = -5
        XCTAssertNil(viewModel.submit())
        XCTAssertEqual(viewModel.errorMessage, "Ton temps de cuisine doit être entre 1 et 240 minutes par repas.")
        XCTAssertEqual(viewModel.cookingStepError, viewModel.errorMessage)
        XCTAssertNil(viewModel.dietStepError)

        XCTAssertTrue(recorder.saved.isEmpty)
    }

    func testTooLongFreeTextIsRefused() {
        let viewModel = FoodPreferencesViewModel()
        viewModel.otherIntolerances = String(repeating: "a", count: 201)
        XCTAssertEqual(viewModel.dietStepError, "Résume tes autres intolérances en 200 caractères maximum.")
        XCTAssertNil(viewModel.cookingStepError)
    }

    func testAddingRefusedFoodsTrimsAndIgnoresDuplicates() {
        let viewModel = FoodPreferencesViewModel()
        viewModel.newRefusedFood = "  Brocoli "
        viewModel.addRefusedFood()
        XCTAssertEqual(viewModel.refusedFoods, ["Brocoli"])
        XCTAssertEqual(viewModel.newRefusedFood, "")

        viewModel.newRefusedFood = "brocoli"
        viewModel.addRefusedFood()
        XCTAssertEqual(viewModel.refusedFoods, ["Brocoli"])

        viewModel.newRefusedFood = "   "
        viewModel.addRefusedFood()
        XCTAssertEqual(viewModel.refusedFoods, ["Brocoli"])

        viewModel.removeRefusedFood("Brocoli")
        XCTAssertEqual(viewModel.refusedFoods, [])
    }

    func testTooLongRefusedFoodShowsMessageAndIsNotAdded() {
        let viewModel = FoodPreferencesViewModel()
        viewModel.newRefusedFood = String(repeating: "x", count: 51)
        viewModel.addRefusedFood()
        XCTAssertEqual(viewModel.refusedFoods, [])
        XCTAssertEqual(viewModel.refusedFoodError, "Un aliment refusé tient en 50 caractères maximum.")
    }

    func testToggleAllergen() {
        let viewModel = FoodPreferencesViewModel()
        viewModel.toggle(.gluten)
        viewModel.toggle(.milk)
        viewModel.toggle(.gluten)
        XCTAssertEqual(viewModel.preferences?.allergens, [.milk])
    }

    func testSubmitCallsSave() throws {
        let recorder = SaveRecorder()
        let viewModel = FoodPreferencesViewModel(save: recorder.save)
        viewModel.diet = .pescatarian
        viewModel.budget = .generous
        let saved = try XCTUnwrap(viewModel.submit())
        XCTAssertEqual(recorder.saved, [saved])
        XCTAssertEqual(saved.diet, .pescatarian)
        XCTAssertEqual(saved.budget, .generous)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testSubmitReportsSaveFailure() {
        let recorder = SaveRecorder()
        recorder.fail = true
        let viewModel = FoodPreferencesViewModel(save: recorder.save)
        XCTAssertNil(viewModel.submit())
        XCTAssertEqual(viewModel.errorMessage, "Oups, impossible d'enregistrer tes préférences. Réessaie !")
    }

    // MARK: - Depuis l'accueil

    func testSavingFromHomeKeepsProfileAndSyncs() async throws {
        let user = AuthUser(id: UUID())
        let profile = Fixtures.profile()
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore(row: Fixtures.row(profile, owner: user.id, updatedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        let root = RootViewModel(store: store, remote: remote, auth: FakeAuthService(storedUser: user))
        await root.restoreSession()
        XCTAssertNil(root.profile?.food)

        root.isEditingFood = true
        let viewModel = FoodPreferencesViewModel(existing: root.profile?.food, save: { try root.saveFoodLocally($0) })
        viewModel.diet = .vegan
        let saved = try XCTUnwrap(viewModel.submit())
        XCTAssertEqual(store.stored?.profile.food, saved)
        XCTAssertEqual(store.stored?.pendingUpload, true)

        await root.didSaveFood()

        XCTAssertFalse(root.isEditingFood)
        XCTAssertEqual(root.profile, profile.with(food: saved))
        XCTAssertEqual(remote.upsertedRows.last?.foodPreferences, FoodPreferencesColumn.value(saved))
        XCTAssertEqual(store.stored?.pendingUpload, false)
        XCTAssertEqual(store.stored?.profile.food, saved)
    }

    func testSavingFromHomeWithoutProfileFails() {
        let root = RootViewModel(store: InMemoryProfileStore(), remote: nil, auth: nil)
        let viewModel = FoodPreferencesViewModel(save: { try root.saveFoodLocally($0) })
        XCTAssertNil(viewModel.submit())
        XCTAssertNotNil(viewModel.errorMessage)
    }
}
