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

    func testLoadReturnsNilWhenNothingSaved() throws {
        XCTAssertNil(try makeStore().load())
    }

    func testSaveThenLoadWithNewStoreKeepsProfile() throws {
        let profile = try sampleProfile()
        try makeStore().save(profile)
        // Nouvelle instance : simule un redémarrage de l'app.
        XCTAssertEqual(try makeStore().load(), profile)
    }

    func testSaveOverwritesPreviousProfile() throws {
        let store = makeStore()
        try store.save(try sampleProfile())
        let updated = UserProfile(
            body: try BodyProfile(weightKg: 90, heightCm: 185, ageYears: 40, sex: .male, activity: .active),
            goal: .loseWeight,
            pace: .fast
        )
        try store.save(updated)
        XCTAssertEqual(try store.load(), updated)
    }

    func testDeleteRemovesProfile() throws {
        let store = makeStore()
        try store.save(try sampleProfile())
        try store.delete()
        XCTAssertNil(try store.load())
        // Supprimer deux fois ne plante pas.
        XCTAssertNoThrow(try store.delete())
    }

    func testLoadRejectsOutOfRangeValuesInFile() throws {
        let store = makeStore()
        try store.save(try sampleProfile())
        let data = try Data(contentsOf: store.fileURL)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var body = try XCTUnwrap(json["body"] as? [String: Any])
        body["ageYears"] = 12
        json["body"] = body
        try JSONSerialization.data(withJSONObject: json).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? BodyProfileError, .ageOutOfRange)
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
