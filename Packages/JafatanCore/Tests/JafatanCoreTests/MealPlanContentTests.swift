import Foundation
import XCTest
@testable import JafatanCore

final class MealPlanContentTests: XCTestCase {

    // Aliments simples pour des calculs vérifiables à la main (valeurs pour 100 g).
    private let foodA = Food(id: 1, name: "Riz cuit", aisle: .grocery,
                             kcalPer100g: 200, proteinGPer100g: 10, carbsGPer100g: 20, fatGPer100g: 5)
    private let foodB = Food(id: 2, name: "Courgette", aisle: .fruitsVegetables,
                             kcalPer100g: 100, proteinGPer100g: 5, carbsGPer100g: 10, fatGPer100g: 2,
                             unitWeightG: 200)

    private let monday = PlanDay(year: 2026, month: 12, day: 21)!

    /// Recette 10 : 2 portions, 200 g de A + 100 g de B → 500 kcal, 25 P, 50 G, 12 L ; 250 kcal la portion.
    private var recipe10: Recipe {
        Recipe(id: 10, title: "Riz aux courgettes", servings: 2, durationMinutes: 20,
               steps: [RecipeStep(text: "Cuire le riz.", timerSeconds: 600), RecipeStep(text: "Servir.")],
               ingredients: [
                   Ingredient(foodId: 1, quantity: 200, unit: .g),
                   Ingredient(foodId: 2, quantity: 100, unit: .g),
               ])
    }

    /// Recette 11 : 1 portion, 100 g de B → 100 kcal, 5 P, 10 G, 2 L.
    private var recipe11: Recipe {
        Recipe(id: 11, title: "Courgette vapeur", servings: 1, durationMinutes: 10,
               steps: [RecipeStep(text: "Cuire à la vapeur.")],
               ingredients: [Ingredient(foodId: 2, quantity: 100, unit: .g)])
    }

    private func makePlan(meals: [PlannedMeal]? = nil, foods: [Food]? = nil) -> StoredMealPlan {
        StoredMealPlan(
            id: 1,
            startDate: monday,
            days: 7,
            meals: meals ?? [
                PlannedMeal(date: monday, mealType: .dinner, recipeId: 10, servings: 1, status: .replaced),
                PlannedMeal(date: monday, mealType: .lunch, recipeId: 10, servings: 1.5),
                PlannedMeal(date: monday, mealType: .breakfast, recipeId: 11, servings: 1, status: .eaten),
                PlannedMeal(date: monday.adding(days: 1), mealType: .lunch, recipeId: 11, servings: 2),
            ],
            recipes: [recipe10, recipe11],
            foods: foods ?? [foodA, foodB]
        )
    }

    private func assertClose(_ actual: Double, _ expected: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual, expected, accuracy: 1e-9, file: file, line: line)
    }

    // MARK: - Repas et jour

    func testMealValuesAreOnePortionTimesServings() throws {
        let plan = makePlan()
        let lunch = PlannedMeal(date: monday, mealType: .lunch, recipeId: 10, servings: 1.5)
        let values = try MealPlanCalculator.values(of: lunch, in: plan)
        // 1,5 portion d'une recette de 2 portions : 500 × 1,5 / 2 = 375 kcal.
        assertClose(values.kcal, 375)
        assertClose(values.proteinG, 18.75)
        assertClose(values.carbsG, 37.5)
        assertClose(values.fatG, 9)
    }

    func testDayTotalIsSumOfMealsWithoutReplacedOne() throws {
        let total = try MealPlanCalculator.dayTotal(monday, in: makePlan())
        // Petit-déjeuner 100 + déjeuner 375 ; le dîner remplacé (250) n'est pas compté.
        assertClose(total.kcal, 475)
        assertClose(total.proteinG, 23.75)
        assertClose(total.carbsG, 47.5)
        assertClose(total.fatG, 11)
    }

    func testDayWithoutMealsIsZero() throws {
        XCTAssertEqual(try MealPlanCalculator.dayTotal(monday.adding(days: 5), in: makePlan()), .zero)
    }

    func testCalorieGap() {
        let total = NutritionValues(kcal: 1849.6, proteinG: 0, carbsG: 0, fatG: 0)
        XCTAssertEqual(MealPlanCalculator.calorieGap(total, target: 1900), -50)
        XCTAssertEqual(MealPlanCalculator.calorieGap(total, target: 1800), 50)
    }

    func testMissingFoodThrowsInsteadOfCrashing() {
        let plan = makePlan(foods: [foodA])
        XCTAssertThrowsError(try MealPlanCalculator.dayTotal(monday, in: plan)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .unknownFood(2))
        }
    }

    func testUnknownRecipeThrows() {
        let plan = makePlan(meals: [PlannedMeal(date: monday, mealType: .lunch, recipeId: 99, servings: 1)])
        XCTAssertThrowsError(try MealPlanCalculator.dayTotal(monday, in: plan)) { error in
            XCTAssertEqual(error as? MealPlanError, .unknownRecipe(99))
        }
    }

    func testMealsOfDayAreSortedByMealType() {
        let types = makePlan().meals(on: monday).map(\.mealType)
        XCTAssertEqual(types, [.breakfast, .lunch, .dinner])
    }

    func testPlanDaysCoverTheWeek() {
        let days = makePlan().planDays
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.first, monday)
        XCTAssertEqual(days.last, PlanDay(year: 2026, month: 12, day: 27))
    }

    // MARK: - Ingrédients mis à l'échelle

    func testScaledIngredients() throws {
        let scaled = try MealPlanCalculator.scaledIngredients(of: recipe10, servings: 1.5)
        // quantité × 1,5 / 2
        XCTAssertEqual(scaled, [
            Ingredient(foodId: 1, quantity: 150, unit: .g),
            Ingredient(foodId: 2, quantity: 75, unit: .g),
        ])
    }

    func testScaledIngredientsRejectZeroServings() {
        XCTAssertThrowsError(try MealPlanCalculator.scaledIngredients(of: recipe10, servings: 0))
    }

    func testQuantityText() {
        XCTAssertEqual(MealPlanCalculator.quantityText(149.6, unit: .g), "150 g")
        XCTAssertEqual(MealPlanCalculator.quantityText(1.5, unit: .tablespoon), "1,5 c. à soupe")
        XCTAssertEqual(MealPlanCalculator.quantityText(2, unit: .piece), "2 pièces")
        XCTAssertEqual(MealPlanCalculator.quantityText(1, unit: .piece), "1 pièce")
        XCTAssertEqual(MealPlanCalculator.quantityText(0.25, unit: .kg), "0,3 kg")
    }

    // MARK: - Libellés des jours

    func testFrenchDayLabel() {
        XCTAssertEqual(monday.frenchLabel, "Lundi 21 décembre")
        XCTAssertEqual(PlanDay(year: 2026, month: 12, day: 27)!.frenchLabel, "Dimanche 27 décembre")
        XCTAssertEqual(PlanDay(year: 2027, month: 8, day: 1)!.frenchLabel, "Dimanche 1 août")
    }

    // MARK: - Décodage

    func testDecodesSupabaseRecipeWithStepsWithoutTimer() throws {
        let json = """
        {
          "id": 42, "title": "Omelette", "servings": 2, "duration_minutes": 15,
          "steps": [{"text": "Battre les œufs."}, {"text": "Cuire.", "timer_seconds": 180}],
          "recipe_ingredients": [{"food_id": 2, "quantity": 3, "unit": "piece"}]
        }
        """
        let recipe = try JSONDecoder().decode(Recipe.self, from: Data(json.utf8))
        XCTAssertEqual(recipe.id, 42)
        XCTAssertEqual(recipe.durationMinutes, 15)
        XCTAssertEqual(recipe.steps, [RecipeStep(text: "Battre les œufs."), RecipeStep(text: "Cuire.", timerSeconds: 180)])
        XCTAssertEqual(recipe.ingredients, [Ingredient(foodId: 2, quantity: 3, unit: .piece)])
    }

    func testPlanSurvivesJSONRoundTrip() throws {
        let plan = makePlan()
        let data = try JSONEncoder().encode(plan)
        XCTAssertEqual(try JSONDecoder().decode(StoredMealPlan.self, from: data), plan)
    }
}
