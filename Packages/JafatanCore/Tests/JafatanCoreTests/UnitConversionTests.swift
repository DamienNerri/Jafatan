import XCTest
@testable import JafatanCore

/// Aliments fictifs de test : valeurs rondes choisies pour vérifier les calculs à la main.
/// Ce ne sont PAS des données Ciqual.
enum TestFoods {
    static let solid = Food(id: 1, name: "Solide de test", aisle: .grocery,
                            kcalPer100g: 100, proteinGPer100g: 10, carbsGPer100g: 20, fatGPer100g: 5)
    static let oil = Food(id: 2, name: "Huile de test", aisle: .condiments,
                          kcalPer100g: 900, proteinGPer100g: 0, carbsGPer100g: 0, fatGPer100g: 100,
                          densityGPerMl: 0.92)
    static let egg = Food(id: 3, name: "Œuf de test", aisle: .dairyEggs,
                          kcalPer100g: 140, proteinGPer100g: 12, carbsGPer100g: 1, fatGPer100g: 10,
                          unitWeightG: 50)
    static let milk = Food(id: 4, name: "Lait de test", aisle: .dairyEggs,
                           kcalPer100g: 50, proteinGPer100g: 3, carbsGPer100g: 5, fatGPer100g: 2,
                           densityGPerMl: 1.0)
    static let cheese = Food(id: 5, name: "Fromage de test", aisle: .dairyEggs,
                             kcalPer100g: 400, proteinGPer100g: 25, carbsGPer100g: 0, fatGPer100g: 33)
    static let butter = Food(id: 6, name: "Beurre de test", aisle: .dairyEggs,
                             kcalPer100g: 740, proteinGPer100g: 1, carbsGPer100g: 1, fatGPer100g: 82)

    static let all: [Int: Food] = Dictionary(
        uniqueKeysWithValues: [solid, oil, egg, milk, cheese, butter].map { ($0.id, $0) })
}

final class UnitConversionTests: XCTestCase {

    private func grams(_ quantity: Double, _ unit: IngredientUnit, _ food: Food) throws -> Double {
        try RecipeNutritionCalculator.grams(of: Ingredient(foodId: food.id, quantity: quantity, unit: unit), food: food)
    }

    func testMassUnits() throws {
        XCTAssertEqual(try grams(250, .g, TestFoods.solid), 250, accuracy: 1e-9)
        XCTAssertEqual(try grams(1, .kg, TestFoods.solid), 1000, accuracy: 1e-9)
        XCTAssertEqual(try grams(0.5, .kg, TestFoods.solid), 500, accuracy: 1e-9)
    }

    func testVolumeUnitsUseDensity() throws {
        // Densité 1,0 : 25 cl = 250 ml = 250 g
        XCTAssertEqual(try grams(25, .cl, TestFoods.milk), 250, accuracy: 1e-9)
        XCTAssertEqual(try grams(1, .l, TestFoods.milk), 1000, accuracy: 1e-9)
        XCTAssertEqual(try grams(100, .ml, TestFoods.milk), 100, accuracy: 1e-9)
        // Huile (densité 0,92) : 1 c. à soupe = 15 ml = 13,8 g ; 1 c. à café = 5 ml = 4,6 g
        XCTAssertEqual(try grams(1, .tablespoon, TestFoods.oil), 13.8, accuracy: 1e-9)
        XCTAssertEqual(try grams(1, .teaspoon, TestFoods.oil), 4.6, accuracy: 1e-9)
        XCTAssertEqual(try grams(100, .ml, TestFoods.oil), 92, accuracy: 1e-9)
    }

    func testPieceUsesUnitWeight() throws {
        XCTAssertEqual(try grams(2, .piece, TestFoods.egg), 100, accuracy: 1e-9)
        XCTAssertEqual(try grams(0.5, .piece, TestFoods.egg), 25, accuracy: 1e-9)
    }

    func testVolumeWithoutDensityThrows() {
        XCTAssertThrowsError(try grams(1, .tablespoon, TestFoods.solid)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .missingDensity(1))
        }
        XCTAssertThrowsError(try grams(10, .cl, TestFoods.egg)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .missingDensity(3))
        }
    }

    func testPieceWithoutUnitWeightThrows() {
        XCTAssertThrowsError(try grams(1, .piece, TestFoods.solid)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .missingUnitWeight(1))
        }
    }

    func testInvalidQuantitiesThrow() {
        for quantity in [0, -1, Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertThrowsError(try grams(quantity, .g, TestFoods.solid), "quantité \(quantity)") { error in
                XCTAssertEqual(error as? RecipeNutritionError, .invalidQuantity)
            }
        }
    }

    func testEveryUnitHasAFrenchLabel() {
        XCTAssertEqual(IngredientUnit.tablespoon.label, "c. à soupe")
        XCTAssertEqual(IngredientUnit.teaspoon.label, "c. à café")
        XCTAssertEqual(IngredientUnit.piece.label, "pièce")
        for unit in IngredientUnit.allCases {
            XCTAssertFalse(unit.label.isEmpty)
        }
    }
}
