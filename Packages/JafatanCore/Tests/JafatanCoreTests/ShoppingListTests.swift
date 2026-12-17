import XCTest
@testable import JafatanCore

final class ShoppingListTests: XCTestCase {

    // MARK: - Données de test

    private static func day(_ text: String) -> PlanDay {
        PlanDay(string: text)!
    }

    private let start = ShoppingListTests.day("2026-12-16")

    /// Recettes fictives : id → recette.
    private let recipes: [Int: ShoppingRecipe] = [
        // 500 g de solide, 1 portion
        10: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 1, quantity: 500, unit: .g)]),
        // 1 kg de solide, 1 portion
        11: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 1, quantity: 1, unit: .kg)]),
        // Lait : 25 cl + 1 c. à soupe + 0,5 l, 1 portion
        12: ShoppingRecipe(servings: 1, ingredients: [
            Ingredient(foodId: 4, quantity: 25, unit: .cl),
            Ingredient(foodId: 4, quantity: 1, unit: .tablespoon),
            Ingredient(foodId: 4, quantity: 0.5, unit: .l)
        ]),
        // 2 œufs, 1 portion
        13: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 3, quantity: 2, unit: .piece)]),
        // 1 œuf, 1 portion
        14: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 3, quantity: 1, unit: .piece)]),
        // 200 g d'œuf, 1 portion
        15: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 3, quantity: 200, unit: .g)]),
        // Recette 4 portions : 400 g de fromage, 4 œufs
        16: ShoppingRecipe(servings: 4, ingredients: [
            Ingredient(foodId: 5, quantity: 400, unit: .g),
            Ingredient(foodId: 3, quantity: 4, unit: .piece)
        ]),
        // 100 g de solide, 1 portion
        17: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 1, quantity: 100, unit: .g)])
    ]

    private func meal(_ date: PlanDay, _ recipeId: Int, servings: Double = 1,
                      status: MealStatus = .planned, type: MealType = .lunch) -> PlannedMeal {
        PlannedMeal(date: date, mealType: type, recipeId: recipeId, servings: servings, status: status)
    }

    private func list(_ meals: [PlannedMeal], days: Int = 7, today: PlanDay? = nil,
                      recipes: [Int: ShoppingRecipe]? = nil,
                      foods: [Int: Food] = TestFoods.all) throws -> [ShoppingSection] {
        try ShoppingListCalculator.list(
            meals: meals,
            recipes: recipes ?? self.recipes,
            foods: foods,
            period: ShoppingPeriod(start: start, days: days),
            today: today ?? start
        )
    }

    private func items(_ sections: [ShoppingSection]) -> [ShoppingItem] {
        sections.flatMap { $0.items }
    }

    private func assertItem(_ item: ShoppingItem?, food: Int, _ quantity: Double, _ unit: IngredientUnit,
                            file: StaticString = #filePath, line: UInt = #line) {
        guard let item else { return XCTFail("article manquant", file: file, line: line) }
        XCTAssertEqual(item.food.id, food, file: file, line: line)
        XCTAssertEqual(item.quantity, quantity, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(item.unit, unit, file: file, line: line)
    }

    // MARK: - Addition avec conversions

    func testMassesAreAddedAndConverted() throws {
        // 500 g + 1 kg = 1,5 kg
        let result = items(try list([meal(start, 10), meal(start.adding(days: 1), 11)]))
        XCTAssertEqual(result.count, 1)
        assertItem(result.first, food: 1, 1.5, .kg)
    }

    func testVolumesAreAddedAndConverted() throws {
        // 25 cl + 1 c. à soupe + 0,5 l = 765 ml → 770 ml
        let result = items(try list([meal(start, 12)]))
        XCTAssertEqual(result.count, 1)
        assertItem(result.first, food: 4, 770, .ml)
    }

    func testPiecesAreAdded() throws {
        let result = items(try list([meal(start, 13), meal(start, 14, type: .dinner)]))
        XCTAssertEqual(result.count, 1)
        assertItem(result.first, food: 3, 3, .piece)
    }

    // MARK: - Unités incompatibles

    func testIncompatibleUnitsStaySeparate() throws {
        // 200 g d'œuf et 2 œufs : pas de conversion par poids unitaire → 2 lignes
        let result = items(try list([meal(start, 15), meal(start, 13)]))
        XCTAssertEqual(result.count, 2)
        assertItem(result[0], food: 3, 200, .g)
        assertItem(result[1], food: 3, 2, .piece)
    }

    // MARK: - Période

    func testPeriodBoundsAreRespected() throws {
        let meals = [
            meal(start.adding(days: -1), 17),       // avant la période
            meal(start, 17),                        // premier jour inclus
            meal(start.adding(days: 2), 17),        // dernier jour inclus (3 jours)
            meal(start.adding(days: 3), 17),        // start + days : exclu
            meal(start.adding(days: 10), 17)        // bien après : exclu
        ]
        let result = items(try list(meals, days: 3, today: start.adding(days: -5)))
        XCTAssertEqual(result.count, 1)
        assertItem(result.first, food: 1, 200, .g)
    }

    func testPastMealsAreExcluded() throws {
        // Aujourd'hui = 2e jour : le repas du 1er jour est passé, ceux du jour même sont gardés.
        let today = start.adding(days: 1)
        let meals = [meal(start, 17), meal(today, 17, type: .breakfast), meal(start.adding(days: 2), 17)]
        let result = items(try list(meals, today: today))
        assertItem(result.first, food: 1, 200, .g)
    }

    func testFullyPastPeriodGivesEmptyList() throws {
        // Aujourd'hui après la fin de la période : tous les repas sont passés.
        let meals = [meal(start, 17), meal(start.adding(days: 2), 17)]
        XCTAssertEqual(try list(meals, days: 3, today: start.adding(days: 3)), [])
        XCTAssertEqual(try list(meals, days: 3, today: start.adding(days: 30)), [])
    }

    func testPeriodValidation() {
        XCTAssertFalse(ShoppingPeriod(start: start, days: 0).isValid)
        XCTAssertTrue(ShoppingPeriod(start: start, days: 1).isValid)
        XCTAssertTrue(ShoppingPeriod(start: start, days: 14).isValid)
        XCTAssertFalse(ShoppingPeriod(start: start, days: 15).isValid)
        XCTAssertFalse(ShoppingPeriod.isValid(days: -1))
    }

    func testStartChoicesCoverTwoWeeksFromToday() {
        let choices = ShoppingPeriod.startChoices(today: start)
        XCTAssertEqual(choices.count, 14)
        XCTAssertEqual(choices.first, start)
        XCTAssertEqual(choices.last, start.adding(days: 13))
        XCTAssertTrue(ShoppingPeriod.isValidStart(start, today: start))
        XCTAssertTrue(ShoppingPeriod.isValidStart(start.adding(days: 13), today: start))
        XCTAssertFalse(ShoppingPeriod.isValidStart(start.adding(days: 14), today: start))
        XCTAssertFalse(ShoppingPeriod.isValidStart(start.adding(days: -1), today: start))
    }

    func testListFromStoredPlanUsesItsRecipesAndFoods() throws {
        let recipe = Recipe(id: 17, title: "Solide", servings: 1, durationMinutes: 5, steps: [],
                            ingredients: [Ingredient(foodId: 1, quantity: 100, unit: .g)])
        let plan = StoredMealPlan(id: 1, startDate: start, days: 7,
                                  meals: [meal(start, 17), meal(start.adding(days: 1), 17, servings: 2)],
                                  recipes: [recipe], foods: [TestFoods.solid])
        let sections = try ShoppingListCalculator.list(
            plan: plan, period: ShoppingPeriod(start: start, days: 7), today: start)
        assertItem(items(sections).first, food: 1, 300, .g)
        let oneDay = try ShoppingListCalculator.list(
            plan: plan, period: ShoppingPeriod(start: start, days: 1), today: start)
        assertItem(items(oneDay).first, food: 1, 100, .g)
    }

    // MARK: - Statuts

    func testReplacedAndEatenMealsAreExcluded() throws {
        let meals = [
            meal(start, 17),
            meal(start, 10, status: .replaced),
            meal(start, 11, status: .eaten)
        ]
        let result = items(try list(meals))
        XCTAssertEqual(result.count, 1)
        assertItem(result.first, food: 1, 100, .g)
    }

    // MARK: - Portions

    func testServingsScaleQuantities() throws {
        // Recette 4 portions (400 g de fromage, 4 œufs), repas de 2 portions → moitié.
        let result = items(try list([meal(start, 16, servings: 2)]))
        XCTAssertEqual(result.count, 2)
        assertItem(result.first { $0.food.id == 5 }, food: 5, 200, .g)
        assertItem(result.first { $0.food.id == 3 }, food: 3, 2, .piece)
    }

    // MARK: - Arrondis

    func testPurchasableRounding() {
        func check(_ amount: Double, _ family: ShoppingListCalculator.UnitFamily,
                   _ quantity: Double, _ unit: IngredientUnit, line: UInt = #line) {
            let (q, u) = ShoppingListCalculator.purchasable(amount, family: family)
            XCTAssertEqual(q, quantity, accuracy: 1e-9, line: line)
            XCTAssertEqual(u, unit, line: line)
        }
        check(123, .mass, 130, .g)
        check(120, .mass, 120, .g)
        check(0.4, .mass, 10, .g)
        check(1040, .mass, 1.1, .kg)
        check(1000, .mass, 1.0, .kg)
        check(995, .mass, 1.0, .kg)
        check(765, .volume, 770, .ml)
        check(1250, .volume, 1.3, .l)
        check(2.2, .piece, 3, .piece)
        check(3, .piece, 3, .piece)
        check(0.5, .piece, 1, .piece)
        // Erreur d'arrondi binaire : 0,1 + 0,2 kg ne doit pas donner 310 g.
        check((0.1 + 0.2) * 1000, .mass, 300, .g)
    }

    func testRoundingHappensAfterAddition() throws {
        // 3 repas de 1/3 de portion d'une recette à 1 œuf : 1 œuf, pas 3.
        let meals = (0..<3).map { meal(start.adding(days: $0), 14, servings: 1.0 / 3.0) }
        assertItem(items(try list(meals)).first, food: 3, 1, .piece)
    }

    // MARK: - Rayons et tri

    func testGroupedByAisleInOrderAndSortedByName() throws {
        let foods: [Int: Food] = [
            1: Food(id: 1, name: "Pâtes", aisle: .grocery, kcalPer100g: 0, proteinGPer100g: 0,
                    carbsGPer100g: 0, fatGPer100g: 0),
            2: Food(id: 2, name: "fraise", aisle: .fruitsVegetables, kcalPer100g: 0, proteinGPer100g: 0,
                    carbsGPer100g: 0, fatGPer100g: 0),
            3: Food(id: 3, name: "Épinards", aisle: .fruitsVegetables, kcalPer100g: 0, proteinGPer100g: 0,
                    carbsGPer100g: 0, fatGPer100g: 0),
            4: Food(id: 4, name: "Courgette", aisle: .fruitsVegetables, kcalPer100g: 0, proteinGPer100g: 0,
                    carbsGPer100g: 0, fatGPer100g: 0),
            5: Food(id: 5, name: "Yaourt", aisle: .dairyEggs, kcalPer100g: 0, proteinGPer100g: 0,
                    carbsGPer100g: 0, fatGPer100g: 0)
        ]
        let recipes: [Int: ShoppingRecipe] = [
            1: ShoppingRecipe(servings: 1, ingredients: [1, 2, 3, 4, 5].map {
                Ingredient(foodId: $0, quantity: 100, unit: .g)
            })
        ]
        let sections = try list([meal(start, 1)], recipes: recipes, foods: foods)
        XCTAssertEqual(sections.map { $0.aisle }, [.fruitsVegetables, .dairyEggs, .grocery])
        XCTAssertEqual(sections[0].items.map { $0.food.name }, ["Courgette", "Épinards", "fraise"])
        XCTAssertEqual(sections[1].items.map { $0.food.name }, ["Yaourt"])
        XCTAssertEqual(sections[2].items.map { $0.food.name }, ["Pâtes"])
    }

    func testSortKeyIgnoresCaseAccentsAndLigatures() {
        XCTAssertEqual(ShoppingListCalculator.sortKey("Épinards"), "epinards")
        XCTAssertEqual(ShoppingListCalculator.sortKey("Œuf"), "oeuf")
        XCTAssertLessThan(ShoppingListCalculator.sortKey("Œuf"), ShoppingListCalculator.sortKey("Olive"))
    }

    // MARK: - Cas limites

    func testNoMealsGivesEmptyList() throws {
        XCTAssertEqual(try list([]), [])
    }

    func testInvalidPeriodThrows() {
        for days in [0, 15, -1] {
            XCTAssertThrowsError(try list([], days: days), "\(days) jours") { error in
                XCTAssertEqual(error as? ShoppingListError, .invalidPeriod)
            }
        }
        XCTAssertNoThrow(try list([], days: 1))
        XCTAssertNoThrow(try list([], days: 14))
    }

    func testUnknownRecipeThrows() {
        XCTAssertThrowsError(try list([meal(start, 999)])) { error in
            XCTAssertEqual(error as? ShoppingListError, .unknownRecipe(999))
        }
    }

    func testUnknownFoodThrows() {
        let recipes = [1: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 42, quantity: 1, unit: .g)])]
        XCTAssertThrowsError(try list([meal(start, 1)], recipes: recipes)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .unknownFood(42))
        }
    }

    func testInvalidServingsThrow() {
        for servings in [0, -1, Double.nan, Double.infinity] {
            XCTAssertThrowsError(try list([meal(start, 17, servings: servings)]), "portions \(servings)") { error in
                XCTAssertEqual(error as? RecipeNutritionError, .invalidServings)
            }
        }
        let recipes = [1: ShoppingRecipe(servings: 0, ingredients: [Ingredient(foodId: 1, quantity: 1, unit: .g)])]
        XCTAssertThrowsError(try list([meal(start, 1)], recipes: recipes)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .invalidServings)
        }
    }

    func testInvalidIngredientQuantityThrows() {
        let recipes = [1: ShoppingRecipe(servings: 1, ingredients: [Ingredient(foodId: 1, quantity: 0, unit: .g)])]
        XCTAssertThrowsError(try list([meal(start, 1)], recipes: recipes)) { error in
            XCTAssertEqual(error as? RecipeNutritionError, .invalidQuantity)
        }
    }

    func testExcludedMealsAreNotValidated() throws {
        // Un repas remplacé dont la recette n'existe plus ne bloque pas la liste.
        XCTAssertEqual(try list([meal(start, 999, status: .replaced)]), [])
    }
}

final class MealPlanTests: XCTestCase {

    func testPlanDayParsingAndFormatting() {
        let day = PlanDay(string: "2026-12-16")
        XCTAssertEqual(day, PlanDay(year: 2026, month: 12, day: 16))
        XCTAssertEqual(day?.description, "2026-12-16")
        XCTAssertEqual(PlanDay(year: 2027, month: 1, day: 5)?.description, "2027-01-05")
    }

    func testInvalidPlanDaysAreRejected() {
        for text in ["2026-02-30", "2026-13-01", "2026-12-1", "16/12/2026", "", "2026-12-16T10:00:00Z", "abcd-ef-gh"] {
            XCTAssertNil(PlanDay(string: text), text)
        }
        XCTAssertNil(PlanDay(year: 2026, month: 2, day: 29))
        XCTAssertNotNil(PlanDay(year: 2028, month: 2, day: 29))
    }

    func testAddingDaysCrossesMonthsYearsAndLeapDays() {
        let day = PlanDay(string: "2026-12-30")!
        XCTAssertEqual(day.adding(days: 2), PlanDay(string: "2027-01-01"))
        XCTAssertEqual(day.adding(days: -30), PlanDay(string: "2026-11-30"))
        XCTAssertEqual(PlanDay(string: "2028-02-28")!.adding(days: 1), PlanDay(string: "2028-02-29"))
        XCTAssertEqual(day.adding(days: 0), day)
    }

    func testComparison() {
        XCTAssertLessThan(PlanDay(string: "2026-12-31")!, PlanDay(string: "2027-01-01")!)
        XCTAssertLessThan(PlanDay(string: "2026-11-30")!, PlanDay(string: "2026-12-01")!)
    }

    func testPlanDayFromDateUsesGivenTimeZone() {
        // 2026-12-16 23:30 UTC = 2026-12-17 00:30 à Paris.
        let date = Date(timeIntervalSince1970: 1_797_379_200 + 23 * 3600 + 1800)
        XCTAssertEqual(PlanDay(date, in: TimeZone(secondsFromGMT: 0)!), PlanDay(string: "2026-12-16"))
        XCTAssertEqual(PlanDay(date, in: TimeZone(secondsFromGMT: 3600)!), PlanDay(string: "2026-12-17"))
    }

    func testPeriodEndAndContains() {
        let period = ShoppingPeriod(start: PlanDay(string: "2026-12-30")!, days: 3)
        XCTAssertEqual(period.end, PlanDay(string: "2027-01-01"))
        XCTAssertTrue(period.contains(PlanDay(string: "2026-12-30")!))
        XCTAssertTrue(period.contains(PlanDay(string: "2027-01-01")!))
        XCTAssertFalse(period.contains(PlanDay(string: "2027-01-02")!))
        XCTAssertFalse(period.contains(PlanDay(string: "2026-12-29")!))
    }

    func testPlannedMealDecodesSupabaseRow() throws {
        let json = """
        {"id": 7, "plan_id": 3, "date": "2026-12-16", "meal_type": "dinner",
         "recipe_id": 12, "servings": 1.5, "status": "replaced"}
        """.data(using: .utf8)!
        let meal = try JSONDecoder().decode(PlannedMeal.self, from: json)
        XCTAssertEqual(meal, PlannedMeal(id: 7, date: PlanDay(string: "2026-12-16")!, mealType: .dinner,
                                         recipeId: 12, servings: 1.5, status: .replaced))
    }

    func testPlannedMealWithoutIdStillDecodes() throws {
        // Plan mis en cache avant JAF-21 : pas d'identifiant de repas.
        let json = """
        {"date": "2026-12-16", "meal_type": "lunch", "recipe_id": 12, "servings": 1, "status": "planned"}
        """.data(using: .utf8)!
        let meal = try JSONDecoder().decode(PlannedMeal.self, from: json)
        XCTAssertNil(meal.id)
        XCTAssertEqual(meal.mealType, .lunch)
        XCTAssertFalse(meal.isReplaceable)
    }

    func testPlannedMealRoundTripKeepsId() throws {
        let meal = PlannedMeal(id: 42, date: PlanDay(string: "2027-01-05")!, mealType: .lunch, recipeId: 3, servings: 1)
        let data = try JSONEncoder().encode(meal)
        XCTAssertEqual(try JSONDecoder().decode(PlannedMeal.self, from: data), meal)
        XCTAssertEqual(try JSONDecoder().decode(PlannedMeal.self, from: data).id, 42)
    }

    func testOnlyPlannedMealsWithIdAreReplaceable() {
        let day = PlanDay(string: "2027-01-05")!
        XCTAssertTrue(PlannedMeal(id: 1, date: day, mealType: .lunch, recipeId: 3, servings: 1).isReplaceable)
        XCTAssertFalse(PlannedMeal(date: day, mealType: .lunch, recipeId: 3, servings: 1).isReplaceable)
        XCTAssertFalse(PlannedMeal(id: 1, date: day, mealType: .lunch, recipeId: 3, servings: 1,
                                   status: .replaced).isReplaceable)
        XCTAssertFalse(PlannedMeal(id: 1, date: day, mealType: .lunch, recipeId: 3, servings: 1,
                                   status: .eaten).isReplaceable)
    }

    func testPlannedMealRejectsInvalidDate() {
        let json = """
        {"date": "2026-02-30", "meal_type": "lunch", "recipe_id": 1, "servings": 1, "status": "planned"}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try JSONDecoder().decode(PlannedMeal.self, from: json))
    }

    func testPlannedMealRoundTrip() throws {
        let meal = PlannedMeal(date: PlanDay(string: "2027-01-05")!, mealType: .snack, recipeId: 3, servings: 2)
        let data = try JSONEncoder().encode(meal)
        XCTAssertEqual(try JSONDecoder().decode(PlannedMeal.self, from: data), meal)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(text.contains("\"2027-01-05\""), text)
    }

    func testRawValuesMatchDatabaseChecks() {
        XCTAssertEqual(MealType.allCases.map { $0.rawValue }, ["breakfast", "lunch", "dinner", "snack"])
        XCTAssertEqual(MealStatus.allCases.map { $0.rawValue }, ["planned", "eaten", "replaced", "skipped"])
        for type in MealType.allCases { XCTAssertFalse(type.label.isEmpty) }
    }
}
