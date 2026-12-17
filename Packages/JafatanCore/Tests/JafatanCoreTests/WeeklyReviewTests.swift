import XCTest
@testable import JafatanCore

/// Bilan hebdomadaire (JAF-30). Mêmes cas que `supabase/functions/_shared/nutrition/weekly-review_test.ts`.
final class WeeklyReviewTests: XCTestCase {

    private let today = PlanDay(year: 2026, month: 12, day: 17)!
    private let measuredAt = Date(timeIntervalSince1970: 1_800_000_000)

    private func profile(
        weight: Double = 80, height: Double = 180, age: Int = 30,
        sex: Sex = .male, activity: ActivityLevel = .moderate
    ) throws -> BodyProfile {
        try BodyProfile(weightKg: weight, heightCm: height, ageYears: age, sex: sex, activity: activity)
    }

    private func smallWoman() throws -> BodyProfile {
        try profile(weight: 50, height: 155, age: 60, sex: .female, activity: .sedentary)
    }

    /// 6 pesées : 3 dans les 7 jours précédents (`previous`), 3 dans les 7 derniers jours (`current`).
    private func series(_ previous: Double, _ current: Double) throws -> [WeighIn] {
        try [13, 10, 8, 6, 3, 0].map { daysAgo in
            try WeighIn(day: today.adding(days: -daysAgo), weightKg: daysAgo >= 7 ? previous : current, measuredAt: measuredAt)
        }
    }

    private func stagnant(_ goal: Goal, _ changes: [Double] = [0.05, -0.05]) -> [PastWeeklyReview] {
        changes.map { PastWeeklyReview(goal: goal, changeKg: $0, decision: .none) }
    }

    private func review(
        body: BodyProfile? = nil,
        goal: Goal = .loseWeight,
        pace: Pace = .moderate,
        adjustment: Int = 0,
        weighIns: [WeighIn]? = nil,
        previous: [PastWeeklyReview] = []
    ) throws -> WeeklyReviewOutcome {
        WeeklyReview.evaluate(
            body: try body ?? profile(),
            goal: goal,
            pace: pace,
            adjustmentKcal: adjustment,
            weighIns: try weighIns ?? series(80.4, 80),
            today: today,
            previousReviews: previous
        )
    }

    // MARK: - Nouveaux garde-fous (NutritionCalculator)

    func testTargetWeeklyChange() throws {
        // Perte modérée : (2759 × 0,85 − 2759) × 7 / 7700 = −0,37623 kg/semaine.
        XCTAssertEqual(NutritionCalculator.targetWeeklyChangeKg(try profile(), goal: .loseWeight, pace: .moderate), -0.376227, accuracy: 0.00001)
        XCTAssertEqual(NutritionCalculator.targetWeeklyChangeKg(try profile(), goal: .gainMass, pace: .moderate), 0.250818, accuracy: 0.00001)
    }

    func testMaximumSpeeds() throws {
        XCTAssertEqual(NutritionCalculator.maxWeeklyLossRatio, 0.01)
        XCTAssertEqual(NutritionCalculator.maxWeeklyGainRatio, 0.005)
        XCTAssertEqual(NutritionCalculator.maxWeeklyChangeKg(try profile(), goal: .loseWeight), 0.8, accuracy: 0.001)
        XCTAssertEqual(NutritionCalculator.maxWeeklyChangeKg(try profile(), goal: .gainMass), 0.4, accuracy: 0.001)
    }

    func testExistingGuardsUnchanged() throws {
        XCTAssertEqual(NutritionCalculator.minimumCalories(for: .male), 1500)
        XCTAssertEqual(NutritionCalculator.minimumCalories(for: .female), 1200)
        XCTAssertEqual(NutritionCalculator.targetCalories(try profile(), goal: .loseWeight, pace: .moderate), 2759 * 0.85, accuracy: 0.001)
    }

    func testZeroAdjustmentGivesExactlyCurrentTargets() throws {
        for body in [try profile(), try profile(weight: 50, height: 155, age: 60, sex: .female)] {
            for goal in Goal.allCases {
                for pace in Pace.allCases {
                    XCTAssertEqual(
                        NutritionCalculator.targets(body, goal: goal, pace: pace, adjustmentKcal: 0),
                        NutritionCalculator.targets(body, goal: goal, pace: pace)
                    )
                }
            }
        }
    }

    func testAdjustmentAppliedAndClampedTo300() throws {
        let p = try profile()
        XCTAssertEqual(NutritionCalculator.targets(p, goal: .loseWeight, pace: .moderate, adjustmentKcal: 100).calories, 2445)
        XCTAssertEqual(NutritionCalculator.targets(p, goal: .loseWeight, pace: .moderate, adjustmentKcal: -300).calories, 2045)
        XCTAssertEqual(NutritionCalculator.targets(p, goal: .loseWeight, pace: .moderate, adjustmentKcal: -900).calories, 2045)
    }

    func testCeilings() throws {
        let p = try profile()
        let tdee = NutritionCalculator.totalDailyEnergyExpenditure(p)
        XCTAssertEqual(NutritionCalculator.adjustedCalories(p, goal: .loseWeight, pace: .slow, adjustmentKcal: 300), tdee, accuracy: 0.001)
        XCTAssertEqual(NutritionCalculator.adjustedCalories(p, goal: .gainMass, pace: .fast, adjustmentKcal: 300), tdee * 1.15, accuracy: 0.001)
    }

    func testFloorNeverCrossed() throws {
        let bodies = [
            try profile(),
            try smallWoman(),
            try profile(weight: 60, height: 165, sex: .female, activity: .sedentary),
        ]
        for body in bodies {
            for goal in Goal.allCases {
                for pace in Pace.allCases {
                    for adjustment in stride(from: -300, through: 300, by: 100) where adjustment != 0 {
                        let kcal = NutritionCalculator.adjustedCalories(body, goal: goal, pace: pace, adjustmentKcal: adjustment)
                        XCTAssertGreaterThanOrEqual(kcal, NutritionCalculator.dailyCalorieFloor(body, goal: goal))
                    }
                }
            }
        }
        // Petit profil : −300 kcal ramenés au plancher (métabolisme de base 1320,25).
        let p = try profile(weight: 60, height: 165, sex: .female, activity: .sedentary)
        XCTAssertEqual(NutritionCalculator.adjustedCalories(p, goal: .loseWeight, pace: .moderate, adjustmentKcal: -300), 1320.25, accuracy: 0.001)
    }

    // MARK: - Fenêtres et données minimales

    func testInsufficientData() throws {
        XCTAssertNil(WeeklyReview.windowAverages(Array(try series(80, 79).suffix(3)), today: today))
        let onlyRecent = try (0...4).map { try WeighIn(day: today.adding(days: -$0), weightKg: 80, measuredAt: measuredAt) }
        XCTAssertNil(WeeklyReview.windowAverages(onlyRecent, today: today))

        let result = try review(adjustment: 100, weighIns: onlyRecent)
        XCTAssertEqual(result.decision, .insufficientData)
        XCTAssertEqual(result.deltaKcal, 0)
        XCTAssertEqual(result.adjustmentAfterKcal, 100)
        XCTAssertNil(result.newWeightKg)
    }

    func testWeighInsOutsideTheTwoWeeksAreIgnored() throws {
        let weighIns = try series(81, 80) + [
            try WeighIn(day: today.adding(days: -20), weightKg: 120, measuredAt: measuredAt),
            try WeighIn(day: today.adding(days: 1), weightKg: 40, measuredAt: measuredAt),
        ]
        let averages = try XCTUnwrap(WeeklyReview.windowAverages(weighIns, today: today))
        XCTAssertEqual(averages.current, 80)
        XCTAssertEqual(averages.previous, 81)
    }

    func testReviewPossibleSevenDaysAfterThePreviousOne() {
        XCTAssertEqual(WeeklyReview.nextReviewDay(after: PlanDay(year: 2026, month: 12, day: 10)!), today)
        XCTAssertTrue(WeeklyReview.canReview(lastReview: nil, today: today))
        XCTAssertTrue(WeeklyReview.canReview(lastReview: PlanDay(year: 2026, month: 12, day: 10)!, today: today))
        XCTAssertFalse(WeeklyReview.canReview(lastReview: PlanDay(year: 2026, month: 12, day: 11)!, today: today))
    }

    // MARK: - Décisions

    func testLossOnTrackNoAdjustment() throws {
        let result = try review()
        XCTAssertEqual(result.decision, WeeklyReviewDecision.none)
        XCTAssertEqual(result.deltaKcal, 0)
        XCTAssertEqual(try XCTUnwrap(result.changeKg), -0.4, accuracy: 0.001)
        XCTAssertEqual(result.newWeightKg, 80)
        XCTAssertEqual(result.caloriesAfterKcal, 2345)
    }

    func testLossTooFastRaisesTargets() throws {
        let result = try review(weighIns: try series(81, 79.9))
        XCTAssertEqual(result.decision, .tooFast)
        XCTAssertEqual(result.deltaKcal, 100)
        XCTAssertEqual(result.adjustmentAfterKcal, 100)
        XCTAssertEqual(try XCTUnwrap(result.changeKg), -1.1, accuracy: 0.001)
        XCTAssertEqual(result.tooFastThresholdKg, 0.564024, accuracy: 0.00001)
        XCTAssertEqual(result.newWeightKg, 79.9)
        XCTAssertEqual(result.caloriesBeforeKcal, 2344)
        XCTAssertEqual(result.caloriesAfterKcal, 2444)
        XCTAssertFalse(result.adviseDoctor)
    }

    func testLossTooFastTwiceAdvisesDoctor() throws {
        let result = try review(
            weighIns: try series(81, 79.9),
            previous: [PastWeeklyReview(goal: .loseWeight, changeKg: -1, decision: .tooFast)]
        )
        XCTAssertTrue(result.adviseDoctor)
    }

    func testLossTooFastAtMaximumAdvisesDoctorOnFirstReview() throws {
        let result = try review(adjustment: 300, weighIns: try series(81, 79.9))
        XCTAssertEqual(result.decision, .tooFast)
        XCTAssertEqual(result.deltaKcal, 0)
        XCTAssertEqual(result.adjustmentAfterKcal, 300)
        XCTAssertEqual(result.caloriesAfterKcal, result.caloriesBeforeKcal)
        XCTAssertTrue(result.limitReached)
        XCTAssertTrue(result.adviseDoctor)
    }

    func testGainTooFastAtMinimumDoesNotAdviseDoctor() throws {
        let result = try review(goal: .gainMass, adjustment: -300, weighIns: try series(80, 80.5))
        XCTAssertEqual(result.decision, .tooFast)
        XCTAssertEqual(result.deltaKcal, 0)
        XCTAssertEqual(result.adjustmentAfterKcal, -300)
        XCTAssertTrue(result.limitReached)
        XCTAssertFalse(result.adviseDoctor)
    }

    func testGainTooFastLowersTargets() throws {
        let result = try review(goal: .gainMass, weighIns: try series(80, 80.5))
        XCTAssertEqual(result.decision, .tooFast)
        XCTAssertEqual(result.deltaKcal, -100)
        XCTAssertEqual(result.caloriesBeforeKcal, 3043)
        XCTAssertEqual(result.caloriesAfterKcal, 2943)
        XCTAssertFalse(result.adviseDoctor)
    }

    func testLossStagnationOnThreeReviews() throws {
        let result = try review(weighIns: try series(80, 80.05), previous: stagnant(.loseWeight))
        XCTAssertEqual(result.decision, .stagnation)
        XCTAssertEqual(result.deltaKcal, -100)
        XCTAssertEqual(result.newWeightKg, 80.1)
        XCTAssertEqual(result.caloriesBeforeKcal, 2346)
        XCTAssertEqual(result.caloriesAfterKcal, 2246)
    }

    func testGainStagnationOnThreeReviews() throws {
        let result = try review(goal: .gainMass, weighIns: try series(80, 80), previous: stagnant(.gainMass, [0, 0.09]))
        XCTAssertEqual(result.decision, .stagnation)
        XCTAssertEqual(result.deltaKcal, 100)
        XCTAssertEqual(result.caloriesAfterKcal, 3135)
    }

    func testStagnationOnTwoReviewsOnlyDoesNothing() throws {
        let twoOnly = try review(weighIns: try series(80, 80.05), previous: stagnant(.loseWeight, [0.05]))
        XCTAssertEqual(twoOnly.decision, WeeklyReviewDecision.none)
        XCTAssertEqual(twoOnly.deltaKcal, 0)

        let broken = try review(
            weighIns: try series(80, 80.05),
            previous: stagnant(.loseWeight, [0.05]) + [PastWeeklyReview(goal: .loseWeight, changeKg: -0.4, decision: .none)]
        )
        XCTAssertEqual(broken.decision, WeeklyReviewDecision.none)

        let otherGoal = try review(weighIns: try series(80, 80.05), previous: stagnant(.gainMass))
        XCTAssertEqual(otherGoal.decision, WeeklyReviewDecision.none)

        let justAdjusted = try review(
            weighIns: try series(80, 80.05),
            previous: [
                PastWeeklyReview(goal: .loseWeight, changeKg: 0, decision: .stagnation),
                PastWeeklyReview(goal: .loseWeight, changeKg: 0, decision: .none),
            ]
        )
        XCTAssertEqual(justAdjusted.decision, WeeklyReviewDecision.none)
    }

    func testWrongDirectionNoAdjustment() throws {
        let result = try review(weighIns: try series(80, 80.6))
        XCTAssertEqual(result.decision, WeeklyReviewDecision.none)
        XCTAssertEqual(result.deltaKcal, 0)
        XCTAssertTrue(result.wrongDirection)
    }

    func testFloorReachedNoAdjustment() throws {
        let result = try review(
            body: try smallWoman(),
            pace: .fast,
            adjustment: -200,
            weighIns: try series(50, 50),
            previous: stagnant(.loseWeight, [0, 0])
        )
        XCTAssertEqual(result.decision, .stagnation)
        XCTAssertEqual(result.deltaKcal, 0)
        XCTAssertEqual(result.adjustmentAfterKcal, -200)
        XCTAssertTrue(result.limitReached)
        XCTAssertEqual(result.caloriesAfterKcal, 1200)
    }

    func testStepAndCumulativeAdjustmentAreBounded() throws {
        let atMax = try review(goal: .gainMass, adjustment: 300, weighIns: try series(80, 80), previous: stagnant(.gainMass, [0, 0]))
        XCTAssertEqual(atMax.deltaKcal, 0)
        XCTAssertEqual(atMax.adjustmentAfterKcal, 300)
        XCTAssertTrue(atMax.limitReached)

        let outOfRange = try review(adjustment: 5000, weighIns: try series(81, 79.9))
        XCTAssertEqual(outOfRange.adjustmentBeforeKcal, 300)
        XCTAssertEqual(outOfRange.adjustmentAfterKcal, 300)

        for result in [try review(weighIns: try series(90, 70)), atMax, outOfRange] {
            XCTAssertLessThanOrEqual(abs(result.deltaKcal), 100)
        }
    }

    // MARK: - Profil et réponse du serveur

    func testProfileAdjustmentIsReadButNeverSent() throws {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"moderate",
         "food_preferences":{},"sport_preferences":{},"calorie_adjustment_kcal":100}
        """
        let row = try JSONDecoder().decode(ProfileRow.self, from: Data(json.utf8))
        XCTAssertEqual(row.calorieAdjustmentKcal, 100)
        let profile = try row.toUserProfile()
        XCTAssertEqual(profile.calorieAdjustmentKcal, 100)
        XCTAssertEqual(profile.targets.calories, 2445)
        // Préférences modifiées : l'ajustement est gardé.
        XCTAssertEqual(profile.with(food: nil).calorieAdjustmentKcal, 100)

        let resent = ProfileRow(profile: profile, userId: row.id)
        XCTAssertEqual(resent.calorieAdjustmentKcal, 100)
        for payload in [try JSONEncoder().encode(resent.updatePayload), try JSONEncoder().encode(resent.insertPayload)] {
            let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: payload) as? [String: Any])
            XCTAssertNil(object["calorie_adjustment_kcal"])
        }
    }

    func testProfileAdjustmentMissingOrOutOfRange() throws {
        let base = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"moderate"
        """
        let missing = try JSONDecoder().decode(ProfileRow.self, from: Data((base + "}").utf8))
        XCTAssertEqual(missing.calorieAdjustmentKcal, 0)
        let tooBig = try JSONDecoder().decode(ProfileRow.self, from: Data((base + #","calorie_adjustment_kcal":-9000}"#).utf8))
        XCTAssertEqual(tooBig.calorieAdjustmentKcal, -300)
    }

    func testOldCachedProfileDecodesWithZeroAdjustment() throws {
        let profile = UserProfile(body: try self.profile(), goal: .loseWeight, pace: .moderate, calorieAdjustmentKcal: 200)
        let data = try JSONEncoder().encode(profile)
        XCTAssertEqual(try JSONDecoder().decode(UserProfile.self, from: data), profile)

        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["calorieAdjustmentKcal"] = nil
        let legacy = try JSONDecoder().decode(UserProfile.self, from: try JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.calorieAdjustmentKcal, 0)
        XCTAssertEqual(legacy.targets, NutritionCalculator.targets(try self.profile(), goal: .loseWeight, pace: .moderate))
    }

    func testAdjustmentResetWhenGoalOrPaceChanges() throws {
        let profile = UserProfile(body: try self.profile(), goal: .loseWeight, pace: .moderate, calorieAdjustmentKcal: 200)
        XCTAssertEqual(profile.calorieAdjustmentKept(goal: .loseWeight, pace: .moderate), 200)
        XCTAssertEqual(profile.calorieAdjustmentKept(goal: .loseWeight, pace: .fast), 0)
        XCTAssertEqual(profile.calorieAdjustmentKept(goal: .gainMass, pace: .moderate), 0)
    }

    func testSummaryDecoding() throws {
        let json = """
        {"decision":"tooFast","reviewed_on":"2026-12-17","change_kg":-1.1,"delta_kcal":100,
         "adjustment_kcal":100,"calories_kcal":2444,"message":"Bravo !","trend_kg":79.9}
        """
        let summary = try JSONDecoder().decode(WeeklyReviewSummary.self, from: Data(json.utf8))
        XCTAssertEqual(summary.decision, .tooFast)
        XCTAssertEqual(summary.reviewedOn, today)
        XCTAssertEqual(summary.deltaKcal, 100)
        XCTAssertEqual(summary.caloriesKcal, 2444)

        let insufficient = """
        {"decision":"insufficientData","reviewed_on":null,"change_kg":null,"delta_kcal":0,
         "adjustment_kcal":0,"calories_kcal":2345,"message":"Pèse-toi"}
        """
        let decoded = try JSONDecoder().decode(WeeklyReviewSummary.self, from: Data(insufficient.utf8))
        XCTAssertNil(decoded.reviewedOn)
        XCTAssertNil(decoded.changeKg)
    }
}
