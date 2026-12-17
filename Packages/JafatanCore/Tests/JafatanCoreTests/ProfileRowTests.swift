import Foundation
import XCTest
@testable import JafatanCore

final class ProfileRowTests: XCTestCase {

    private let userId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    private func profile(
        weight: Double = 80,
        height: Double = 180,
        age: Int = 30,
        sex: Sex = .male,
        activity: ActivityLevel = .moderate,
        goal: Goal = .loseWeight,
        pace: Pace = .moderate
    ) throws -> UserProfile {
        UserProfile(
            body: try BodyProfile(weightKg: weight, heightCm: height, ageYears: age, sex: sex, activity: activity),
            goal: goal,
            pace: pace
        )
    }

    func testRoundTripForEveryEnumValue() throws {
        for sex in Sex.allCases {
            for activity in ActivityLevel.allCases {
                for goal in Goal.allCases {
                    for pace in Pace.allCases {
                        let original = try profile(weight: 72.5, height: 178.5, sex: sex, activity: activity, goal: goal, pace: pace)
                        let row = ProfileRow(profile: original, userId: userId)
                        XCTAssertEqual(row.id, userId)
                        XCTAssertEqual(row.sex, sex.rawValue)
                        XCTAssertEqual(row.activity, activity.rawValue)
                        XCTAssertEqual(row.goal, goal.rawValue)
                        XCTAssertEqual(row.pace, pace.rawValue)
                        XCTAssertEqual(try row.toUserProfile(), original)
                    }
                }
            }
        }
    }

    func testWeightIsRoundedToTwoDecimalsAndHeightToOne() throws {
        let row = ProfileRow(profile: try profile(weight: 80.123, height: 178.46), userId: userId)
        XCTAssertEqual(row.weightKg, 80.12)
        XCTAssertEqual(row.heightCm, 178.5)
        XCTAssertEqual(try row.toUserProfile().body.weightKg, 80.12)
    }

    func testRoundingKeepsBoundsValid() throws {
        let row = ProfileRow(profile: try profile(weight: 299.999, height: 229.99), userId: userId)
        XCTAssertEqual(row.weightKg, 300)
        XCTAssertEqual(row.heightCm, 230)
        XCTAssertNoThrow(try row.toUserProfile())
    }

    func testOutOfRangeRowThrowsInsteadOfCrashing() {
        let row = ProfileRow(
            id: userId, weightKg: 80, heightCm: 180, ageYears: 12,
            sex: "male", activity: "moderate", goal: "loseWeight", pace: "slow"
        )
        XCTAssertThrowsError(try row.toUserProfile()) { error in
            XCTAssertEqual(error as? BodyProfileError, .ageOutOfRange)
        }
    }

    func testUnknownEnumValueThrows() {
        let cases: [(ProfileRow, String)] = [
            (ProfileRow(id: userId, weightKg: 80, heightCm: 180, ageYears: 30, sex: "other", activity: "moderate", goal: "loseWeight", pace: "slow"), "sex"),
            (ProfileRow(id: userId, weightKg: 80, heightCm: 180, ageYears: 30, sex: "male", activity: "couch", goal: "loseWeight", pace: "slow"), "activity"),
            (ProfileRow(id: userId, weightKg: 80, heightCm: 180, ageYears: 30, sex: "male", activity: "moderate", goal: "maintain", pace: "slow"), "goal"),
            (ProfileRow(id: userId, weightKg: 80, heightCm: 180, ageYears: 30, sex: "male", activity: "moderate", goal: "loseWeight", pace: "turbo"), "pace"),
        ]
        for (row, column) in cases {
            XCTAssertThrowsError(try row.toUserProfile()) { error in
                guard case let .unknownValue(failedColumn, _)? = error as? ProfileRowError else {
                    return XCTFail("Erreur inattendue : \(error)")
                }
                XCTAssertEqual(failedColumn, column)
            }
        }
    }

    func testDecodesServerJSONWithSnakeCaseColumns() throws {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80.12,"height_cm":178.5,"age_years":34,
         "sex":"female","activity":"veryActive","goal":"gainMass","pace":"fast","updated_at":"2026-12-14T01:38:31Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let row = try decoder.decode(ProfileRow.self, from: Data(json.utf8))
        XCTAssertEqual(row.id, userId)
        XCTAssertEqual(row.updatedAt, Date(timeIntervalSince1970: 1_797_212_311))
        let decoded = try row.toUserProfile()
        XCTAssertEqual(decoded.body.sex, .female)
        XCTAssertEqual(decoded.body.activity, .veryActive)
        XCTAssertEqual(decoded.goal, .gainMass)
        XCTAssertEqual(decoded.pace, .fast)
        XCTAssertEqual(decoded.body.weightKg, 80.12)
    }

    func testPayloadsContainOnlyBusinessColumnsAndNoIdentity() throws {
        let row = ProfileRow(profile: try profile(), userId: userId, updatedAt: Date())
        let update = try keys(of: row.updatePayload)
        XCTAssertEqual(update, ["activity", "age_years", "goal", "height_cm", "pace", "sex", "weight_kg"])

        let insert = try keys(of: row.insertPayload)
        XCTAssertEqual(insert, ["activity", "age_years", "goal", "height_cm", "id", "pace", "sex", "weight_kg"])

        // Jamais de nom, d'e-mail, ni de préférences écrasées.
        for forbidden in ["name", "email", "food_preferences", "sport_preferences", "updated_at", "created_at"] {
            XCTAssertFalse(insert.contains(forbidden), forbidden)
            XCTAssertFalse(update.contains(forbidden), forbidden)
        }
    }

    func testSelectedColumnsMatchCodingKeys() {
        let columns = ProfileRow.selectedColumns.split(separator: ",").map(String.init)
        XCTAssertEqual(columns, ProfileRow.CodingKeys.allRawValues)
    }

    // MARK: - Préférences alimentaires

    private func food(meals: Int = 4) throws -> FoodPreferences {
        try FoodPreferences(
            diet: .vegetarian,
            refusedFoods: ["olives"],
            allergens: [.peanuts],
            otherIntolerances: "",
            maxCookingMinutes: 25,
            budget: .tight,
            batchCooking: true,
            mealsPerDay: meals
        )
    }

    private func decodeRow(food: String) throws -> ProfileRow {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"slow",
         "food_preferences":\(food),"updated_at":"2026-12-14T01:38:31Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ProfileRow.self, from: Data(json.utf8))
    }

    func testEmptyFoodPreferencesObjectMeansNotFilledYet() throws {
        let row = try decodeRow(food: "{}")
        XCTAssertEqual(row.foodPreferences, .empty)
        XCTAssertNil(try row.toUserProfile().food)
    }

    func testFoodPreferencesObjectIsDecoded() throws {
        let row = try decodeRow(food: """
        {"diet":"vegetarian","refused_foods":["olives"],"allergens":["peanuts"],"other_intolerances":"",
         "max_cooking_minutes":25,"budget":"tight","batch_cooking":true,"meals_per_day":4}
        """)
        XCTAssertEqual(try row.toUserProfile().food, try food())
    }

    func testOutOfRangeFoodPreferencesAreReadAsNotFilledWithoutBypassingBounds() throws {
        let row = try decodeRow(food: """
        {"diet":"omnivore","max_cooking_minutes":30,"budget":"normal","batch_cooking":false,"meals_per_day":9}
        """)
        XCTAssertEqual(row.foodPreferences, .invalid)
        // Le bloc hors bornes n'est jamais repris tel quel : il est redemandé.
        XCTAssertNil(try row.toUserProfile().food)
    }

    func testUnreadableFoodPreferencesKeepBodyProfileAndSportPreferences() throws {
        let row = try decodeRow(food: #"{"diet":"carnivore","allergens":["peanuts"]}"#, sport: sportJSON)
        XCTAssertEqual(row.foodPreferences, .invalid)
        let decoded = try row.toUserProfile()
        XCTAssertNil(decoded.food)
        XCTAssertEqual(decoded.sport, try sport())
        XCTAssertEqual(decoded.body, try profile(pace: .slow).body)
        XCTAssertEqual(decoded.goal, .loseWeight)
        XCTAssertEqual(decoded.pace, .slow)
    }

    func testFoodPreferencesThatAreNotAnObjectAreReadAsNotFilled() throws {
        for value in ["\"végétarien\"", "42", "[\"peanuts\"]", "true"] {
            let row = try decodeRow(food: value)
            XCTAssertEqual(row.foodPreferences, .invalid, value)
            XCTAssertNil(try row.toUserProfile().food, value)
        }
    }

    func testUnknownAllergenMakesTheWholeFoodBlockUnreadable() throws {
        // Pas de liste d'allergènes partielle : on redemande plutôt que de perdre une allergie en silence.
        let row = try decodeRow(food: """
        {"diet":"omnivore","allergens":["peanuts","lupin_from_the_future"],"max_cooking_minutes":30,
         "budget":"normal","batch_cooking":false,"meals_per_day":3}
        """)
        XCTAssertEqual(row.foodPreferences, .invalid)
        XCTAssertNil(try row.toUserProfile().food)
    }

    func testMissingFoodPreferencesColumnIsReadAsEmpty() throws {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"slow"}
        """
        let row = try JSONDecoder().decode(ProfileRow.self, from: Data(json.utf8))
        XCTAssertEqual(row.foodPreferences, .empty)
        XCTAssertNil(try row.toUserProfile().food)
    }

    func testProfileWithFoodRoundTripsThroughRow() throws {
        let original = try profile().with(food: try food())
        let row = ProfileRow(profile: original, userId: userId)
        XCTAssertEqual(row.foodPreferences, .value(try food()))
        XCTAssertEqual(try row.toUserProfile(), original)

        // Encodage puis décodage de la ligne complète, comme une réponse du serveur.
        let decoded = try JSONDecoder().decode(ProfileRow.self, from: try JSONEncoder().encode(row))
        XCTAssertEqual(decoded, row)
    }

    func testPayloadsContainFoodPreferencesWhenFilled() throws {
        let row = ProfileRow(profile: try profile().with(food: try food()), userId: userId)
        let update = try keys(of: row.updatePayload)
        XCTAssertEqual(update, ["activity", "age_years", "food_preferences", "goal", "height_cm", "pace", "sex", "weight_kg"])
        let insert = try keys(of: row.insertPayload)
        XCTAssertEqual(insert, ["activity", "age_years", "food_preferences", "goal", "height_cm", "id", "pace", "sex", "weight_kg"])

        let data = try JSONEncoder().encode(row.updatePayload)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sent = try XCTUnwrap(object["food_preferences"] as? [String: Any])
        XCTAssertEqual(sent["meals_per_day"] as? Int, 4)
        XCTAssertEqual(sent["diet"] as? String, "vegetarian")
        // Données destinées à l'IA : jamais d'identité.
        for forbidden in ["name", "email", "id"] {
            XCTAssertNil(sent[forbidden], forbidden)
        }
    }

    // MARK: - Préférences sport

    private func sport() throws -> SportPreferences {
        try SportPreferences(
            level: .intermediate,
            sessionsPerWeek: 4,
            sessionMinutes: 50,
            equipment: [.dumbbells, .bench],
            dislikedExercises: ["burpees"],
            fixedActivities: [try FixedActivity(weekday: .tuesday, name: "Piscine", minutes: 60)],
            injuries: ""
        )
    }

    private func decodeRow(sport: String) throws -> ProfileRow {
        try decodeRow(food: "{}", sport: sport)
    }

    private func decodeRow(food: String, sport: String) throws -> ProfileRow {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"slow",
         "food_preferences":\(food),"sport_preferences":\(sport),"updated_at":"2026-12-14T01:38:31Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ProfileRow.self, from: Data(json.utf8))
    }

    /// Colonne `food_preferences` valide, égale à `food()`.
    private let foodJSON = """
    {"diet":"vegetarian","refused_foods":["olives"],"allergens":["peanuts"],"other_intolerances":"",
     "max_cooking_minutes":25,"budget":"tight","batch_cooking":true,"meals_per_day":4}
    """

    /// Colonne `sport_preferences` valide, égale à `sport()`.
    private let sportJSON = """
    {"level":"intermediate","sessions_per_week":4,"session_minutes":50,"equipment":["bench","dumbbells"],
     "disliked_exercises":["burpees"],"fixed_activities":[{"weekday":"tuesday","name":"Piscine","minutes":60}],
     "injuries":""}
    """

    func testEmptySportPreferencesObjectMeansNotFilledYet() throws {
        let row = try decodeRow(sport: "{}")
        XCTAssertEqual(row.sportPreferences, .empty)
        XCTAssertNil(try row.toUserProfile().sport)
    }

    func testSportPreferencesObjectIsDecoded() throws {
        let row = try decodeRow(sport: """
        {"level":"intermediate","sessions_per_week":4,"session_minutes":50,"equipment":["bench","dumbbells"],
         "disliked_exercises":["burpees"],"fixed_activities":[{"weekday":"tuesday","name":"Piscine","minutes":60}],
         "injuries":""}
        """)
        XCTAssertEqual(try row.toUserProfile().sport, try sport())
    }

    func testOutOfRangeSportPreferencesAreReadAsNotFilledWithoutBypassingBounds() throws {
        let row = try decodeRow(sport: """
        {"level":"beginner","sessions_per_week":12,"session_minutes":45,"equipment":["bodyweight"]}
        """)
        XCTAssertEqual(row.sportPreferences, .invalid)
        XCTAssertNil(try row.toUserProfile().sport)
    }

    func testUnreadableSportPreferencesKeepBodyProfileAndFoodPreferences() throws {
        let row = try decodeRow(food: foodJSON, sport: #"{"level":"olympian"}"#)
        XCTAssertEqual(row.sportPreferences, .invalid)
        let decoded = try row.toUserProfile()
        XCTAssertNil(decoded.sport)
        XCTAssertEqual(decoded.food, try food())
        XCTAssertEqual(decoded.body, try profile(pace: .slow).body)
    }

    func testUnknownEquipmentMakesOnlyTheSportBlockUnreadable() throws {
        let row = try decodeRow(food: foodJSON, sport: """
        {"level":"intermediate","sessions_per_week":4,"session_minutes":50,"equipment":["jetpack"]}
        """)
        XCTAssertEqual(row.sportPreferences, .invalid)
        XCTAssertEqual(row.foodPreferences, .value(try food()))
        let decoded = try row.toUserProfile()
        XCTAssertNil(decoded.sport)
        XCTAssertEqual(decoded.food, try food())
        XCTAssertEqual(decoded.goal, .loseWeight)
    }

    func testBothUnreadableBlocksAreReadAsNotFilled() throws {
        let row = try decodeRow(food: #"{"diet":42}"#, sport: #"{"equipment":["jetpack"]}"#)
        let decoded = try row.toUserProfile()
        XCTAssertNil(decoded.food)
        XCTAssertNil(decoded.sport)
        XCTAssertEqual(decoded.body, try profile(pace: .slow).body)
    }

    func testUnknownSexStillThrowsEvenWithUnreadablePreferences() throws {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"other","activity":"moderate","goal":"loseWeight","pace":"slow",
         "food_preferences":{"diet":42},"sport_preferences":{}}
        """
        let row = try JSONDecoder().decode(ProfileRow.self, from: Data(json.utf8))
        XCTAssertThrowsError(try row.toUserProfile()) { error in
            XCTAssertEqual(error as? ProfileRowError, .unknownValue(column: "sex", value: "other"))
        }
    }

    func testOutOfRangeBodyStillThrowsEvenWithUnreadablePreferences() throws {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":12,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"slow",
         "food_preferences":{"diet":42},"sport_preferences":{"level":"olympian"}}
        """
        let row = try JSONDecoder().decode(ProfileRow.self, from: Data(json.utf8))
        XCTAssertThrowsError(try row.toUserProfile()) { error in
            XCTAssertEqual(error as? BodyProfileError, .ageOutOfRange)
        }
    }

    func testUnreadableBlockIsNeverSentBackToTheServer() throws {
        let row = try decodeRow(food: #"{"diet":"carnivore"}"#, sport: #"{"equipment":["jetpack"]}"#)
        let resent = ProfileRow(profile: try row.toUserProfile(), userId: userId)
        XCTAssertEqual(resent.foodPreferences, .empty)
        XCTAssertEqual(resent.sportPreferences, .empty)

        // Ni `null` ni `{}` : la colonne est omise, le serveur garde sa valeur.
        let update = try keys(of: resent.updatePayload)
        XCTAssertEqual(update, ["activity", "age_years", "goal", "height_cm", "pace", "sex", "weight_kg"])
        let insert = try keys(of: resent.insertPayload)
        XCTAssertEqual(insert, ["activity", "age_years", "goal", "height_cm", "id", "pace", "sex", "weight_kg"])

        // Même la ligne relue telle quelle n'envoie pas ses blocs illisibles.
        XCTAssertEqual(try keys(of: row.updatePayload), update)
    }

    func testUnreadableOtherBlockDoesNotPreventSendingTheFilledOne() throws {
        let row = try decodeRow(food: foodJSON, sport: #"{"equipment":["jetpack"]}"#)
        let resent = ProfileRow(profile: try row.toUserProfile(), userId: userId)
        XCTAssertEqual(
            try keys(of: resent.updatePayload),
            ["activity", "age_years", "food_preferences", "goal", "height_cm", "pace", "sex", "weight_kg"]
        )
    }

    func testRawColumnInitializerKeepsInvalidColumns() {
        let row = ProfileRow(
            id: userId, weightKg: 80, heightCm: 180, ageYears: 30,
            sex: "male", activity: "moderate", goal: "loseWeight", pace: "slow",
            foodPreferencesColumn: .invalid, sportPreferencesColumn: .empty
        )
        XCTAssertEqual(row.foodPreferences, .invalid)
        XCTAssertEqual(row.sportPreferences, .empty)
        XCTAssertNil(row.updatePayload.foodPreferences)
    }

    func testMissingSportPreferencesColumnIsReadAsEmpty() throws {
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"slow"}
        """
        let row = try JSONDecoder().decode(ProfileRow.self, from: Data(json.utf8))
        XCTAssertEqual(row.sportPreferences, .empty)
        XCTAssertNil(try row.toUserProfile().sport)
    }

    func testProfileWithSportRoundTripsThroughRow() throws {
        let original = try profile().with(food: try food()).with(sport: try sport())
        let row = ProfileRow(profile: original, userId: userId)
        XCTAssertEqual(row.sportPreferences, .value(try sport()))
        XCTAssertEqual(try row.toUserProfile(), original)

        let decoded = try JSONDecoder().decode(ProfileRow.self, from: try JSONEncoder().encode(row))
        XCTAssertEqual(decoded, row)
    }

    func testPayloadsContainSportPreferencesWhenFilled() throws {
        let row = ProfileRow(profile: try profile().with(sport: try sport()), userId: userId)
        let update = try keys(of: row.updatePayload)
        XCTAssertEqual(update, ["activity", "age_years", "goal", "height_cm", "pace", "sex", "sport_preferences", "weight_kg"])
        let insert = try keys(of: row.insertPayload)
        XCTAssertEqual(insert, ["activity", "age_years", "goal", "height_cm", "id", "pace", "sex", "sport_preferences", "weight_kg"])

        let data = try JSONEncoder().encode(row.updatePayload)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sent = try XCTUnwrap(object["sport_preferences"] as? [String: Any])
        XCTAssertEqual(sent["sessions_per_week"] as? Int, 4)
        XCTAssertEqual(sent["level"] as? String, "intermediate")
        // Données destinées à l'IA : jamais d'identité.
        for forbidden in ["name", "email", "id"] {
            XCTAssertNil(sent[forbidden], forbidden)
        }
    }

    private func keys<T: Encodable>(of value: T) throws -> [String] {
        let data = try JSONEncoder().encode(value)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return object.keys.sorted()
    }
}

private extension ProfileRow.CodingKeys {
    static var allRawValues: [String] {
        let keys: [ProfileRow.CodingKeys] = [.id, .weightKg, .heightCm, .ageYears, .sex, .activity, .goal, .pace, .foodPreferences, .sportPreferences, .calorieAdjustmentKcal, .updatedAt]
        return keys.map { $0.rawValue }
    }
}
