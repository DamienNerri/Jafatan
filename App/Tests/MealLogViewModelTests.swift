import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class MealLogViewModelTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!

    /// Lundi : 3 repas de 800 kcal (ids 201, 202, 203) ; cible 2345, plancher 1780.
    private func makePlanViewModel(
        service: FakeMealPlanService = FakeMealPlanService(),
        logs: FakeMealLogService? = FakeMealLogService(),
        store: InMemoryMealPlanStore? = nil
    ) -> MealPlanViewModel {
        let cache = store ?? InMemoryMealPlanStore(stored: CachedMealPlan(
            ownerId: owner, plan: FavoriteFixtures.planNearTarget(), savedAt: Date(timeIntervalSince1970: 0)))
        return MealPlanViewModel(
            profile: Fixtures.profile(food: Fixtures.food()),
            ownerId: owner,
            service: service,
            store: cache,
            mealLogService: logs,
            now: { MealFixtures.mondayNoon },
            timeZone: utc
        )
    }

    private func row(_ viewModel: MealPlanViewModel, _ type: MealType) throws -> MealRowModel {
        try XCTUnwrap(viewModel.todayModel?.meals.first { $0.meal.mealType == type })
    }

    private func logViewModel(_ planViewModel: MealPlanViewModel, _ type: MealType = .breakfast) throws -> MealLogViewModel {
        try XCTUnwrap(planViewModel.logViewModel(for: row(planViewModel, type), favorites: FavoriteFixtures.list))
    }

    /// Le plan après le petit-déjeuner sauté : dîner et déjeuner à 1,25 portion.
    private func planAfterSkipping() -> StoredMealPlan {
        let base = FavoriteFixtures.planNearTarget()
        let day = MealFixtures.monday
        return StoredMealPlan(
            id: base.id, startDate: base.startDate, days: base.days,
            meals: [
                PlannedMeal(id: 201, date: day, mealType: .breakfast, recipeId: 40, servings: 1, status: .skipped),
                PlannedMeal(id: 202, date: day, mealType: .lunch, recipeId: 40, servings: 1.25, plannedServings: 1),
                PlannedMeal(id: 203, date: day, mealType: .dinner, recipeId: 40, servings: 1.25, plannedServings: 1),
            ],
            recipes: base.recipes, foods: base.foods
        )
    }

    // MARK: - Chargement

    func testInitialState() throws {
        let viewModel = try logViewModel(makePlanViewModel())
        XCTAssertEqual(viewModel.meal.id, 201)
        XCTAssertEqual(viewModel.mealTitle, "Grand bol de riz")
        XCTAssertNil(viewModel.choice)
        XCTAssertTrue(viewModel.results.isEmpty)
        XCTAssertFalse(viewModel.isSaving)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.confirmation)
        XCTAssertEqual(viewModel.favoriteRecipes.map(\.id), [10])
    }

    func testOnlyPlannedMealsCanBeLogged() throws {
        let planViewModel = makePlanViewModel(store: InMemoryMealPlanStore(stored: CachedMealPlan(
            ownerId: owner, plan: planAfterSkipping(), savedAt: Date(timeIntervalSince1970: 0))))
        let skipped = try row(planViewModel, .breakfast)
        XCTAssertFalse(skipped.canLog)
        XCTAssertEqual(skipped.statusText, "Sauté")
        XCTAssertNil(planViewModel.logViewModel(for: skipped, favorites: nil))
        XCTAssertTrue(try row(planViewModel, .lunch).canLog)
    }

    // MARK: - Recherche

    func testEmptyOrShortSearchDoesNotCallServer() async throws {
        let logs = FakeMealLogService(foods: [MealFixtures.rice])
        let viewModel = try logViewModel(makePlanViewModel(logs: logs))
        viewModel.query = "  "
        await viewModel.search()
        viewModel.query = "r"
        await viewModel.search()
        XCTAssertTrue(logs.searches.isEmpty)
        XCTAssertTrue(viewModel.results.isEmpty)
        XCTAssertNil(viewModel.searchMessage)
    }

    func testSearchShowsFoodsOrNoResultMessage() async throws {
        let logs = FakeMealLogService(foods: [MealFixtures.rice])
        let viewModel = try logViewModel(makePlanViewModel(logs: logs))
        viewModel.query = " riz "
        await viewModel.search()
        XCTAssertEqual(logs.searches, ["riz"])
        XCTAssertEqual(viewModel.results.map(\.id), [1])
        XCTAssertNil(viewModel.searchMessage)

        logs.foods = []
        viewModel.query = "zzz"
        await viewModel.search()
        XCTAssertTrue(viewModel.results.isEmpty)
        XCTAssertEqual(viewModel.searchMessage, MealLogViewModel.noResultMessage)
    }

    func testPieceUnitOnlyForFoodsWithUnitWeight() throws {
        let viewModel = try logViewModel(makePlanViewModel())
        viewModel.choose(.food(MealFixtures.rice))
        XCTAssertEqual(viewModel.availableUnits, [.g])
    }

    // MARK: - Enregistrement

    func testSkippedMealRaisesRemainingMealsAndReloadsPlan() async throws {
        let service = FakeMealPlanService()
        service.latest = planAfterSkipping()
        let logs = FakeMealLogService()
        let store = InMemoryMealPlanStore(stored: CachedMealPlan(
            ownerId: owner, plan: FavoriteFixtures.planNearTarget(), savedAt: Date(timeIntervalSince1970: 0)))
        let planViewModel = makePlanViewModel(service: service, logs: logs, store: store)
        let viewModel = try logViewModel(planViewModel)

        let saved = await viewModel.save(.skipped)

        XCTAssertTrue(saved)
        let call = try XCTUnwrap(logs.logCalls.first)
        XCTAssertEqual(call.mealId, 201)
        XCTAssertEqual(call.outcome, .skipped)
        XCTAssertNil(call.entry)
        // f = 2345 / 1600 ≈ 1,47, borné à +30 % : 1,25 portion au quart.
        XCTAssertEqual(call.adjustments, [
            ServingsAdjustment(mealId: 202, servings: 1.25),
            ServingsAdjustment(mealId: 203, servings: 1.25),
        ])
        XCTAssertEqual(viewModel.confirmation, DayAdjustment.skippedRicherMessage)
        XCTAssertEqual(planViewModel.logMessage, DayAdjustment.skippedRicherMessage)
        XCTAssertEqual(planViewModel.plan, planAfterSkipping())
        XCTAssertEqual(store.stored?.plan, planAfterSkipping())
        XCTAssertFalse(viewModel.isSaving)
    }

    func testOtherFoodLowersRemainingMeals() async throws {
        let logs = FakeMealLogService()
        let viewModel = try logViewModel(makePlanViewModel(logs: logs))
        viewModel.choose(.food(MealFixtures.rice))
        viewModel.quantityText = "600"
        // 600 g de riz à 200 kcal / 100 g, calculés en code.
        XCTAssertEqual(try XCTUnwrap(viewModel.preview).kcal, 1200, accuracy: 0.001)

        let saved = await viewModel.save(.other)

        XCTAssertTrue(saved)
        let call = try XCTUnwrap(logs.logCalls.first)
        XCTAssertEqual(call.entry?.foodId, 1)
        XCTAssertEqual(call.entry?.quantity, 600)
        XCTAssertEqual(call.entry?.unit, .g)
        // f = (2345 − 1200) / 1600 ≈ 0,72 → 0,75 portion (−25 %), jamais sous le plancher.
        XCTAssertEqual(call.adjustments.map(\.servings), [0.75, 0.75])
        XCTAssertEqual(viewModel.confirmation, DayAdjustment.lighterMessage)
    }

    func testAsPlannedSendsPlannedRecipe() async throws {
        let logs = FakeMealLogService()
        let viewModel = try logViewModel(makePlanViewModel(logs: logs))
        let saved = await viewModel.save(.asPlanned)
        XCTAssertTrue(saved)
        let call = try XCTUnwrap(logs.logCalls.first)
        XCTAssertEqual(call.entry?.recipeId, 40)
        XCTAssertEqual(call.entry?.servings, 1)
        XCTAssertEqual(try XCTUnwrap(call.entry).values.kcal, 800, accuracy: 0.001)
        XCTAssertEqual(viewModel.confirmation, DayAdjustment.asPlannedMessage)
    }

    func testOtherWithoutQuantityIsRefusedWithoutCall() async throws {
        let logs = FakeMealLogService()
        let viewModel = try logViewModel(makePlanViewModel(logs: logs))
        viewModel.choose(.food(MealFixtures.rice))
        viewModel.quantityText = "0"
        let saved = await viewModel.save(.other)
        XCTAssertFalse(saved)
        XCTAssertEqual(viewModel.errorMessage, MealLogError.invalidQuantity.errorDescription)
        XCTAssertTrue(logs.logCalls.isEmpty)

        viewModel.choice = nil
        _ = await viewModel.save(.other)
        XCTAssertEqual(viewModel.errorMessage, MealLogViewModel.chooseMessage)
        XCTAssertTrue(logs.logCalls.isEmpty)
    }

    func testNetworkErrorChangesNothing() async throws {
        let service = FakeMealPlanService()
        let logs = FakeMealLogService()
        logs.logError = .network
        let planViewModel = makePlanViewModel(service: service, logs: logs)
        let viewModel = try logViewModel(planViewModel)

        let saved = await viewModel.save(.skipped)

        XCTAssertFalse(saved)
        XCTAssertEqual(viewModel.errorMessage, MealPlanServiceError.network.message)
        XCTAssertNil(viewModel.confirmation)
        XCTAssertNil(planViewModel.logMessage)
        XCTAssertEqual(planViewModel.plan, FavoriteFixtures.planNearTarget())
        XCTAssertEqual(service.latestCount, 0)
        XCTAssertFalse(viewModel.isSaving)
    }

    func testWithoutServiceNothingIsSent() async throws {
        let viewModel = try logViewModel(makePlanViewModel(logs: nil))
        let saved = await viewModel.save(.skipped)
        XCTAssertFalse(saved)
        XCTAssertEqual(viewModel.errorMessage, MealPlanServiceError.network.message)
    }

    func testDoubleTapIsBlocked() async throws {
        let logs = FakeMealLogService()
        let viewModel = try logViewModel(makePlanViewModel(logs: logs))

        var release: CheckedContinuation<Void, Never>?
        var started: CheckedContinuation<Void, Never>?
        logs.logGate = {
            await withCheckedContinuation { continuation in
                release = continuation
                started?.resume()
            }
        }
        let first = Task { await viewModel.save(.skipped) }
        await withCheckedContinuation { continuation in started = continuation }

        XCTAssertTrue(viewModel.isSaving)
        let second = await viewModel.save(.skipped) // second tap pendant le premier enregistrement
        XCTAssertFalse(second)
        XCTAssertEqual(logs.logCalls.count, 1)

        release?.resume()
        let firstSaved = await first.value
        XCTAssertTrue(firstSaved)
        XCTAssertEqual(logs.logCalls.count, 1)
        XCTAssertFalse(viewModel.isSaving)
    }

    func testServerCodesMapToLogErrors() {
        XCTAssertFalse(MealPlanServiceError.mealNotLoggable.message.isEmpty)
        XCTAssertFalse(MealPlanServiceError.logInvalid.message.isEmpty)
    }
}
