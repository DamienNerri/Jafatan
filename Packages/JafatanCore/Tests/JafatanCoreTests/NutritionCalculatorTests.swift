import XCTest
@testable import JafatanCore

final class NutritionCalculatorTests: XCTestCase {

    private func profile(
        weight: Double = 80, height: Double = 180, age: Int = 30,
        sex: Sex = .male, activity: ActivityLevel = .moderate
    ) throws -> BodyProfile {
        try BodyProfile(weightKg: weight, heightCm: height, ageYears: age, sex: sex, activity: activity)
    }

    // MARK: - Métabolisme de base

    func testBasalMetabolicRateMale() throws {
        // 10*80 + 6.25*180 - 5*30 + 5 = 1780
        XCTAssertEqual(NutritionCalculator.basalMetabolicRate(try profile()), 1780, accuracy: 0.001)
    }

    func testBasalMetabolicRateFemale() throws {
        // 10*60 + 6.25*165 - 5*30 - 161 = 1320.25
        let p = try profile(weight: 60, height: 165, sex: .female)
        XCTAssertEqual(NutritionCalculator.basalMetabolicRate(p), 1320.25, accuracy: 0.001)
    }

    func testTotalDailyEnergyExpenditureUsesActivityFactor() throws {
        let p = try profile(activity: .moderate)
        XCTAssertEqual(NutritionCalculator.totalDailyEnergyExpenditure(p), 1780 * 1.55, accuracy: 0.001)
    }

    // MARK: - Objectifs

    func testWeightLossAppliesDeficit() throws {
        let p = try profile()
        let tdee = NutritionCalculator.totalDailyEnergyExpenditure(p)
        XCTAssertEqual(NutritionCalculator.targetCalories(p, goal: .loseWeight, pace: .moderate), tdee * 0.85, accuracy: 0.001)
    }

    func testMassGainAppliesSurplus() throws {
        let p = try profile()
        let tdee = NutritionCalculator.totalDailyEnergyExpenditure(p)
        XCTAssertEqual(NutritionCalculator.targetCalories(p, goal: .gainMass, pace: .moderate), tdee * 1.10, accuracy: 0.001)
    }

    func testFasterPaceMeansLowerCaloriesForWeightLoss() throws {
        let p = try profile()
        let slow = NutritionCalculator.targetCalories(p, goal: .loseWeight, pace: .slow)
        let fast = NutritionCalculator.targetCalories(p, goal: .loseWeight, pace: .fast)
        XCTAssertLessThan(fast, slow)
    }

    // MARK: - Garde-fous santé

    func testWeightLossNeverGoesBelowSexFloor() throws {
        // Petite femme âgée et sédentaire : le déficit rapide passerait sous 1200 kcal.
        let p = try profile(weight: 50, height: 155, age: 60, sex: .female, activity: .sedentary)
        let target = NutritionCalculator.targetCalories(p, goal: .loseWeight, pace: .fast)
        XCTAssertEqual(target, 1200, accuracy: 0.001)
    }

    func testWeightLossNeverGoesBelowSexFloorForAnyPace() throws {
        for sex in Sex.allCases {
            for pace in Pace.allCases {
                let p = try profile(weight: 120, height: 190, age: 25, sex: sex, activity: .sedentary)
                let target = NutritionCalculator.targetCalories(p, goal: .loseWeight, pace: pace)
                XCTAssertGreaterThanOrEqual(target, NutritionCalculator.minimumCalories(for: sex))
            }
        }
    }

    func testDeficitAndSurplusStayModerate() {
        for pace in Pace.allCases {
            XCTAssertGreaterThanOrEqual(NutritionCalculator.adjustment(goal: .loseWeight, pace: pace), -0.20)
            XCTAssertLessThanOrEqual(NutritionCalculator.adjustment(goal: .gainMass, pace: pace), 0.15)
        }
    }

    // MARK: - Macros

    func testMacrosAddUpToCalories() throws {
        for goal in Goal.allCases {
            let t = NutritionCalculator.targets(try profile(), goal: goal, pace: .moderate)
            let fromMacros = t.proteinG * 4 + t.carbsG * 4 + t.fatG * 9
            XCTAssertEqual(Double(fromMacros), Double(t.calories), accuracy: 10)
        }
    }

    func testProteinDependsOnGoal() throws {
        let p = try profile(weight: 80)
        XCTAssertEqual(NutritionCalculator.targets(p, goal: .loseWeight, pace: .slow).proteinG, 160)
        XCTAssertEqual(NutritionCalculator.targets(p, goal: .gainMass, pace: .slow).proteinG, 144)
    }

    func testBasalMetabolicRateIsNoLongerAFloor() throws {
        // BMR 2080 ; sédentaire, allure rapide : 2080 × 1,2 × 0,8 = 1996,8 kcal.
        let p = try profile(weight: 110, height: 180, age: 30, activity: .sedentary)
        XCTAssertEqual(NutritionCalculator.targetCalories(p, goal: .loseWeight, pace: .fast), 1996.8, accuracy: 0.001)
    }

    func testProteinWeightIsCappedAtBMI25() throws {
        // 110 kg pour 180 cm : IMC 34 → poids de référence 25 × 1,8² = 81 kg → 162 g (et non 220 g).
        let p = try profile(weight: 110, height: 180, age: 30, activity: .light)
        XCTAssertEqual(NutritionCalculator.proteinReferenceWeightKg(p), 81, accuracy: 0.0001)
        XCTAssertEqual(
            NutritionCalculator.targets(p, goal: .loseWeight, pace: .fast),
            NutritionTargets(calories: 2288, proteinG: 162, carbsG: 266, fatG: 64)
        )
        // Sous un IMC de 25 : poids réel.
        XCTAssertEqual(NutritionCalculator.proteinReferenceWeightKg(try profile()), 80)
    }

    // MARK: - Validation du profil

    func testRejectsMinors() {
        XCTAssertThrowsError(try profile(age: 17)) { error in
            XCTAssertEqual(error as? BodyProfileError, .ageOutOfRange)
        }
    }

    func testRejectsAbsurdValues() {
        XCTAssertThrowsError(try profile(weight: 10))
        XCTAssertThrowsError(try profile(height: 300))
    }
}
