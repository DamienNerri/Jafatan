import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class MealPlanViewModelTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!

    private func makeViewModel(
        profile: UserProfile = Fixtures.profile(food: Fixtures.food()),
        service: MealPlanService?,
        store: InMemoryMealPlanStore = InMemoryMealPlanStore(),
        onNeedFoodPreferences: @escaping (String) -> Void = { _ in }
    ) -> MealPlanViewModel {
        MealPlanViewModel(
            profile: profile,
            ownerId: owner,
            service: service,
            store: store,
            now: { MealFixtures.mondayNoon },
            timeZone: utc,
            onNeedFoodPreferences: onNeedFoodPreferences
        )
    }

    private func cached(_ plan: StoredMealPlan, owner: UUID? = nil) -> CachedMealPlan {
        CachedMealPlan(ownerId: owner ?? self.owner, plan: plan, savedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    // MARK: - Chargement

    func testStartsIdleWithoutCache() {
        let viewModel = makeViewModel(service: FakeMealPlanService())
        XCTAssertEqual(viewModel.state, .idle)
        XCTAssertNil(viewModel.plan)
    }

    func testLoadShowsServerPlanAndCachesIt() async {
        let plan = MealFixtures.plan()
        let store = InMemoryMealPlanStore()
        let viewModel = makeViewModel(service: FakeMealPlanService(latest: plan), store: store)

        await viewModel.load()

        XCTAssertEqual(viewModel.state, .loaded(plan))
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertFalse(viewModel.isOffline)
        XCTAssertEqual(store.stored?.plan, plan)
        XCTAssertEqual(store.stored?.ownerId, owner)
    }

    func testOfflineWithCacheShowsCachedPlan() async {
        let plan = MealFixtures.plan()
        let service = FakeMealPlanService()
        service.latestError = .network
        let viewModel = makeViewModel(service: service, store: InMemoryMealPlanStore(stored: cached(plan)))

        // Le cache est affiché avant même la réponse du serveur.
        XCTAssertEqual(viewModel.state, .loaded(plan))
        await viewModel.load()

        XCTAssertEqual(viewModel.state, .loaded(plan))
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testCacheOfAnotherAccountIsIgnored() async {
        let service = FakeMealPlanService()
        service.latestError = .network
        let store = InMemoryMealPlanStore(stored: cached(MealFixtures.plan(), owner: UUID()))
        let viewModel = makeViewModel(service: service, store: store)

        await viewModel.load()

        XCTAssertNil(viewModel.plan)
        XCTAssertEqual(viewModel.state, .failed(MealPlanServiceError.network.message))
    }

    func testWithoutServiceOnlyCacheIsUsed() async {
        let plan = MealFixtures.plan()
        let viewModel = makeViewModel(service: nil, store: InMemoryMealPlanStore(stored: cached(plan)))
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .loaded(plan))
    }

    // MARK: - Génération

    func testGenerateShowsAndCachesNewPlan() async {
        let plan = MealFixtures.plan(id: 7)
        let service = FakeMealPlanService()
        service.planAfterGenerate = plan
        let store = InMemoryMealPlanStore()
        let viewModel = makeViewModel(service: service, store: store)

        await viewModel.generate()

        XCTAssertEqual(service.generateCalls.count, 1)
        XCTAssertEqual(service.generateCalls.first?.start, MealFixtures.monday)
        XCTAssertEqual(service.generateCalls.first?.days, 7)
        XCTAssertEqual(viewModel.state, .loaded(plan))
        XCTAssertFalse(viewModel.isGenerating)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(store.stored?.plan, plan)
    }

    func testAIUnavailableShowsClearMessageAndKeepsCache() async {
        let plan = MealFixtures.plan()
        let service = FakeMealPlanService()
        service.generateError = .aiUnavailable
        let viewModel = makeViewModel(service: service, store: InMemoryMealPlanStore(stored: cached(plan)))

        await viewModel.generate()

        XCTAssertEqual(viewModel.errorMessage, MealPlanServiceError.aiUnavailable.message)
        XCTAssertEqual(viewModel.plan, plan)
        XCTAssertFalse(viewModel.isGenerating)
    }

    func testNetworkErrorWithoutPlanShowsFailedState() async {
        let service = FakeMealPlanService()
        service.generateError = .network
        let viewModel = makeViewModel(service: service)

        await viewModel.generate()

        XCTAssertEqual(viewModel.state, .failed(MealPlanServiceError.network.message))
    }

    func testMissingFoodPreferencesNeverCallsServiceAndRedirects() async {
        let service = FakeMealPlanService()
        service.planAfterGenerate = MealFixtures.plan()
        var messages: [String] = []
        let viewModel = makeViewModel(
            profile: Fixtures.profile(food: nil),
            service: service,
            onNeedFoodPreferences: { messages.append($0) }
        )

        await viewModel.generate()

        XCTAssertTrue(service.generateCalls.isEmpty)
        XCTAssertEqual(service.latestCount, 0)
        XCTAssertEqual(messages, ["Avant tes menus, dis-nous ce que tu manges et surtout tes allergies."])

        // Une fois les préférences remplies, la génération part.
        viewModel.update(Fixtures.profile(food: Fixtures.food()))
        await viewModel.generate()

        XCTAssertEqual(service.generateCalls.count, 1)
        XCTAssertEqual(messages.count, 1)
        XCTAssertNotNil(viewModel.plan)
    }

    func testMissingFoodPreferencesKeepsCachedPlanVisible() async {
        let plan = MealFixtures.plan()
        let viewModel = makeViewModel(
            profile: Fixtures.profile(food: nil),
            service: FakeMealPlanService(),
            store: InMemoryMealPlanStore(stored: cached(plan))
        )
        await viewModel.generate()
        XCTAssertEqual(viewModel.state, .loaded(plan))
    }

    func testServerFoodPreferencesMissingRedirects() async {
        let service = FakeMealPlanService()
        service.generateError = .foodPreferencesMissing
        var messages: [String] = []
        let viewModel = makeViewModel(service: service, onNeedFoodPreferences: { messages.append($0) })

        await viewModel.generate()

        XCTAssertEqual(messages, [MealPlanViewModel.foodPreferencesMessage])
        XCTAssertNil(viewModel.errorMessage)
    }

    // MARK: - Affichage (calculs en code)

    func testTodayTotalsMatchCoreCalculation() async throws {
        let plan = MealFixtures.plan()
        let viewModel = makeViewModel(service: FakeMealPlanService(latest: plan))
        await viewModel.load()

        let today = try XCTUnwrap(viewModel.todayModel)
        XCTAssertEqual(today.day, MealFixtures.monday)
        XCTAssertEqual(today.label, "Aujourd'hui · Lundi 21 décembre")
        XCTAssertEqual(today.meals.map { $0.meal.mealType }, [.breakfast, .lunch, .dinner])
        XCTAssertEqual(today.meals[1].values, try MealPlanCalculator.values(of: plan.meals[1], in: plan))
        XCTAssertEqual(today.meals[1].values?.kcal ?? 0, 375, accuracy: 1e-9)
        XCTAssertTrue(today.meals[2].isReplaced)

        let total = try XCTUnwrap(today.total)
        XCTAssertEqual(total, try MealPlanCalculator.dayTotal(MealFixtures.monday, in: plan))
        // 100 + 375 ; le dîner remplacé n'est pas compté.
        XCTAssertEqual(viewModel.totalText(total), "475 / \(viewModel.targetCalories) kcal")
    }

    func testWeekHasSevenDays() async {
        let viewModel = makeViewModel(service: FakeMealPlanService(latest: MealFixtures.plan()))
        await viewModel.load()
        let days = viewModel.dayModels
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days[1].label, "Mardi 22 décembre")
        XCTAssertEqual(days[1].meals.count, 1)
        XCTAssertTrue(days[3].meals.isEmpty)
    }

    func testPlanNotCoveringTodayHasNoTodayModel() async {
        let lastWeek = MealFixtures.monday.adding(days: -7)
        let viewModel = makeViewModel(service: FakeMealPlanService(latest: MealFixtures.plan(start: lastWeek)))
        await viewModel.load()
        XCTAssertNotNil(viewModel.plan)
        XCTAssertNil(viewModel.todayModel)
    }

    func testMissingFoodShowsNoValuesWithoutCrash() async {
        let base = MealFixtures.plan()
        let broken = StoredMealPlan(id: base.id, startDate: base.startDate, days: base.days,
                                    meals: base.meals, recipes: base.recipes, foods: [MealFixtures.rice])
        let viewModel = makeViewModel(service: FakeMealPlanService(latest: broken))
        await viewModel.load()
        XCTAssertNil(viewModel.todayModel?.meals[0].values)
        XCTAssertNil(viewModel.todayModel?.total)
    }

    func testGapText() {
        let viewModel = makeViewModel(service: nil)
        let target = Double(viewModel.targetCalories)
        XCTAssertEqual(viewModel.gapText(NutritionValues(kcal: target - 20, proteinG: 0, carbsG: 0, fatG: 0)),
                       "Pile dans ta cible, bravo !")
        XCTAssertEqual(viewModel.gapText(NutritionValues(kcal: target - 200, proteinG: 0, carbsG: 0, fatG: 0)),
                       "200 kcal sous ta cible")
        XCTAssertEqual(viewModel.gapText(NutritionValues(kcal: target + 120, proteinG: 0, carbsG: 0, fatG: 0)),
                       "120 kcal au-dessus de ta cible")
    }
}

@MainActor
final class RecipeDetailViewModelTests: XCTestCase {

    func testIngredientsAreScaledToMealServings() {
        let plan = MealFixtures.plan()
        let meal = plan.meals[1] // 1,5 portion du bol de riz (recette pour 2)
        let viewModel = RecipeDetailViewModel(recipe: MealFixtures.riceBowl, meal: meal, plan: plan)

        XCTAssertEqual(viewModel.ingredients.map { $0.quantityText }, ["150 g", "75 g"])
        XCTAssertEqual(viewModel.ingredients.map { $0.name }, ["Riz cuit", "Courgette"])
        XCTAssertEqual(viewModel.servingsText, "1,5 portion")
        XCTAssertEqual(viewModel.durationText, "20 min")
        XCTAssertEqual(viewModel.mealLabel, "Déjeuner")
        XCTAssertEqual(viewModel.values?.kcal ?? 0, 375, accuracy: 1e-9)
        XCTAssertEqual(viewModel.steps.map { $0.id }, [1, 2])
        XCTAssertEqual(viewModel.steps.first?.text, "Cuire le riz.")
    }

    func testWithoutMealUsesRecipeServings() {
        let viewModel = RecipeDetailViewModel(recipe: MealFixtures.riceBowl, meal: nil, plan: MealFixtures.plan())
        XCTAssertEqual(viewModel.servingsText, "2 portions")
        XCTAssertEqual(viewModel.ingredients.map { $0.quantityText }, ["200 g", "100 g"])
        XCTAssertNil(viewModel.values)
    }
}
