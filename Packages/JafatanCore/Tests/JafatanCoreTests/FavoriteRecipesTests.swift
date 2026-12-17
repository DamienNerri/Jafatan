import Foundation
import XCTest
@testable import JafatanCore

private enum Fav {
    static let day = PlanDay(year: 2026, month: 12, day: 21)!

    /// 200 kcal / 100 g.
    static let rice = Food(id: 1, name: "Riz cuit", aisle: .grocery,
                           kcalPer100g: 200, proteinGPer100g: 4, carbsGPer100g: 40, fatGPer100g: 1)
    /// 400 kcal / 100 g.
    static let pasta = Food(id: 2, name: "Pâtes", aisle: .grocery,
                            kcalPer100g: 400, proteinGPer100g: 12, carbsGPer100g: 70, fatGPer100g: 2)
    static let tuna = Food(id: 3, name: "Thon", aisle: .grocery,
                           kcalPer100g: 100, proteinGPer100g: 25, carbsGPer100g: 0, fatGPer100g: 1)

    /// 1 portion : 300 g de riz → 600 kcal.
    static let riceBowl = Recipe(id: 10, title: "Bol de riz", servings: 1, durationMinutes: 15,
                                 steps: [RecipeStep(text: "Cuire.")],
                                 ingredients: [Ingredient(foodId: 1, quantity: 300, unit: .g)])
    /// 2 portions : 250 g de pâtes → 1000 kcal, 500 kcal la portion.
    static let pastaDish = Recipe(id: 20, title: "Pâtes favorites", servings: 2, durationMinutes: 20,
                                  steps: [RecipeStep(text: "Cuire les pâtes.")],
                                  ingredients: [Ingredient(foodId: 2, quantity: 250, unit: .g)])
    /// 1 portion : 100 g de pâtes + 100 g de thon.
    static let tunaPasta = Recipe(id: 21, title: "Pâtes au thon", servings: 1, durationMinutes: 15,
                                  steps: [RecipeStep(text: "Mélanger.")],
                                  ingredients: [
                                      Ingredient(foodId: 2, quantity: 100, unit: .g),
                                      Ingredient(foodId: 3, quantity: 100, unit: .g),
                                  ])

    /// Lundi : 3 repas de 600 kcal (1800 kcal) + un ancien repas remplacé (jamais compté).
    static func plan(lunchStatus: MealStatus = .planned) -> StoredMealPlan {
        StoredMealPlan(
            id: 1, startDate: day, days: 7,
            meals: [
                PlannedMeal(id: 101, date: day, mealType: .breakfast, recipeId: 10, servings: 1),
                PlannedMeal(id: 102, date: day, mealType: .lunch, recipeId: 10, servings: 1, status: lunchStatus),
                PlannedMeal(id: 103, date: day, mealType: .dinner, recipeId: 10, servings: 1),
                PlannedMeal(id: 104, date: day, mealType: .dinner, recipeId: 10, servings: 3, status: .replaced),
            ],
            recipes: [riceBowl], foods: [rice]
        )
    }
}

final class FavoritePlacementTests: XCTestCase {

    // MARK: - Règle de portions

    func testServingsAimAtWindowMiddleRoundedToQuarter() {
        // 508,5 kcal la portion, fenêtre [776,7 ; 949,3] : milieu 863 → 1,697 → 1,75.
        XCTAssertEqual(FavoritePlacement.servings(kcalPerServing: 508.5, window: (min: 776.7, max: 949.3)), 1.75)
        XCTAssertEqual(FavoritePlacement.servings(kcalPerServing: 400, window: (min: 360, max: 440)), 1)
    }

    func testServingsNeverLeaveTheWindow() {
        // 1 portion (1000) trop peu, 1,25 (1250) trop : aucun quart ne tombe dans [1050 ; 1150].
        XCTAssertNil(FavoritePlacement.servings(kcalPerServing: 1000, window: (min: 1050, max: 1150)))
        XCTAssertEqual(FavoritePlacement.servings(kcalPerServing: 1000, window: (min: 900, max: 1300)), 1)
        XCTAssertEqual(FavoritePlacement.servings(kcalPerServing: 1000, window: (min: 1100, max: 1300)), 1.25)
    }

    func testServingsBoundsQuarterToFour() {
        // Il faudrait 10 portions : 4 au plus, donc impossible.
        XCTAssertNil(FavoritePlacement.servings(kcalPerServing: 100, window: (min: 900, max: 1100)))
        // Moins d'un quart de portion : impossible.
        XCTAssertNil(FavoritePlacement.servings(kcalPerServing: 5000, window: (min: 500, max: 600)))
        XCTAssertEqual(FavoritePlacement.servings(kcalPerServing: 250, window: (min: 950, max: 1100)), 4)
        XCTAssertEqual(FavoritePlacement.servings(kcalPerServing: 2000, window: (min: 450, max: 550)), 0.25)
    }

    func testInvalidInputsGiveNil() {
        XCTAssertNil(FavoritePlacement.servings(kcalPerServing: 0, window: (min: 100, max: 200)))
        XCTAssertNil(FavoritePlacement.servings(kcalPerServing: .nan, window: (min: 100, max: 200)))
        XCTAssertNil(FavoritePlacement.servings(kcalPerServing: 100, window: (min: 300, max: 200)))
    }

    // MARK: - Fenêtre et plancher

    func testWindowMatchesServerExample() throws {
        // Même exemple que les tests Deno : cible 2345, plancher 1780, repas remplacé 863 kcal,
        // autres repas du jour 1483,1 kcal → fenêtre [776,7 ; 949,3].
        let window = try XCTUnwrap(FavoritePlacement.window(
            replacedKcal: 863, otherDayKcal: 1483.1, targetKcal: 2345, floorKcal: 1780))
        XCTAssertEqual(window.min, 776.7, accuracy: 0.001)
        XCTAssertEqual(window.max, 949.3, accuracy: 0.001)
    }

    func testDailyBoundsNeverBelowFloor() {
        let bounds = FavoritePlacement.dailyBounds(targetKcal: 2000, floorKcal: 1900)
        XCTAssertEqual(bounds.min, 1900)
        XCTAssertEqual(bounds.max, 2200, accuracy: 0.001)
    }

    func testEmptyWindowWhenFloorWouldBeCrossed() {
        // Plancher 1900 : il faut au moins 600 kcal, mais ± 10 % de 500 kcal plafonne à 550.
        XCTAssertNil(FavoritePlacement.window(replacedKcal: 500, otherDayKcal: 1300, targetKcal: 2000, floorKcal: 1900))
    }

    func testDayTotalStaysAboveFloor() throws {
        let window = try XCTUnwrap(FavoritePlacement.window(
            replacedKcal: 600, otherDayKcal: 1300, targetKcal: 2000, floorKcal: 1850))
        let servings = try XCTUnwrap(FavoritePlacement.servings(kcalPerServing: 300, window: window))
        XCTAssertEqual(servings, 2)
        XCTAssertGreaterThanOrEqual(1300 + 300 * servings, 1850)
    }

    // MARK: - Recette et plan

    func testServingsForRecipeOnPlannedMeal() throws {
        // Déjeuner 600 kcal, autres repas 1200 kcal, cible 1800, plancher 1500 :
        // fenêtre [540 ; 660] ; 500 kcal la portion → 1,25 portion (625 kcal).
        let plan = Fav.plan()
        let lunch = plan.meals[1]
        let servings = FavoritePlacement.servings(
            recipe: Fav.pastaDish, foods: [2: Fav.pasta], replacing: lunch, in: plan,
            targetKcal: 1800, floorKcal: 1500)
        XCTAssertEqual(servings, 1.25)
    }

    func testReplacedMealOrUnknownFoodGivesNil() {
        let plan = Fav.plan(lunchStatus: .replaced)
        XCTAssertNil(FavoritePlacement.servings(
            recipe: Fav.pastaDish, foods: [2: Fav.pasta], replacing: plan.meals[1], in: plan,
            targetKcal: 1800, floorKcal: 1500))
        let planned = Fav.plan()
        XCTAssertNil(FavoritePlacement.servings(
            recipe: Fav.pastaDish, foods: [:], replacing: planned.meals[1], in: planned,
            targetKcal: 1800, floorKcal: 1500))
    }

    func testTooCaloricRecipeGivesNil() {
        // 1000 kcal la portion, fenêtre [540 ; 660] : 0,5 portion (500) trop peu, 0,75 (750) trop.
        let heavy = Recipe(id: 30, title: "Lourd", servings: 1, durationMinutes: 10,
                           steps: [RecipeStep(text: "Servir.")],
                           ingredients: [Ingredient(foodId: 2, quantity: 250, unit: .g)])
        let plan = Fav.plan()
        XCTAssertNil(FavoritePlacement.servings(
            recipe: heavy, foods: [2: Fav.pasta], replacing: plan.meals[1], in: plan,
            targetKcal: 1800, floorKcal: 1500))
    }

    // MARK: - Plancher journalier

    func testDailyCalorieFloor() throws {
        let man = try BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate)
        // Métabolisme de base : 800 + 1125 − 150 + 5 = 1780 kcal.
        XCTAssertEqual(NutritionCalculator.dailyCalorieFloor(man, goal: .loseWeight), 1780, accuracy: 0.001)
        XCTAssertEqual(NutritionCalculator.dailyCalorieFloor(man, goal: .gainMass), 1500)
        let woman = try BodyProfile(weightKg: 50, heightCm: 160, ageYears: 60, sex: .female, activity: .sedentary)
        // Métabolisme de base 1039 kcal : le plancher du sexe (1200) l'emporte.
        XCTAssertEqual(NutritionCalculator.dailyCalorieFloor(woman, goal: .loseWeight), 1200)
    }
}

final class FavoriteRecipesTests: XCTestCase {

    func testAddingPutsRecipeFirstWithoutDuplicateAndKeepsOnlyNeededFoods() {
        let start = FavoriteRecipes(recipes: [Fav.pastaDish], foods: [Fav.pasta])
        let added = start.adding(Fav.tunaPasta, foods: [Fav.pasta, Fav.tuna, Fav.rice])
        XCTAssertEqual(added.recipes.map(\.id), [21, 20])
        XCTAssertEqual(added.foods.map(\.id), [2, 3])
        XCTAssertTrue(added.contains(recipeId: 21))

        let again = added.adding(Fav.pastaDish, foods: [Fav.pasta])
        XCTAssertEqual(again.recipes.map(\.id), [20, 21])
        XCTAssertEqual(again.foods.count, 2)
    }

    func testRemovingDropsUnusedFoods() {
        let list = FavoriteRecipes(recipes: [Fav.tunaPasta, Fav.pastaDish], foods: [Fav.pasta, Fav.tuna])
        let removed = list.removing(recipeId: 21)
        XCTAssertEqual(removed.recipes.map(\.id), [20])
        XCTAssertEqual(removed.foods.map(\.id), [2])
        XCTAssertFalse(removed.contains(recipeId: 21))
        XCTAssertEqual(removed.removing(recipeId: 20), .empty)
    }

    func testValuesPerServingComputedInCode() throws {
        let list = FavoriteRecipes(recipes: [Fav.pastaDish], foods: [Fav.pasta])
        let values = try XCTUnwrap(list.valuesPerServing(of: Fav.pastaDish))
        XCTAssertEqual(values.kcal, 500, accuracy: 0.001)
        XCTAssertNil(FavoriteRecipes.empty.valuesPerServing(of: Fav.pastaDish))
    }
}

final class FavoritesStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanCoreFavorites-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> FileFavoritesStore {
        FileFavoritesStore(fileURL: directory.appendingPathComponent("sub/favorites.json"))
    }

    private let sample = FavoriteRecipes(recipes: [Fav.pastaDish], foods: [Fav.pasta])

    func testMissingFileReturnsNil() throws {
        XCTAssertNil(try makeStore().load())
        XCTAssertNil(makeStore().cachedFavorites(for: UUID()))
    }

    func testRoundTripForSameAccount() throws {
        let store = makeStore()
        let owner = UUID()
        let cached = CachedFavorites(ownerId: owner, favorites: sample, savedAt: Date(timeIntervalSince1970: 1_800_000_000))
        try store.save(cached)
        XCTAssertEqual(try store.load(), cached)
        XCTAssertEqual(store.cachedFavorites(for: owner), sample)
    }

    func testOtherAccountSeesNothing() throws {
        let store = makeStore()
        try store.save(CachedFavorites(ownerId: UUID(), favorites: sample, savedAt: Date()))
        XCTAssertNil(store.cachedFavorites(for: UUID()))
    }

    func testUnreadableFileGivesNil() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("pas du json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.cachedFavorites(for: UUID()))
    }

    func testDelete() throws {
        let store = makeStore()
        let owner = UUID()
        try store.save(CachedFavorites(ownerId: owner, favorites: sample, savedAt: Date()))
        try store.delete()
        XCTAssertNil(try store.load())
        try store.delete()
    }
}
