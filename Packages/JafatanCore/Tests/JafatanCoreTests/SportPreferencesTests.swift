import Foundation
import XCTest
@testable import JafatanCore

final class SportPreferencesTests: XCTestCase {

    private func make(
        level: SportLevel = .beginner,
        sessions: Int = 3,
        minutes: Int = 45,
        equipment: [Equipment] = [.bodyweight],
        disliked: [String] = [],
        fixed: [FixedActivity] = [],
        injuries: String = ""
    ) throws -> SportPreferences {
        try SportPreferences(
            level: level,
            sessionsPerWeek: sessions,
            sessionMinutes: minutes,
            equipment: equipment,
            dislikedExercises: disliked,
            fixedActivities: fixed,
            injuries: injuries
        )
    }

    private func activity(_ day: Weekday, _ minutes: Int, _ name: String = "Piscine") throws -> FixedActivity {
        try FixedActivity(weekday: day, name: name, minutes: minutes)
    }

    // MARK: - Bornes

    func testSessionsPerWeekMustBeBetweenOneAndSeven() throws {
        for sessions in [0, 8, -1] {
            XCTAssertThrowsError(try make(sessions: sessions), "\(sessions)") { error in
                XCTAssertEqual(error as? SportPreferencesError, .sessionsPerWeekOutOfRange)
            }
        }
        XCTAssertNoThrow(try make(sessions: 1))
        XCTAssertNoThrow(try make(sessions: 7))
    }

    func testSessionMinutesAreBounded() throws {
        for minutes in [0, 9, 181, -30] {
            XCTAssertThrowsError(try make(minutes: minutes), "\(minutes)") { error in
                XCTAssertEqual(error as? SportPreferencesError, .sessionMinutesOutOfRange)
            }
        }
        XCTAssertNoThrow(try make(minutes: 10))
        XCTAssertNoThrow(try make(minutes: 180))
    }

    func testAtLeastOneEquipmentIsRequired() {
        XCTAssertThrowsError(try make(equipment: [])) { error in
            XCTAssertEqual(error as? SportPreferencesError, .noEquipment)
        }
    }

    func testEquipmentIsDeduplicatedAndInCanonicalOrder() throws {
        let preferences = try make(equipment: [.bench, .fullGym, .bench, .dumbbells])
        XCTAssertEqual(preferences.equipment, [.fullGym, .dumbbells, .bench])
    }

    // MARK: - Activités fixes

    func testFixedActivityIsValidated() throws {
        XCTAssertThrowsError(try FixedActivity(weekday: .tuesday, name: "   ", minutes: 60)) { error in
            XCTAssertEqual(error as? SportPreferencesError, .fixedActivityNameEmpty)
        }
        let longName = String(repeating: "n", count: FixedActivity.maxNameLength + 1)
        XCTAssertThrowsError(try FixedActivity(weekday: .tuesday, name: longName, minutes: 60)) { error in
            XCTAssertEqual(error as? SportPreferencesError, .fixedActivityNameTooLong)
        }
        for minutes in [0, 4, 601, -5] {
            XCTAssertThrowsError(try FixedActivity(weekday: .tuesday, name: "Piscine", minutes: minutes), "\(minutes)") { error in
                XCTAssertEqual(error as? SportPreferencesError, .fixedActivityMinutesOutOfRange)
            }
        }
        let swim = try FixedActivity(weekday: .tuesday, name: "  Piscine ", minutes: 60)
        XCTAssertEqual(swim.name, "Piscine")
        XCTAssertEqual(swim.weekday, .tuesday)
        XCTAssertEqual(swim.minutes, 60)
    }

    func testFixedActivitiesOfTheSameDayCannotExceedTwentyFourHours() throws {
        let tooMuch = [try activity(.tuesday, 600), try activity(.tuesday, 600, "Vélo"), try activity(.tuesday, 241, "Marche")]
        XCTAssertThrowsError(try make(fixed: tooMuch)) { error in
            XCTAssertEqual(error as? SportPreferencesError, .fixedActivitiesExceedDay(.tuesday))
        }

        let exactlyOneDay = [try activity(.tuesday, 600), try activity(.tuesday, 600, "Vélo"), try activity(.tuesday, 240, "Marche")]
        XCTAssertNoThrow(try make(fixed: exactlyOneDay))
    }

    func testFixedActivitiesOnDifferentDaysAreIndependent() throws {
        let week = [
            try activity(.monday, 600), try activity(.monday, 600, "Vélo"),
            try activity(.tuesday, 600), try activity(.tuesday, 600, "Vélo"),
        ]
        let preferences = try make(fixed: week)
        XCTAssertEqual(preferences.fixedActivities, week)
        XCTAssertEqual(SportPreferences.fixedMinutesByDay(week), [.monday: 1200, .tuesday: 1200])
    }

    func testFirstOverbookedDayIsReportedInWeekOrder() throws {
        let week = [
            try activity(.sunday, 600), try activity(.sunday, 600), try activity(.sunday, 600),
            try activity(.wednesday, 600), try activity(.wednesday, 600), try activity(.wednesday, 600),
        ]
        XCTAssertEqual(SportPreferences.firstOverbookedDay(week), .wednesday)
    }

    func testTooManyFixedActivities() throws {
        let many = try (0...SportPreferences.maxFixedActivities).map { index in
            try activity(Weekday.allCases[index % 7], 30, "Activité \(index)")
        }
        XCTAssertThrowsError(try make(fixed: many)) { error in
            XCTAssertEqual(error as? SportPreferencesError, .tooManyFixedActivities)
        }
        XCTAssertNoThrow(try make(fixed: Array(many.prefix(SportPreferences.maxFixedActivities))))
    }

    // MARK: - Textes

    func testDislikedExercisesAreTrimmedDeduplicatedAndEmptyIgnored() throws {
        let preferences = try make(disliked: ["  burpees ", "", "   ", "Burpees", "fentes sautées", "Fentes sautees", "squats"])
        XCTAssertEqual(preferences.dislikedExercises, ["burpees", "fentes sautées", "squats"])
    }

    func testFreeTextsAreBounded() throws {
        let longExercise = String(repeating: "e", count: SportPreferences.maxDislikedExerciseLength + 1)
        XCTAssertThrowsError(try make(disliked: [longExercise])) { error in
            XCTAssertEqual(error as? SportPreferencesError, .dislikedExerciseTooLong)
        }

        let many = (0...SportPreferences.maxDislikedExercises).map { "exercice \($0)" }
        XCTAssertThrowsError(try make(disliked: many)) { error in
            XCTAssertEqual(error as? SportPreferencesError, .tooManyDislikedExercises)
        }

        let tooLong = String(repeating: "a", count: SportPreferences.maxInjuriesLength + 1)
        XCTAssertThrowsError(try make(injuries: tooLong)) { error in
            XCTAssertEqual(error as? SportPreferencesError, .injuriesTooLong)
        }
        let maxLength = String(repeating: "a", count: SportPreferences.maxInjuriesLength)
        XCTAssertEqual(try make(injuries: "  \(maxLength)\n").injuries, maxLength)
    }

    // MARK: - JSON

    func testJSONRoundTripForEveryEnumValue() throws {
        for level in SportLevel.allCases {
            for day in Weekday.allCases {
                let original = try make(
                    level: level,
                    sessions: 4,
                    minutes: 60,
                    equipment: Equipment.allCases,
                    disliked: ["Burpees", "Tractions"],
                    fixed: [try activity(day, 90, "Piscine"), try activity(day, 45, "Yoga")],
                    injuries: "Genou droit fragile"
                )
                let data = try JSONEncoder().encode(original)
                XCTAssertEqual(try JSONDecoder().decode(SportPreferences.self, from: data), original)
            }
        }
    }

    func testJSONUsesStableSnakeCaseKeys() throws {
        let data = try JSONEncoder().encode(try make(fixed: [try activity(.tuesday, 60)]))
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object.keys.sorted(), [
            "disliked_exercises", "equipment", "fixed_activities", "injuries", "level",
            "session_minutes", "sessions_per_week",
        ])
        let fixed = try XCTUnwrap(object["fixed_activities"] as? [[String: Any]])
        XCTAssertEqual(fixed.first?.keys.sorted(), ["minutes", "name", "weekday"])
        XCTAssertEqual(fixed.first?["weekday"] as? String, "tuesday")
    }

    func testDecodesServerJSON() throws {
        let json = """
        {"level":"intermediate","sessions_per_week":4,"session_minutes":50,
         "equipment":["bench","full_gym","resistance_bands","pull_up_bar"],
         "disliked_exercises":["burpees"],
         "fixed_activities":[{"weekday":"tuesday","name":"Piscine","minutes":60}],
         "injuries":"Épaule gauche"}
        """
        let preferences = try JSONDecoder().decode(SportPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(preferences.level, .intermediate)
        XCTAssertEqual(preferences.sessionsPerWeek, 4)
        XCTAssertEqual(preferences.sessionMinutes, 50)
        XCTAssertEqual(preferences.equipment, [.fullGym, .resistanceBands, .pullUpBar, .bench])
        XCTAssertEqual(preferences.dislikedExercises, ["burpees"])
        XCTAssertEqual(preferences.fixedActivities, [try activity(.tuesday, 60)])
        XCTAssertEqual(preferences.injuries, "Épaule gauche")
    }

    func testOptionalFieldsMayBeMissingFromJSON() throws {
        let json = """
        {"level":"advanced","sessions_per_week":5,"session_minutes":60,"equipment":["dumbbells"]}
        """
        let preferences = try JSONDecoder().decode(SportPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(preferences.dislikedExercises, [])
        XCTAssertEqual(preferences.fixedActivities, [])
        XCTAssertEqual(preferences.injuries, "")
    }

    func testDecodingRejectsOutOfRangeValues() {
        let cases: [(String, SportPreferencesError)] = [
            (#"{"level":"beginner","sessions_per_week":8,"session_minutes":45,"equipment":["bodyweight"]}"#, .sessionsPerWeekOutOfRange),
            (#"{"level":"beginner","sessions_per_week":3,"session_minutes":45,"equipment":[]}"#, .noEquipment),
            (#"{"level":"beginner","sessions_per_week":3,"session_minutes":45,"equipment":["bodyweight"],"fixed_activities":[{"weekday":"monday","name":"Piscine","minutes":601}]}"#, .fixedActivityMinutesOutOfRange),
            (#"{"level":"beginner","sessions_per_week":3,"session_minutes":45,"equipment":["bodyweight"],"fixed_activities":[{"weekday":"friday","name":"A","minutes":600},{"weekday":"friday","name":"B","minutes":600},{"weekday":"friday","name":"C","minutes":600}]}"#, .fixedActivitiesExceedDay(.friday)),
        ]
        for (json, expected) in cases {
            XCTAssertThrowsError(try JSONDecoder().decode(SportPreferences.self, from: Data(json.utf8)), json) { error in
                XCTAssertEqual(error as? SportPreferencesError, expected)
            }
        }
    }

    func testDecodingRejectsUnknownValues() {
        let unknownLevel = #"{"level":"pro","sessions_per_week":3,"session_minutes":45,"equipment":["bodyweight"]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(SportPreferences.self, from: Data(unknownLevel.utf8)))
        let unknownEquipment = #"{"level":"beginner","sessions_per_week":3,"session_minutes":45,"equipment":["rowing"]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(SportPreferences.self, from: Data(unknownEquipment.utf8)))
    }

    // MARK: - Profil

    func testUserProfileWithSportKeepsEverythingElse() throws {
        let body = try BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate)
        let food = try FoodPreferences(diet: .vegan, maxCookingMinutes: 20, budget: .tight, batchCooking: false, mealsPerDay: 3)
        let profile = UserProfile(body: body, goal: .loseWeight, pace: .slow, food: food)
        XCTAssertNil(profile.sport)
        let sport = try make(level: .advanced)
        let updated = profile.with(sport: sport)
        XCTAssertEqual(updated.sport, sport)
        XCTAssertEqual(updated.food, food)
        XCTAssertEqual(updated.body, body)
        XCTAssertEqual(updated.goal, .loseWeight)
        XCTAssertEqual(updated.pace, .slow)
        XCTAssertEqual(updated.targets, profile.targets)
        // Changer l'alimentation ne perd pas le sport.
        XCTAssertEqual(updated.with(food: nil).sport, sport)
    }
}
