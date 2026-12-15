import Foundation
import XCTest
@testable import JafatanCore

final class RecipeNutritionTests: XCTestCase {

    private func assertClose(_ actual: Double, _ expected: Double, file: StaticString = #filePath, line: UInt = #line) {
        // Tolérance de 1 % (critère du ticket JAF-9), avec un plancher pour les valeurs nulles.
        XCTAssertEqual(actual, expected, accuracy: max(abs(expected) * 0.01, 1e-9), file: file, line: line)
    }

    // MARK: - Recette connue

    /// Omelette : 3 œufs (3 × 50 g = 150 g) + 10 g de beurre + 50 g de fromage.
    private let omelette = [
        Ingredient(foodId: TestFoods.egg.id, quantity: 3, unit: .piece),
        Ingredient(foodId: TestFoods.butter.id, quantity: 10, unit: .g),
        Ingredient(foodId: TestFoods.cheese.id, quantity: 50, unit: .g),
    ]

    func testKnownRecipeValues() throws {
        let values = try RecipeNutritionCalculator.values(for: omelette, foods: TestFoods.all)
        // kcal      : 1,5 × 140 + 0,1 × 740 + 0,5 × 400 = 210 + 74 + 200 = 484
        // protéines : 1,5 × 12  + 0,1 × 1   + 0,5 × 25  = 18 + 0,1 + 12,5 = 30,6
        // glucides  : 1,5 × 1   + 0,1 × 1   + 0,5 × 0   = 1,5 + 0,1 = 1,6
        // lipides   : 1,5 × 10  + 0,1 × 82  + 0,5 × 33  = 15 + 8,2 + 16,5 = 39,7
        assertClose(values.kcal, 484)
        assertClose(values.proteinG, 30.6)
        assertClose(values.carbsG, 1.6)
        assertClose(values.fatG, 39.7)
    }

    func testRecipeMixingVolumeUnits() throws {
        // 1 c. à soupe d'huile (13,8 g) + 25 cl de lait (250 g)
        let ingredients = [
            Ingredient(foodId: TestFoods.oil.id, quantity: 1, unit: .tablespoon),
            Ingredient(foodId: TestFoods.milk.id, quantity: 25, unit: .cl),
        ]
        let values = try RecipeNutritionCalculator.values(for: ingredients, foods: TestFoods.all)
        // kcal : 0,138 × 900 + 2,5 × 50 = 124,2 + 125 = 249,2
        assertClose(values.kcal, 249.2)
        // lipides : 0,138 × 100 + 2,5 × 2 = 13,8 + 5 = 18,8
        assertClose(values.fatG, 18.8)
        assertClose(values.proteinG, 7.5)
        assertClose(values.carbsG, 12.5)
    }

    func testEmptyRecipeIsZero() throws {
        XCTAssertEqual(try RecipeNutritionCalculator.values(for: [], foods: TestFoods.all), .zero)
    }

    // MARK: - Portions

    func testPerServingDividesRecipe() throws {
        let total = try RecipeNutritionCalculator.values(for: omelette, foods: TestFoods.all)
        let serving = try RecipeNutritionCalculator.perServing(total, servings: 4)
        assertClose(serving.kcal, 121)
        assertClose(serving.proteinG, 7.65)
        assertClose(serving.carbsG, 0.4)
        assertClose(serving.fatG, 9.925)
    }

    func testInvalidServingsThrow() {
        for servings in [0, -2] {
            XCTAssertThrowsError(try RecipeNutritionCalculator.perServing(.zero, servings: servings)) { error in
                XCTAssertEqual(error as? RecipeNutritionError, .invalidServings)
            }
        }
    }

    // MARK: - Erreurs

    func testUnknownFoodThrows() {
        let ingredients = [Ingredient(foodId: 999, quantity: 100, unit: .g)]
        XCTAssertThrowsError(try RecipeNutritionCalculator.values(for: ingredients, foods: TestFoods.all)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .unknownFood(999))
        }
    }

    func testInvalidQuantityInRecipeThrows() {
        let ingredients = [Ingredient(foodId: TestFoods.solid.id, quantity: -10, unit: .g)]
        XCTAssertThrowsError(try RecipeNutritionCalculator.values(for: ingredients, foods: TestFoods.all)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .invalidQuantity)
        }
    }

    func testMissingConversionDataInRecipeThrows() {
        let volume = [Ingredient(foodId: TestFoods.cheese.id, quantity: 2, unit: .tablespoon)]
        XCTAssertThrowsError(try RecipeNutritionCalculator.values(for: volume, foods: TestFoods.all)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .missingDensity(TestFoods.cheese.id))
        }
        let piece = [Ingredient(foodId: TestFoods.butter.id, quantity: 1, unit: .piece)]
        XCTAssertThrowsError(try RecipeNutritionCalculator.values(for: piece, foods: TestFoods.all)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .missingUnitWeight(TestFoods.butter.id))
        }
    }

    func testErrorsHaveFrenchMessages() {
        let errors: [RecipeNutritionError] = [
            .unknownFood(1), .missingDensity(1), .missingUnitWeight(1), .invalidQuantity, .invalidServings,
        ]
        for error in errors {
            let message = error.errorDescription ?? ""
            XCTAssertFalse(message.isEmpty)
        }
        XCTAssertTrue(RecipeNutritionError.unknownFood(42).errorDescription!.contains("42"))
    }

    // MARK: - Décodage depuis Supabase

    func testFoodDecodesFromSupabaseRow() throws {
        let json = """
        {"id": 7, "name": "Aliment de test", "aisle": "fruitsVegetables",
         "kcal_per_100g": 90, "protein_g_per_100g": 1, "carbs_g_per_100g": 20, "fat_g_per_100g": 0.5,
         "unit_weight_g": 120, "density_g_per_ml": null, "source": "Ciqual"}
        """
        let food = try JSONDecoder().decode(Food.self, from: Data(json.utf8))
        XCTAssertEqual(food.id, 7)
        XCTAssertEqual(food.aisle, .fruitsVegetables)
        XCTAssertEqual(food.unitWeightG, 120)
        XCTAssertNil(food.densityGPerMl)
    }

    func testIngredientDecodesSnakeCase() throws {
        let json = #"{"food_id": 3, "quantity": 2, "unit": "piece"}"#
        let ingredient = try JSONDecoder().decode(Ingredient.self, from: Data(json.utf8))
        XCTAssertEqual(ingredient, Ingredient(foodId: 3, quantity: 2, unit: .piece))
    }

    func testStoreAisleLabelsAreFrench() {
        XCTAssertEqual(StoreAisle.fruitsVegetables.label, "Fruits et légumes")
        XCTAssertEqual(StoreAisle.allCases.count, 8)
    }
}
