import Foundation
import XCTest
@testable import JafatanCore

final class FoodPreferencesTests: XCTestCase {

    private func make(
        diet: Diet = .omnivore,
        refusedFoods: [String] = [],
        allergens: [Allergen] = [],
        otherIntolerances: String = "",
        minutes: Int = 30,
        budget: Budget = .normal,
        batchCooking: Bool = false,
        meals: Int = 3
    ) throws -> FoodPreferences {
        try FoodPreferences(
            diet: diet,
            refusedFoods: refusedFoods,
            allergens: allergens,
            otherIntolerances: otherIntolerances,
            maxCookingMinutes: minutes,
            budget: budget,
            batchCooking: batchCooking,
            mealsPerDay: meals
        )
    }

    func testThereAreFourteenRegulatoryAllergens() {
        XCTAssertEqual(Allergen.allCases.count, 14)
    }

    func testJSONRoundTripForEveryEnumValue() throws {
        for diet in Diet.allCases {
            for budget in Budget.allCases {
                let original = try make(
                    diet: diet,
                    refusedFoods: ["Brocoli", "Céleri rave"],
                    allergens: Allergen.allCases,
                    otherIntolerances: "Lactose en grande quantité",
                    minutes: 45,
                    budget: budget,
                    batchCooking: true,
                    meals: 4
                )
                let data = try JSONEncoder().encode(original)
                XCTAssertEqual(try JSONDecoder().decode(FoodPreferences.self, from: data), original)
            }
        }
    }

    func testJSONUsesStableSnakeCaseKeys() throws {
        let data = try JSONEncoder().encode(try make())
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object.keys.sorted(), [
            "allergens", "batch_cooking", "budget", "diet", "max_cooking_minutes",
            "meals_per_day", "other_intolerances", "refused_foods",
        ])
    }

    func testDecodesServerJSON() throws {
        let json = """
        {"diet":"pescatarian","refused_foods":["olives"],"allergens":["sesame","peanuts"],
         "other_intolerances":"","max_cooking_minutes":20,"budget":"tight","batch_cooking":true,"meals_per_day":5}
        """
        let preferences = try JSONDecoder().decode(FoodPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(preferences.diet, .pescatarian)
        XCTAssertEqual(preferences.refusedFoods, ["olives"])
        // Remis dans l'ordre réglementaire.
        XCTAssertEqual(preferences.allergens, [.peanuts, .sesame])
        XCTAssertEqual(preferences.maxCookingMinutes, 20)
        XCTAssertEqual(preferences.budget, .tight)
        XCTAssertTrue(preferences.batchCooking)
        XCTAssertEqual(preferences.mealsPerDay, 5)
    }

    func testOptionalListsMayBeMissingFromJSON() throws {
        let json = """
        {"diet":"vegan","max_cooking_minutes":15,"budget":"generous","batch_cooking":false,"meals_per_day":3}
        """
        let preferences = try JSONDecoder().decode(FoodPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(preferences.refusedFoods, [])
        XCTAssertEqual(preferences.allergens, [])
        XCTAssertEqual(preferences.otherIntolerances, "")
    }

    func testMealsPerDayMustBeBetweenThreeAndFive() throws {
        for meals in [0, 2, 6, -1] {
            XCTAssertThrowsError(try make(meals: meals), "\(meals)") { error in
                XCTAssertEqual(error as? FoodPreferencesError, .mealsPerDayOutOfRange)
            }
        }
        for meals in 3...5 {
            XCTAssertNoThrow(try make(meals: meals))
        }
    }

    func testCookingTimeMustBePositiveAndReasonable() throws {
        for minutes in [0, -10, 241] {
            XCTAssertThrowsError(try make(minutes: minutes), "\(minutes)") { error in
                XCTAssertEqual(error as? FoodPreferencesError, .cookingTimeOutOfRange)
            }
        }
        XCTAssertNoThrow(try make(minutes: 1))
        XCTAssertNoThrow(try make(minutes: 240))
    }

    func testRefusedFoodsAreTrimmedDeduplicatedAndEmptyIgnored() throws {
        let preferences = try make(refusedFoods: ["  brocoli ", "", "   ", "Brocoli", "céleri", "Celeri", "olives"])
        XCTAssertEqual(preferences.refusedFoods, ["brocoli", "céleri", "olives"])
    }

    func testAllergensAreDeduplicatedAndSorted() throws {
        let preferences = try make(allergens: [.sesame, .gluten, .sesame, .milk])
        XCTAssertEqual(preferences.allergens, [.gluten, .milk, .sesame])
    }

    func testFreeTextIsBounded() throws {
        let tooLong = String(repeating: "a", count: FoodPreferences.maxOtherIntolerancesLength + 1)
        XCTAssertThrowsError(try make(otherIntolerances: tooLong)) { error in
            XCTAssertEqual(error as? FoodPreferencesError, .otherIntolerancesTooLong)
        }
        let maxLength = String(repeating: "a", count: FoodPreferences.maxOtherIntolerancesLength)
        XCTAssertNoThrow(try make(otherIntolerances: "  \(maxLength)  "))

        let longFood = String(repeating: "b", count: FoodPreferences.maxRefusedFoodLength + 1)
        XCTAssertThrowsError(try make(refusedFoods: [longFood])) { error in
            XCTAssertEqual(error as? FoodPreferencesError, .refusedFoodTooLong)
        }

        let many = (0...FoodPreferences.maxRefusedFoods).map { "aliment \($0)" }
        XCTAssertThrowsError(try make(refusedFoods: many)) { error in
            XCTAssertEqual(error as? FoodPreferencesError, .tooManyRefusedFoods)
        }
    }

    func testDecodingRejectsOutOfRangeValues() {
        let json = """
        {"diet":"omnivore","max_cooking_minutes":30,"budget":"normal","batch_cooking":false,"meals_per_day":9}
        """
        XCTAssertThrowsError(try JSONDecoder().decode(FoodPreferences.self, from: Data(json.utf8))) { error in
            XCTAssertEqual(error as? FoodPreferencesError, .mealsPerDayOutOfRange)
        }
    }

    func testDecodingRejectsUnknownDiet() {
        let json = """
        {"diet":"carnivore","max_cooking_minutes":30,"budget":"normal","batch_cooking":false,"meals_per_day":3}
        """
        XCTAssertThrowsError(try JSONDecoder().decode(FoodPreferences.self, from: Data(json.utf8)))
    }

    func testUserProfileWithFoodKeepsBodyGoalAndPace() throws {
        let body = try BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate)
        let profile = UserProfile(body: body, goal: .loseWeight, pace: .slow)
        XCTAssertNil(profile.food)
        let food = try make(diet: .vegetarian)
        let updated = profile.with(food: food)
        XCTAssertEqual(updated.food, food)
        XCTAssertEqual(updated.body, body)
        XCTAssertEqual(updated.goal, .loseWeight)
        XCTAssertEqual(updated.pace, .slow)
        XCTAssertEqual(updated.targets, profile.targets)
    }
}
