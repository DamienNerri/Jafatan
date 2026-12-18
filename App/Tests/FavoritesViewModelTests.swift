import XCTest
import JafatanCore
@testable import Jafatan

enum FavoriteFixtures {
    /// Favoris : le bol de riz (250 kcal la portion), avec ses aliments.
    static let list = FavoriteRecipes(recipes: [MealFixtures.riceBowl], foods: [MealFixtures.rice, MealFixtures.zucchini])

    /// 1 portion : 400 g de riz → 800 kcal.
    static let bigBowl = Recipe(
        id: 40, title: "Grand bol de riz", servings: 1, durationMinutes: 15,
        steps: [RecipeStep(text: "Cuire le riz.")],
        ingredients: [Ingredient(foodId: 1, quantity: 400, unit: .g)])

    /// 1 portion : 600 g de riz → 1200 kcal (trop pour un repas de 800 kcal, même en quart de portion).
    static let heavyBowl = Recipe(
        id: 41, title: "Bol géant", servings: 1, durationMinutes: 15,
        steps: [RecipeStep(text: "Cuire le riz.")],
        ingredients: [Ingredient(foodId: 1, quantity: 600, unit: .g)])

    /// Lundi : 3 repas de 800 kcal (2400 kcal, dans les bornes [2110,5 ; 2579,5] du profil de test :
    /// cible 2345, plancher 1780). Remplacer le déjeuner (202) : fenêtre [720 ; 880] kcal.
    static func planNearTarget() -> StoredMealPlan {
        let day = MealFixtures.monday
        return StoredMealPlan(
            id: 2, startDate: day, days: 7,
            meals: [
                PlannedMeal(id: 201, date: day, mealType: .breakfast, recipeId: 40, servings: 1),
                PlannedMeal(id: 202, date: day, mealType: .lunch, recipeId: 40, servings: 1),
                PlannedMeal(id: 203, date: day, mealType: .dinner, recipeId: 40, servings: 1),
            ],
            recipes: [bigBowl], foods: [MealFixtures.rice]
        )
    }

    /// Le plan après placement du bol de riz favori (3,25 portions) sur le déjeuner.
    static func planAfterPlacing() -> StoredMealPlan {
        let base = planNearTarget()
        let day = MealFixtures.monday
        return StoredMealPlan(
            id: base.id, startDate: base.startDate, days: base.days,
            meals: [
                base.meals[0],
                PlannedMeal(id: 202, date: day, mealType: .lunch, recipeId: 40, servings: 1, status: .replaced),
                base.meals[2],
                PlannedMeal(id: 204, date: day, mealType: .lunch, recipeId: 10, servings: 3.25),
            ],
            recipes: [bigBowl, MealFixtures.riceBowl], foods: [MealFixtures.rice, MealFixtures.zucchini]
        )
    }
}

@MainActor
final class FavoritesViewModelTests: XCTestCase {

    private let owner = UUID()

    private func cached(_ list: FavoriteRecipes, owner: UUID? = nil) -> CachedFavorites {
        CachedFavorites(ownerId: owner ?? self.owner, favorites: list, savedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    private func makeViewModel(service: FavoritesService?, store: InMemoryFavoritesStore = InMemoryFavoritesStore()) -> FavoritesViewModel {
        FavoritesViewModel(ownerId: owner, service: service, store: store, now: { MealFixtures.mondayNoon })
    }

    func testStartsWithCachedFavoritesOfThisAccount() {
        let viewModel = makeViewModel(service: FakeFavoritesService(), store: InMemoryFavoritesStore(stored: cached(FavoriteFixtures.list)))
        XCTAssertEqual(viewModel.favorites, FavoriteFixtures.list)
        XCTAssertTrue(viewModel.isFavorite(10))
        XCTAssertFalse(viewModel.isFavorite(11))
    }

    func testLoadShowsServerListAndCachesIt() async {
        let store = InMemoryFavoritesStore()
        let viewModel = makeViewModel(service: FakeFavoritesService(favorites: FavoriteFixtures.list), store: store)

        await viewModel.load()

        XCTAssertEqual(viewModel.favorites, FavoriteFixtures.list)
        XCTAssertFalse(viewModel.isOffline)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertEqual(store.stored?.favorites, FavoriteFixtures.list)
        XCTAssertEqual(store.stored?.ownerId, owner)
    }

    func testOfflineShowsCachedFavorites() async {
        let service = FakeFavoritesService()
        service.listError = .network
        let viewModel = makeViewModel(service: service, store: InMemoryFavoritesStore(stored: cached(FavoriteFixtures.list)))

        await viewModel.load()

        XCTAssertEqual(viewModel.favorites, FavoriteFixtures.list)
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.rows.map(\.id), [10])
    }

    func testCacheOfAnotherAccountIsIgnored() async {
        let service = FakeFavoritesService()
        service.listError = .network
        let viewModel = makeViewModel(service: service, store: InMemoryFavoritesStore(stored: cached(FavoriteFixtures.list, owner: UUID())))

        await viewModel.load()

        XCTAssertNil(viewModel.favorites)
        XCTAssertEqual(viewModel.errorMessage, MealPlanServiceError.network.message)
    }

    func testRowsShowValuesPerServingComputedInCode() throws {
        let viewModel = makeViewModel(service: nil, store: InMemoryFavoritesStore(stored: cached(FavoriteFixtures.list)))
        let row = try XCTUnwrap(viewModel.rows.first)
        XCTAssertEqual(row.title, "Bol de riz aux courgettes")
        XCTAssertEqual(try XCTUnwrap(row.valuesPerServing).kcal, 250, accuracy: 0.001)
        XCTAssertEqual(row.durationText, "20 min")
    }

    func testEmptyListIsEmpty() async {
        let viewModel = makeViewModel(service: FakeFavoritesService())
        await viewModel.load()
        XCTAssertTrue(viewModel.isEmpty)
        XCTAssertTrue(viewModel.rows.isEmpty)
    }

    func testAddFavoriteUpdatesListAndCache() async throws {
        let service = FakeFavoritesService()
        let store = InMemoryFavoritesStore()
        let viewModel = makeViewModel(service: service, store: store)

        try await viewModel.setFavorite(MealFixtures.steamed, foods: [MealFixtures.rice, MealFixtures.zucchini], true)

        XCTAssertEqual(service.added, [11])
        XCTAssertTrue(viewModel.isFavorite(11))
        // Seuls les aliments de la recette sont gardés.
        XCTAssertEqual(viewModel.favorites?.foods.map(\.id), [2])
        XCTAssertEqual(store.stored?.favorites.recipes.map(\.id), [11])
    }

    func testRemoveFavoriteUpdatesListAndCache() async throws {
        let service = FakeFavoritesService(favorites: FavoriteFixtures.list)
        let store = InMemoryFavoritesStore(stored: cached(FavoriteFixtures.list))
        let viewModel = makeViewModel(service: service, store: store)

        try await viewModel.setFavorite(MealFixtures.riceBowl, foods: [], false)

        XCTAssertEqual(service.removed, [10])
        XCTAssertFalse(viewModel.isFavorite(10))
        XCTAssertEqual(store.stored?.favorites, .empty)
    }

    func testToggleOfflineIsRefusedAndListUnchanged() async {
        let service = FakeFavoritesService()
        service.toggleError = .network
        let store = InMemoryFavoritesStore(stored: cached(FavoriteFixtures.list))
        let viewModel = makeViewModel(service: service, store: store)

        do {
            try await viewModel.setFavorite(MealFixtures.riceBowl, foods: [], false)
            XCTFail("Une erreur réseau était attendue")
        } catch {
            XCTAssertEqual(error as? MealPlanServiceError, .network)
        }
        XCTAssertTrue(viewModel.isFavorite(10))
        XCTAssertEqual(store.saveCount, 0)
    }
}

@MainActor
final class RecipeDetailFavoriteTests: XCTestCase {

    private let owner = UUID()

    private func favorites(_ service: FakeFavoritesService, cached list: FavoriteRecipes? = nil) -> FavoritesViewModel {
        let store = InMemoryFavoritesStore(stored: list.map {
            CachedFavorites(ownerId: owner, favorites: $0, savedAt: Date(timeIntervalSince1970: 0))
        })
        return FavoritesViewModel(ownerId: owner, service: service, store: store)
    }

    func testHeartReflectsFavorites() {
        let plan = MealFixtures.plan()
        let favorite = RecipeDetailViewModel(
            recipe: MealFixtures.riceBowl, meal: plan.meals[1], plan: plan,
            favorites: favorites(FakeFavoritesService(), cached: FavoriteFixtures.list))
        XCTAssertTrue(favorite.canFavorite)
        XCTAssertTrue(favorite.isFavorite)
        XCTAssertEqual(favorite.favoriteLabel, RecipeDetailViewModel.removeFavoriteLabel)

        let other = RecipeDetailViewModel(
            recipe: MealFixtures.steamed, meal: plan.meals[0], plan: plan,
            favorites: favorites(FakeFavoritesService(), cached: FavoriteFixtures.list))
        XCTAssertFalse(other.isFavorite)
        XCTAssertEqual(other.favoriteLabel, RecipeDetailViewModel.addFavoriteLabel)
    }

    func testToggleAddsThenRemoves() async {
        let service = FakeFavoritesService()
        let favs = favorites(service)
        let plan = MealFixtures.plan()
        let viewModel = RecipeDetailViewModel(recipe: MealFixtures.riceBowl, meal: plan.meals[1], plan: plan, favorites: favs)
        XCTAssertFalse(viewModel.isFavorite)

        await viewModel.toggleFavorite()
        XCTAssertTrue(viewModel.isFavorite)
        XCTAssertEqual(service.added, [10])
        XCTAssertTrue(favs.isFavorite(10))
        // Les aliments du bol de riz sont gardés pour le mode hors ligne.
        XCTAssertEqual(Set(favs.favorites?.foods.map(\.id) ?? []), [1, 2])
        XCTAssertFalse(viewModel.isTogglingFavorite)
        XCTAssertNil(viewModel.favoriteError)

        await viewModel.toggleFavorite()
        XCTAssertFalse(viewModel.isFavorite)
        XCTAssertEqual(service.removed, [10])
        XCTAssertFalse(favs.isFavorite(10))
    }

    func testToggleErrorKeepsHeartAndShowsMessage() async {
        let service = FakeFavoritesService()
        service.toggleError = .network
        let plan = MealFixtures.plan()
        let viewModel = RecipeDetailViewModel(
            recipe: MealFixtures.riceBowl, meal: plan.meals[1], plan: plan, favorites: favorites(service))

        await viewModel.toggleFavorite()

        XCTAssertFalse(viewModel.isFavorite)
        XCTAssertEqual(viewModel.favoriteError, MealPlanServiceError.network.message)
        XCTAssertFalse(viewModel.isTogglingFavorite)
    }

    func testWithoutFavoritesThereIsNoHeart() async {
        let plan = MealFixtures.plan()
        let viewModel = RecipeDetailViewModel(recipe: MealFixtures.riceBowl, meal: plan.meals[1], plan: plan)
        XCTAssertFalse(viewModel.canFavorite)
        await viewModel.toggleFavorite()
        XCTAssertFalse(viewModel.isFavorite)
    }

    func testFavoriteDetailComputesValuesFromItsFoods() throws {
        let viewModel = RecipeDetailViewModel(
            favorite: MealFixtures.riceBowl, foods: [MealFixtures.rice, MealFixtures.zucchini], favorites: nil)
        XCTAssertEqual(viewModel.servingsText, "2 portions")
        XCTAssertNil(viewModel.mealLabel)
        XCTAssertEqual(try XCTUnwrap(viewModel.values).kcal, 500, accuracy: 0.001)
        XCTAssertEqual(viewModel.ingredients.map(\.quantityText), ["200 g", "100 g"])
        XCTAssertEqual(viewModel.ingredients.map(\.name), ["Riz cuit", "Courgette"])
    }

    func testServingsTextShowsQuarters() {
        XCTAssertEqual(RecipeDetailViewModel.servingsText(0.25), "0,25 portion")
        XCTAssertEqual(RecipeDetailViewModel.servingsText(1.5), "1,5 portion")
        XCTAssertEqual(RecipeDetailViewModel.servingsText(1.75), "1,75 portion")
        XCTAssertEqual(RecipeDetailViewModel.servingsText(3.25), "3,25 portions")
        XCTAssertEqual(RecipeDetailViewModel.servingsText(2), "2 portions")
    }
}

@MainActor
final class MealPlanFavoritePlacementTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!

    private func makeViewModel(
        plan: StoredMealPlan = FavoriteFixtures.planNearTarget(),
        service: FakeMealPlanService? = FakeMealPlanService(),
        favorites: FakeFavoritesService? = FakeFavoritesService(),
        store: InMemoryMealPlanStore? = nil
    ) -> MealPlanViewModel {
        let cache = store ?? InMemoryMealPlanStore(stored: CachedMealPlan(
            ownerId: owner, plan: plan, savedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        return MealPlanViewModel(
            profile: Fixtures.profile(food: Fixtures.food()),
            ownerId: owner,
            service: service,
            store: cache,
            favoritesService: favorites,
            now: { MealFixtures.mondayNoon },
            timeZone: utc
        )
    }

    private func lunch(_ viewModel: MealPlanViewModel) throws -> MealRowModel {
        try XCTUnwrap(viewModel.todayModel?.meals.first { $0.meal.mealType == .lunch && !$0.isReplaced })
    }

    func testFloorComesFromCore() {
        let viewModel = makeViewModel()
        XCTAssertEqual(viewModel.targetCalories, 2345)
        XCTAssertEqual(viewModel.floorCalories, 1500, accuracy: 0.001)
    }

    func testPreviewServingsComputedInCode() throws {
        let viewModel = makeViewModel()
        let row = try lunch(viewModel)
        let foods = FavoriteFixtures.list.foodsById
        // Fenêtre [720 ; 880] kcal, 250 kcal la portion : milieu 800 → 3,2 → 3,25 portions.
        XCTAssertEqual(viewModel.favoriteServings(MealFixtures.riceBowl, foods: foods, for: row), 3.25)
        // 1200 kcal la portion : aucun quart de portion ne tombe dans la fenêtre.
        XCTAssertNil(viewModel.favoriteServings(FavoriteFixtures.heavyBowl, foods: [1: MealFixtures.rice], for: row))
    }

    func testPreviewIsNilForReplacedMeal() throws {
        let viewModel = makeViewModel(plan: FavoriteFixtures.planAfterPlacing())
        let replaced = try XCTUnwrap(viewModel.todayModel?.meals.first { $0.isReplaced })
        XCTAssertNil(viewModel.favoriteServings(MealFixtures.riceBowl, foods: FavoriteFixtures.list.foodsById, for: replaced))
    }

    func testPlaceFavoriteSuccessReloadsAndCachesPlan() async throws {
        let service = FakeMealPlanService()
        let favorites = FakeFavoritesService(favorites: FavoriteFixtures.list)
        let cache = InMemoryMealPlanStore(stored: CachedMealPlan(
            ownerId: owner, plan: FavoriteFixtures.planNearTarget(), savedAt: Date(timeIntervalSince1970: 0)))
        let viewModel = makeViewModel(service: service, favorites: favorites, store: cache)
        let row = try lunch(viewModel)
        service.latest = FavoriteFixtures.planAfterPlacing()

        let placed = await viewModel.placeFavorite(MealFixtures.riceBowl, on: row)

        XCTAssertTrue(placed)
        XCTAssertEqual(favorites.placeCalls.map { $0.recipeId }, [10])
        XCTAssertEqual(favorites.placeCalls.map { $0.mealId }, [202])
        XCTAssertEqual(viewModel.plan, FavoriteFixtures.planAfterPlacing())
        XCTAssertEqual(cache.stored?.plan, FavoriteFixtures.planAfterPlacing())
        XCTAssertNil(viewModel.placingMealId)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testPlaceFavoriteRefusedShowsMessageAndKeepsPlan() async throws {
        let service = FakeMealPlanService()
        let favorites = FakeFavoritesService()
        favorites.placeError = .favoriteNotAllowed
        let viewModel = makeViewModel(service: service, favorites: favorites)
        let row = try lunch(viewModel)

        let placed = await viewModel.placeFavorite(MealFixtures.riceBowl, on: row)

        XCTAssertFalse(placed)
        XCTAssertEqual(viewModel.errorMessage, MealPlanServiceError.favoriteNotAllowed.message)
        XCTAssertEqual(viewModel.plan, FavoriteFixtures.planNearTarget())
        XCTAssertEqual(service.latestCount, 0)
        XCTAssertNil(viewModel.placingMealId)
    }

    func testPlaceWithoutFavoritesServiceShowsNetworkMessage() async throws {
        let viewModel = makeViewModel(favorites: nil)
        let row = try lunch(viewModel)
        let placed = await viewModel.placeFavorite(MealFixtures.riceBowl, on: row)
        XCTAssertFalse(placed)
        XCTAssertEqual(viewModel.errorMessage, MealPlanServiceError.network.message)
    }

    func testReplacedMealIsIgnored() async throws {
        let favorites = FakeFavoritesService()
        let viewModel = makeViewModel(plan: FavoriteFixtures.planAfterPlacing(), favorites: favorites)
        let replaced = try XCTUnwrap(viewModel.todayModel?.meals.first { $0.isReplaced })
        let placed = await viewModel.placeFavorite(MealFixtures.riceBowl, on: replaced)
        XCTAssertFalse(placed)
        XCTAssertTrue(favorites.placeCalls.isEmpty)
    }

    func testServerCodesMapToFavoriteErrors() {
        XCTAssertEqual(MealPlanServiceError.fromServerCode("favorite_not_found"), .favoriteNotFound)
        XCTAssertEqual(MealPlanServiceError.fromServerCode("favorite_not_allowed"), .favoriteNotAllowed)
        XCTAssertEqual(MealPlanServiceError.fromServerCode("favorite_does_not_fit"), .favoriteDoesNotFit)
        XCTAssertFalse(MealPlanServiceError.favoriteDoesNotFit.message.isEmpty)
    }
}
