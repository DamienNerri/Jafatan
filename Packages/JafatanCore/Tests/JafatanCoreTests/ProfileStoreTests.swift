import Foundation
import XCTest
@testable import JafatanCore

final class ProfileStoreTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanCoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> FileProfileStore {
        FileProfileStore(fileURL: directory.appendingPathComponent("sub/profile.json"))
    }

    private func sampleProfile() throws -> UserProfile {
        UserProfile(
            body: try BodyProfile(weightKg: 72.5, heightCm: 178, ageYears: 34, sex: .female, activity: .light),
            goal: .gainMass,
            pace: .slow
        )
    }

    private func sampleCached(pending: Bool = false) throws -> CachedProfile {
        CachedProfile(
            ownerId: UUID(),
            profile: try sampleProfile(),
            updatedAt: Date(timeIntervalSince1970: 1_797_212_311.123456),
            pendingUpload: pending
        )
    }

    func testLoadReturnsNilWhenNothingSaved() throws {
        XCTAssertNil(try makeStore().load())
    }

    func testSaveThenLoadWithNewStoreKeepsProfile() throws {
        let cached = try sampleCached(pending: true)
        try makeStore().save(cached)
        // Nouvelle instance : simule un redémarrage de l'app.
        XCTAssertEqual(try makeStore().load(), cached)
    }

    func testSaveOverwritesPreviousProfile() throws {
        let store = makeStore()
        try store.save(try sampleCached())
        let updated = CachedProfile(
            ownerId: UUID(),
            profile: UserProfile(
                body: try BodyProfile(weightKg: 90, heightCm: 185, ageYears: 40, sex: .male, activity: .active),
                goal: .loseWeight,
                pace: .fast
            ),
            updatedAt: Date(),
            pendingUpload: false
        )
        try store.save(updated)
        XCTAssertEqual(try store.load(), updated)
    }

    func testDeleteRemovesProfile() throws {
        let store = makeStore()
        try store.save(try sampleCached())
        try store.delete()
        XCTAssertNil(try store.load())
        // Supprimer deux fois ne plante pas.
        XCTAssertNoThrow(try store.delete())
    }

    func testLegacyFileFromBeforeSyncIsStillReadable() throws {
        // Format écrit par JAF-3 : un UserProfile nu.
        let store = makeStore()
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let legacy = try sampleProfile()
        try JSONEncoder().encode(legacy).write(to: store.fileURL)

        let loaded = try XCTUnwrap(try store.load())
        XCTAssertEqual(loaded.profile, legacy)
        XCTAssertNil(loaded.ownerId)
        XCTAssertEqual(loaded.updatedAt, .distantPast)
        XCTAssertTrue(loaded.pendingUpload)
    }

    func testLoadRejectsOutOfRangeValuesInFile() throws {
        let store = makeStore()
        try store.save(try sampleCached())
        let data = try Data(contentsOf: store.fileURL)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var profile = try XCTUnwrap(json["profile"] as? [String: Any])
        var body = try XCTUnwrap(profile["body"] as? [String: Any])
        body["ageYears"] = 12
        profile["body"] = body
        json["profile"] = profile
        try JSONSerialization.data(withJSONObject: json).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? BodyProfileError, .ageOutOfRange)
        }
    }

    func testLoadRejectsOutOfRangeValuesInLegacyFile() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(try sampleProfile())
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var body = try XCTUnwrap(json["body"] as? [String: Any])
        body["weightKg"] = 10
        json["body"] = body
        try JSONSerialization.data(withJSONObject: json).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? BodyProfileError, .weightOutOfRange)
        }
    }

    func testFoodPreferencesSurviveRestart() throws {
        let food = try FoodPreferences(
            diet: .vegan,
            refusedFoods: ["champignons"],
            allergens: [.nuts, .soy],
            otherIntolerances: "Fructose",
            maxCookingMinutes: 20,
            budget: .tight,
            batchCooking: true,
            mealsPerDay: 5
        )
        var cached = try sampleCached(pending: true)
        cached.profile = cached.profile.with(food: food)
        try makeStore().save(cached)
        XCTAssertEqual(try makeStore().load()?.profile.food, food)
    }

    func testCacheWrittenBeforeFoodPreferencesIsStillReadable() throws {
        // Format écrit par JAF-12 : pas de clé `food` dans le profil.
        let store = makeStore()
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let json = """
        {"ownerId":"11111111-2222-3333-4444-555555555555","pendingUpload":false,"updatedAt":0,
         "profile":{"body":{"weightKg":72.5,"heightCm":178,"ageYears":34,"sex":"female","activity":"light"},
                    "goal":"gainMass","pace":"slow"}}
        """
        try Data(json.utf8).write(to: store.fileURL)
        let loaded = try XCTUnwrap(try store.load())
        XCTAssertEqual(loaded.profile, try sampleProfile())
        XCTAssertNil(loaded.profile.food)
    }

    func testLoadRejectsOutOfRangeFoodPreferencesInFile() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let json = """
        {"ownerId":null,"pendingUpload":true,"updatedAt":0,
         "profile":{"body":{"weightKg":72.5,"heightCm":178,"ageYears":34,"sex":"female","activity":"light"},
                    "goal":"gainMass","pace":"slow",
                    "food":{"diet":"omnivore","max_cooking_minutes":-5,"budget":"normal","batch_cooking":false,"meals_per_day":3}}}
        """
        try Data(json.utf8).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? FoodPreferencesError, .cookingTimeOutOfRange)
        }
    }

    func testSportPreferencesSurviveRestart() throws {
        let sport = try SportPreferences(
            level: .advanced,
            sessionsPerWeek: 5,
            sessionMinutes: 60,
            equipment: [.fullGym],
            dislikedExercises: ["burpees"],
            fixedActivities: [try FixedActivity(weekday: .saturday, name: "Foot", minutes: 90)],
            injuries: "Genou"
        )
        var cached = try sampleCached(pending: true)
        cached.profile = cached.profile.with(sport: sport)
        try makeStore().save(cached)
        XCTAssertEqual(try makeStore().load()?.profile.sport, sport)
    }

    func testCacheWrittenBeforeSportPreferencesIsStillReadable() throws {
        // Format écrit par JAF-15 : clé `food` mais pas de clé `sport`.
        let store = makeStore()
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let json = """
        {"ownerId":"11111111-2222-3333-4444-555555555555","pendingUpload":false,"updatedAt":0,
         "profile":{"body":{"weightKg":72.5,"heightCm":178,"ageYears":34,"sex":"female","activity":"light"},
                    "goal":"gainMass","pace":"slow",
                    "food":{"diet":"omnivore","max_cooking_minutes":30,"budget":"normal","batch_cooking":false,"meals_per_day":3}}}
        """
        try Data(json.utf8).write(to: store.fileURL)
        let loaded = try XCTUnwrap(try store.load())
        XCTAssertNotNil(loaded.profile.food)
        XCTAssertNil(loaded.profile.sport)
    }

    func testLoadRejectsOutOfRangeSportPreferencesInFile() throws {
        let store = makeStore()
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let json = """
        {"ownerId":null,"pendingUpload":true,"updatedAt":0,
         "profile":{"body":{"weightKg":72.5,"heightCm":178,"ageYears":34,"sex":"female","activity":"light"},
                    "goal":"gainMass","pace":"slow",
                    "sport":{"level":"beginner","sessions_per_week":0,"session_minutes":45,"equipment":["bodyweight"]}}}
        """
        try Data(json.utf8).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? SportPreferencesError, .sessionsPerWeekOutOfRange)
        }
    }

    func testUserProfileTargetsMatchCalculator() throws {
        let profile = try sampleProfile()
        XCTAssertEqual(
            profile.targets,
            NutritionCalculator.targets(profile.body, goal: .gainMass, pace: .slow)
        )
    }
}
