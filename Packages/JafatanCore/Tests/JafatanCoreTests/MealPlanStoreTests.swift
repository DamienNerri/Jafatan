import Foundation
import XCTest
@testable import JafatanCore

final class MealPlanStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanCoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> FileMealPlanStore {
        FileMealPlanStore(fileURL: directory.appendingPathComponent("sub/meal-plan.json"))
    }

    private func samplePlan() -> StoredMealPlan {
        let day = PlanDay(year: 2026, month: 12, day: 21)!
        let food = Food(id: 1, name: "Riz cuit", aisle: .grocery,
                        kcalPer100g: 130, proteinGPer100g: 2.7, carbsGPer100g: 28, fatGPer100g: 0.3)
        let recipe = Recipe(id: 5, title: "Riz", servings: 1, durationMinutes: 15,
                            steps: [RecipeStep(text: "Cuire.", timerSeconds: 600)],
                            ingredients: [Ingredient(foodId: 1, quantity: 150, unit: .g)])
        return StoredMealPlan(id: 3, startDate: day, days: 7,
                              meals: [PlannedMeal(date: day, mealType: .lunch, recipeId: 5, servings: 1.5)],
                              recipes: [recipe], foods: [food])
    }

    func testMissingFileReturnsNil() throws {
        XCTAssertNil(try makeStore().load())
        XCTAssertNil(makeStore().cachedPlan(for: UUID()))
    }

    func testRoundTrip() throws {
        let store = makeStore()
        let owner = UUID()
        let cached = CachedMealPlan(ownerId: owner, plan: samplePlan(), savedAt: Date(timeIntervalSince1970: 1_800_000_000))
        try store.save(cached)
        XCTAssertEqual(try store.load(), cached)
        XCTAssertEqual(store.cachedPlan(for: owner), samplePlan())
    }

    func testOtherOwnerGetsNothing() throws {
        let store = makeStore()
        try store.save(CachedMealPlan(ownerId: UUID(), plan: samplePlan(), savedAt: Date()))
        XCTAssertNil(store.cachedPlan(for: UUID()))
    }

    func testDeleteRemovesCache() throws {
        let store = makeStore()
        let owner = UUID()
        try store.save(CachedMealPlan(ownerId: owner, plan: samplePlan(), savedAt: Date()))
        try store.delete()
        XCTAssertNil(try store.load())
        // Supprimer deux fois ne lève pas d'erreur.
        XCTAssertNoThrow(try store.delete())
    }
}
