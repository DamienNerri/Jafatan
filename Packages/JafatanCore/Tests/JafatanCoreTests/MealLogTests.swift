import Foundation
import XCTest
@testable import JafatanCore

final class MealLogTests: XCTestCase {

    /// 200 kcal pour 100 g, sans poids unitaire ni densité.
    private let rice = Food(id: 1, name: "Riz cuit", aisle: .grocery,
                            kcalPer100g: 200, proteinGPer100g: 10, carbsGPer100g: 20, fatGPer100g: 5)
    /// 100 kcal pour 100 g, 200 g la pièce.
    private let zucchini = Food(id: 2, name: "Courgette", aisle: .fruitsVegetables,
                                kcalPer100g: 100, proteinGPer100g: 5, carbsGPer100g: 10, fatGPer100g: 2,
                                unitWeightG: 200)

    private let monday = PlanDay(year: 2026, month: 12, day: 21)!

    /// 2 portions : 200 g de riz + 100 g de courgette → 500 kcal, 250 kcal la portion.
    private var bowl: Recipe {
        Recipe(id: 10, title: "Bol de riz", servings: 2, durationMinutes: 20, steps: [],
               ingredients: [
                   Ingredient(foodId: 1, quantity: 200, unit: .g),
                   Ingredient(foodId: 2, quantity: 100, unit: .g),
               ])
    }

    private func assertClose(_ actual: Double, _ expected: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual, expected, accuracy: 1e-9, file: file, line: line)
    }

    // MARK: - Aliment + quantité

    func testFoodInGrams() throws {
        let entry = try MealLogEntry.food(zucchini, quantity: 150, unit: .g)
        XCTAssertEqual(entry.foodId, 2)
        XCTAssertNil(entry.recipeId)
        XCTAssertEqual(entry.quantity, 150)
        XCTAssertEqual(entry.unit, .g)
        XCTAssertNil(entry.servings)
        assertClose(entry.values.kcal, 150)
        assertClose(entry.values.proteinG, 7.5)
        assertClose(entry.values.carbsG, 15)
        assertClose(entry.values.fatG, 3)
    }

    func testFoodByPiece() throws {
        // 2 pièces de 200 g → 400 g → 400 kcal.
        let entry = try MealLogEntry.food(zucchini, quantity: 2, unit: .piece)
        XCTAssertEqual(entry.unit, .piece)
        assertClose(entry.values.kcal, 400)
    }

    func testFoodByPieceWithoutUnitWeightIsRefused() {
        XCTAssertThrowsError(try MealLogEntry.food(rice, quantity: 1, unit: .piece)) { error in
            XCTAssertEqual(error as? MealLogError, .nutrition(.missingUnitWeight(1)))
        }
    }

    func testEmptyOrZeroQuantityIsRefused() {
        for quantity: Double in [0, -10, 0.001, .nan, .infinity] {
            XCTAssertThrowsError(try MealLogEntry.food(rice, quantity: quantity, unit: .g), "\(quantity)") { error in
                XCTAssertEqual(error as? MealLogError, .invalidQuantity)
            }
        }
    }

    func testAbsurdQuantityIsRefused() {
        // Plus de 5 kg : erreur de saisie.
        XCTAssertThrowsError(try MealLogEntry.food(rice, quantity: 6, unit: .kg)) { error in
            XCTAssertEqual(error as? MealLogError, .invalidQuantity)
        }
        XCTAssertNoThrow(try MealLogEntry.food(rice, quantity: 5, unit: .kg))
    }

    func testValuesAreRoundedToColumnPrecision() throws {
        // 33,333 g de riz → 66,666 kcal, arrondis à 66,7 ; quantité arrondie à 33,33 g.
        let entry = try MealLogEntry.food(rice, quantity: 33.333, unit: .g)
        XCTAssertEqual(entry.quantity, 33.33)
        assertClose(entry.values.kcal, 66.7)
        assertClose(entry.values.proteinG, 3.33)
    }

    // MARK: - Recette favorite × portions

    func testFavoriteRecipeTimesServings() throws {
        let entry = try MealLogEntry.recipe(bowl, foods: [1: rice, 2: zucchini], servings: 1.5)
        XCTAssertEqual(entry.recipeId, 10)
        XCTAssertNil(entry.foodId)
        XCTAssertEqual(entry.servings, 1.5)
        XCTAssertNil(entry.quantity)
        // 250 kcal la portion × 1,5.
        assertClose(entry.values.kcal, 375)
    }

    func testRecipeServingsOutOfBoundsAreRefused() {
        for servings: Double in [0, 0.1, 4.5, .nan] {
            XCTAssertThrowsError(try MealLogEntry.recipe(bowl, foods: [1: rice, 2: zucchini], servings: servings)) { error in
                XCTAssertEqual(error as? MealLogError, .invalidServings)
            }
        }
    }

    func testRecipeWithUnknownFoodIsRefused() {
        XCTAssertThrowsError(try MealLogEntry.recipe(bowl, foods: [1: rice], servings: 1)) { error in
            XCTAssertEqual(error as? MealLogError, .nutrition(.unknownFood(2)))
        }
    }

    // MARK: - Mangé comme prévu

    func testAsPlannedUsesPlannedRecipeAndServings() throws {
        let meal = PlannedMeal(id: 5, date: monday, mealType: .lunch, recipeId: 10, servings: 1.5)
        let plan = StoredMealPlan(id: 1, startDate: monday, days: 1, meals: [meal], recipes: [bowl], foods: [rice, zucchini])
        let entry = try MealLogEntry.asPlanned(meal, in: plan)
        XCTAssertEqual(entry.recipeId, 10)
        XCTAssertEqual(entry.servings, 1.5)
        assertClose(entry.values.kcal, 375)
    }

    // MARK: - Encodage pour log_meal

    func testEncodesColumnsOfMealLogs() throws {
        let entry = try MealLogEntry.food(zucchini, quantity: 150, unit: .g)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["food_id", "quantity", "unit", "kcal", "protein_g", "carbs_g", "fat_g"])
        XCTAssertEqual(object["unit"] as? String, "g")
        XCTAssertEqual(try JSONDecoder().decode(MealLogEntry.self, from: JSONEncoder().encode(entry)), entry)
    }

    func testOutcomeRawValuesMatchLogMealFunction() {
        XCTAssertEqual(MealOutcome.allCases.map(\.rawValue), ["as_planned", "other", "skipped"])
        XCTAssertEqual(MealOutcome.asPlanned.label, "Mangé comme prévu")
    }
}
