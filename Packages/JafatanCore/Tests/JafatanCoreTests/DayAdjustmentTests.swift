import Foundation
import XCTest
@testable import JafatanCore

final class DayAdjustmentTests: XCTestCase {

    private func meal(_ id: Int, kcal: Double = 600, servings: Double = 1, base: Double? = nil) -> RemainingMeal {
        RemainingMeal(id: id, kcalPerServing: kcal, servings: servings, baseServings: base ?? servings)
    }

    /// Calories de la journée après ajustement.
    private func dayKcal(consumed: Double, _ remaining: [RemainingMeal], _ adjustments: [ServingsAdjustment]) -> Double {
        let byId = Dictionary(uniqueKeysWithValues: adjustments.map { ($0.mealId, $0.servings) })
        return consumed + remaining.reduce(0.0) { $0 + $1.kcalPerServing * (byId[$1.id] ?? $1.servings) }
    }

    private func assertWithinThirty(_ adjustments: [ServingsAdjustment], _ remaining: [RemainingMeal],
                                    file: StaticString = #filePath, line: UInt = #line) {
        for adjustment in adjustments {
            let base = remaining.first { $0.id == adjustment.mealId }!.baseServings
            XCTAssertGreaterThanOrEqual(adjustment.servings, base * 0.7 - 1e-9, file: file, line: line)
            XCTAssertLessThanOrEqual(adjustment.servings, base * 1.3 + 1e-9, file: file, line: line)
            let quarters = adjustment.servings / 0.25
            XCTAssertEqual(quarters, quarters.rounded(), accuracy: 1e-9, "portions au quart", file: file, line: line)
        }
    }

    // MARK: - Excès et repas sauté

    func testExcessLowersRemainingMeals() {
        // Cible 2000 : petit-déjeuner de 1200 kcal au lieu de 800 → f = 800 / 1200 ≈ 0,67, borné à −30 %.
        let remaining = [meal(1), meal(2)]
        let result = DayAdjustment.adjust(consumedKcal: 1200, remaining: remaining, targetKcal: 2000, floorKcal: 1500)
        XCTAssertEqual(result, [ServingsAdjustment(mealId: 1, servings: 0.75), ServingsAdjustment(mealId: 2, servings: 0.75)])
        assertWithinThirty(result, remaining)
    }

    func testBigExcessIsBoundedToMinusThirtyPercent() {
        // Consommé au-dessus de la cible : on n'affame pas la suite, −30 % au plus (0,75 au quart).
        let remaining = [meal(1, servings: 2), meal(2)]
        let result = DayAdjustment.adjust(consumedKcal: 2500, remaining: remaining, targetKcal: 2000, floorKcal: 1500)
        // 2 portions : borne 1,4 → 1,5 (arrondie vers l'intérieur) ; 1 portion : 0,7 → 0,75.
        XCTAssertEqual(result, [ServingsAdjustment(mealId: 1, servings: 1.5), ServingsAdjustment(mealId: 2, servings: 0.75)])
        assertWithinThirty(result, remaining)
    }

    func testSkippedMealRaisesRemainingBoundedToPlusThirtyPercent() {
        // Petit-déjeuner sauté : f = 2000 / 1200 ≈ 1,67, borné à +30 % (1,25 au quart).
        let remaining = [meal(1), meal(2)]
        let result = DayAdjustment.adjust(consumedKcal: 0, remaining: remaining, targetKcal: 2000, floorKcal: 1500)
        XCTAssertEqual(result, [ServingsAdjustment(mealId: 1, servings: 1.25), ServingsAdjustment(mealId: 2, servings: 1.25)])
        assertWithinThirty(result, remaining)
    }

    func testSmallDifferenceKeepsServings() {
        // f = 1150 / 1200 ≈ 0,96 → 1 portion au quart le plus proche : rien ne change.
        let result = DayAdjustment.adjust(consumedKcal: 850, remaining: [meal(1), meal(2)], targetKcal: 2000, floorKcal: 1500)
        XCTAssertEqual(result, [])
    }

    func testBaseIsOriginalServingsNotAdjustedOnes() {
        // Dîner déjà baissé à 0,75 (origine 1) ; le déjeuner est sauté : il remonte jusqu'à 1,25,
        // soit +30 % des portions d'ORIGINE (et non de 0,75).
        let remaining = [meal(2, servings: 0.75, base: 1)]
        let result = DayAdjustment.adjust(consumedKcal: 800, remaining: remaining, targetKcal: 2000, floorKcal: 1500)
        XCTAssertEqual(result, [ServingsAdjustment(mealId: 2, servings: 1.25)])
    }

    // MARK: - Plancher calorique

    func testFloorIsNeverCrossedEvenWhenMinusThirtyWouldAllowIt() {
        // Cible incohérente (sous le plancher) : la cible voudrait f = 0,4, le plancher impose f ≥ 0,7.
        let remaining = [meal(1, kcal: 500), meal(2, kcal: 500)]
        let result = DayAdjustment.adjust(consumedKcal: 800, remaining: remaining, targetKcal: 1200, floorKcal: 1500)
        XCTAssertGreaterThanOrEqual(dayKcal(consumed: 800, remaining, result), 1500 - 1e-6)
        assertWithinThirty(result, remaining)
    }

    func testRoundingNeverGoesUnderFloor() {
        // f = 680 / 800 = 0,85 → au plus proche 0,75 (1600 kcal < plancher 1680) → au quart supérieur : 1.
        let remaining = [meal(1, kcal: 400, servings: 1.25, base: 1), meal(2, kcal: 400)]
        let result = DayAdjustment.adjust(consumedKcal: 1000, remaining: remaining, targetKcal: 1680, floorKcal: 1680)
        XCTAssertEqual(result, [ServingsAdjustment(mealId: 1, servings: 1)])
        XCTAssertGreaterThanOrEqual(dayKcal(consumed: 1000, remaining, result), 1680 - 1e-6)
    }

    func testFloorFromNutritionCalculatorIsRespected() throws {
        // Le plancher vient de JafatanCore (jamais dupliqué) : homme de 80 kg, perte de poids.
        let body = try BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .sedentary)
        let floor = NutritionCalculator.dailyCalorieFloor(body, goal: .loseWeight)
        let target = NutritionCalculator.targetCalories(body, goal: .loseWeight, pace: .fast)
        let remaining = [meal(1, kcal: 600), meal(2, kcal: 600)]
        for consumed in stride(from: 0.0, through: 3000, by: 50) {
            let result = DayAdjustment.adjust(consumedKcal: consumed, remaining: remaining, targetKcal: target, floorKcal: floor)
            let before = dayKcal(consumed: consumed, remaining, [])
            // Jamais d'ajustement qui fasse passer la journée sous le plancher.
            if before >= floor {
                XCTAssertGreaterThanOrEqual(dayKcal(consumed: consumed, remaining, result), floor - 1e-6, "consommé \(consumed)")
            }
            assertWithinThirty(result, remaining)
        }
    }

    // MARK: - Quarts et bornes

    func testBoundsAreRoundedInward() {
        XCTAssertEqual(DayAdjustment.bounds(base: 1)?.min, 0.75)
        XCTAssertEqual(DayAdjustment.bounds(base: 1)?.max, 1.25)
        XCTAssertEqual(DayAdjustment.bounds(base: 1.5)?.min, 1.25)
        XCTAssertEqual(DayAdjustment.bounds(base: 1.5)?.max, 1.75)
        XCTAssertEqual(DayAdjustment.bounds(base: 2.5)?.min, 1.75)
        XCTAssertEqual(DayAdjustment.bounds(base: 2.5)?.max, 3.25)
        // Jamais sous 0,25 ni au-dessus de 4 portions.
        XCTAssertEqual(DayAdjustment.bounds(base: 0.25)?.min, 0.25)
        XCTAssertEqual(DayAdjustment.bounds(base: 0.25)?.max, 0.25)
        XCTAssertEqual(DayAdjustment.bounds(base: 4)?.max, 4)
        XCTAssertNil(DayAdjustment.bounds(base: 0))
    }

    func testServingsAreQuarters() {
        let remaining = [meal(1, kcal: 430, servings: 1.5), meal(2, kcal: 370, servings: 2.5), meal(3, kcal: 120, servings: 0.75)]
        for consumed in stride(from: 0.0, through: 3000, by: 37) {
            let result = DayAdjustment.adjust(consumedKcal: consumed, remaining: remaining, targetKcal: 2100, floorKcal: 1500)
            assertWithinThirty(result, remaining)
            XCTAssertTrue(result.allSatisfy { (0.25...4).contains($0.servings) })
        }
    }

    // MARK: - Cas limites

    func testNoRemainingMealMeansNoAdjustment() {
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: 2500, remaining: [], targetKcal: 2000, floorKcal: 1500), [])
    }

    func testAbsurdValuesMeanNoAdjustment() {
        let remaining = [meal(1), meal(2)]
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: .nan, remaining: remaining, targetKcal: 2000, floorKcal: 1500), [])
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: -100, remaining: remaining, targetKcal: 2000, floorKcal: 1500), [])
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: 500, remaining: remaining, targetKcal: 0, floorKcal: 1500), [])
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: 500, remaining: remaining, targetKcal: .infinity, floorKcal: 1500), [])
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: 500, remaining: remaining, targetKcal: 2000, floorKcal: .nan), [])
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: 500, remaining: [meal(1, kcal: -600)], targetKcal: 2000, floorKcal: 1500), [])
        XCTAssertEqual(DayAdjustment.adjust(consumedKcal: 500, remaining: [meal(1, servings: 0)], targetKcal: 2000, floorKcal: 1500), [])
    }

    // MARK: - Depuis le plan : même jour uniquement

    private let monday = PlanDay(year: 2026, month: 12, day: 21)!
    /// 200 kcal pour 100 g.
    private let rice = Food(id: 1, name: "Riz cuit", aisle: .grocery,
                            kcalPer100g: 200, proteinGPer100g: 10, carbsGPer100g: 20, fatGPer100g: 5)
    /// 1 portion : 200 g de riz → 400 kcal.
    private var bowl: Recipe {
        Recipe(id: 10, title: "Bol de riz", servings: 1, durationMinutes: 10, steps: [],
               ingredients: [Ingredient(foodId: 1, quantity: 200, unit: .g)])
    }

    private func makePlan(logs: [MealLogRecord] = []) -> StoredMealPlan {
        let tuesday = monday.adding(days: 1)
        return StoredMealPlan(
            id: 1, startDate: monday, days: 2,
            meals: [
                PlannedMeal(id: 1, date: monday, mealType: .breakfast, recipeId: 10, servings: 1),
                PlannedMeal(id: 2, date: monday, mealType: .lunch, recipeId: 10, servings: 1),
                PlannedMeal(id: 3, date: monday, mealType: .dinner, recipeId: 10, servings: 1),
                PlannedMeal(id: 5, date: monday, mealType: .lunch, recipeId: 10, servings: 1, status: .replaced),
                PlannedMeal(id: 6, date: monday, mealType: .snack, recipeId: 10, servings: 1, status: .skipped),
                PlannedMeal(id: 4, date: tuesday, mealType: .lunch, recipeId: 10, servings: 1),
            ],
            recipes: [bowl], foods: [rice], logs: logs
        )
    }

    func testOnlyPlannedMealsOfSameDayAreAdjusted() throws {
        let plan = makePlan()
        let breakfast = plan.meals[0]
        // Petit-déjeuner de 800 kcal au lieu de 400 ; cible 1200 → f = 400 / 800 = 0,5 → 0,75.
        let entry = MealLogEntry(foodId: 1, quantity: 400, unit: .g,
                                 values: NutritionValues(kcal: 800, proteinG: 40, carbsG: 80, fatG: 20))
        let result = DayAdjustment.adjustments(logging: breakfast, entry: entry, in: plan, targetKcal: 1200, floorKcal: 900)
        XCTAssertEqual(result, [ServingsAdjustment(mealId: 2, servings: 0.75), ServingsAdjustment(mealId: 3, servings: 0.75)])
        // Le repas du lendemain (4), le repas remplacé (5) et le repas sauté (6) ne sont jamais touchés.
        XCTAssertFalse(result.contains { [4, 5, 6].contains($0.mealId) })
    }

    func testConsumedUsesLogsOfEatenMeals() throws {
        let eatenPlan = StoredMealPlan(
            id: 1, startDate: monday, days: 1,
            meals: [
                PlannedMeal(id: 1, date: monday, mealType: .breakfast, recipeId: 10, servings: 1, status: .eaten),
                PlannedMeal(id: 2, date: monday, mealType: .lunch, recipeId: 10, servings: 1, status: .skipped),
                PlannedMeal(id: 3, date: monday, mealType: .dinner, recipeId: 10, servings: 1),
            ],
            recipes: [bowl], foods: [rice],
            logs: [MealLogRecord(mealId: 1, kcal: 650, proteinG: 1, carbsG: 1, fatG: 1)]
        )
        XCTAssertEqual(try DayAdjustment.consumedKcal(on: monday, in: eatenPlan), 650, accuracy: 1e-9)
        let remaining = try DayAdjustment.remainingMeals(on: monday, in: eatenPlan, excluding: nil)
        XCTAssertEqual(remaining, [RemainingMeal(id: 3, kcalPerServing: 400, servings: 1, baseServings: 1)])
    }

    func testSkippingWithoutRemainingMealsAdjustsNothing() {
        let plan = makePlan()
        // Le repas du mardi est le seul du jour : rien à ajuster, et le lundi n'est jamais touché.
        let result = DayAdjustment.adjustments(logging: plan.meals[5], entry: nil, in: plan, targetKcal: 2000, floorKcal: 1500)
        XCTAssertEqual(result, [])
    }

    // MARK: - Message

    func testMessages() {
        let remaining = [meal(1), meal(2)]
        let lower = [ServingsAdjustment(mealId: 1, servings: 0.75)]
        let higher = [ServingsAdjustment(mealId: 1, servings: 1.25)]
        XCTAssertEqual(DayAdjustment.message(outcome: .other, adjustments: lower, remaining: remaining),
                       "C'est noté ! On allège un peu la suite de ta journée, sans te priver.")
        XCTAssertEqual(DayAdjustment.message(outcome: .skipped, adjustments: higher, remaining: remaining),
                       "Pas de souci, on ajuste tes prochains repas pour que tu gardes de l'énergie.")
        XCTAssertEqual(DayAdjustment.message(outcome: .other, adjustments: higher, remaining: remaining),
                       DayAdjustment.richerMessage)
        XCTAssertEqual(DayAdjustment.message(outcome: .asPlanned, adjustments: [], remaining: remaining),
                       DayAdjustment.asPlannedMessage)
        XCTAssertEqual(DayAdjustment.message(outcome: .skipped, adjustments: [], remaining: []),
                       DayAdjustment.skippedMessage)
        XCTAssertEqual(DayAdjustment.message(outcome: .other, adjustments: [], remaining: []),
                       DayAdjustment.otherMessage)
    }

    func testMessagesAreNeverGuiltInducing() {
        let forbidden = ["écart", "rattrap", "compens", "faute", "culpabil", "trich", "puni", "interdit", "craqu", "mauvais"]
        XCTAssertEqual(DayAdjustment.allMessages.count, 6)
        for message in DayAdjustment.allMessages {
            let lower = message.lowercased()
            for word in forbidden {
                XCTAssertFalse(lower.contains(word), "« \(message) » contient « \(word) »")
            }
            // Tutoiement : jamais de vouvoiement.
            XCTAssertFalse(lower.contains("vous"), message)
        }
    }
}
