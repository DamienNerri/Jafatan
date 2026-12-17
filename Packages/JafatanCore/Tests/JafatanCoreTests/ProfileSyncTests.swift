import Foundation
import XCTest
@testable import JafatanCore

final class ProfileSyncTests: XCTestCase {

    private let userId = UUID()
    private let otherUserId = UUID()
    private let older = Date(timeIntervalSince1970: 1_000)
    private let newer = Date(timeIntervalSince1970: 2_000)

    private func cached(owner: UUID?, at date: Date, pending: Bool = false, weight: Double = 80) throws -> CachedProfile {
        CachedProfile(
            ownerId: owner,
            profile: UserProfile(
                body: try BodyProfile(weightKg: weight, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate),
                goal: .loseWeight,
                pace: .moderate
            ),
            updatedAt: date,
            pendingUpload: pending
        )
    }

    func testLocalNewerIsUploaded() throws {
        let decision = ProfileSync.resolve(
            local: try cached(owner: userId, at: newer, pending: true),
            remote: try cached(owner: userId, at: older),
            userId: userId
        )
        XCTAssertEqual(decision, .uploadLocal)
    }

    func testRemoteNewerWins() throws {
        let decision = ProfileSync.resolve(
            local: try cached(owner: userId, at: older, pending: true),
            remote: try cached(owner: userId, at: newer),
            userId: userId
        )
        XCTAssertEqual(decision, .useRemote)
    }

    func testEqualDatesPreferRemote() throws {
        let decision = ProfileSync.resolve(
            local: try cached(owner: userId, at: newer),
            remote: try cached(owner: userId, at: newer, weight: 81),
            userId: userId
        )
        XCTAssertEqual(decision, .useRemote)
    }

    func testLocalOnlyIsUploaded() throws {
        XCTAssertEqual(
            ProfileSync.resolve(local: try cached(owner: userId, at: older), remote: nil, userId: userId),
            .uploadLocal
        )
    }

    func testLegacyLocalWithoutOwnerIsAdopted() throws {
        XCTAssertEqual(
            ProfileSync.resolve(local: try cached(owner: nil, at: .distantPast, pending: true), remote: nil, userId: userId),
            .uploadLocal
        )
    }

    func testRemoteOnlyIsUsed() throws {
        XCTAssertEqual(
            ProfileSync.resolve(local: nil, remote: try cached(owner: userId, at: older), userId: userId),
            .useRemote
        )
    }

    func testNothingMeansQuestionnaire() {
        XCTAssertEqual(ProfileSync.resolve(local: nil, remote: nil, userId: userId), .none)
    }

    func testCacheOfAnotherAccountIsIgnored() throws {
        let foreign = try cached(owner: otherUserId, at: newer, pending: true)
        XCTAssertFalse(foreign.belongs(to: userId))
        XCTAssertEqual(ProfileSync.resolve(local: foreign, remote: nil, userId: userId), .none)
        XCTAssertEqual(
            ProfileSync.resolve(local: foreign, remote: try cached(owner: userId, at: older), userId: userId),
            .useRemote
        )
    }

    func testCachedProfileFromServerRow() throws {
        let profile = try cached(owner: userId, at: newer).profile
        let row = ProfileRow(profile: profile, userId: userId, updatedAt: newer)
        let fromRow = try CachedProfile(row: row)
        XCTAssertEqual(fromRow, CachedProfile(ownerId: userId, profile: profile, updatedAt: newer, pendingUpload: false))
    }

    func testCachedProfileFromInvalidRowThrows() {
        let row = ProfileRow(
            id: userId, weightKg: 500, heightCm: 180, ageYears: 30,
            sex: "male", activity: "moderate", goal: "loseWeight", pace: "slow"
        )
        XCTAssertThrowsError(try CachedProfile(row: row))
    }

    // MARK: - Bloc de préférences illisible

    private func rowWithUnreadableFood(updatedAt: Date) throws -> ProfileRow {
        let json = """
        {"id":"\(userId.uuidString)","weight_kg":80,"height_cm":180,"age_years":30,
         "sex":"male","activity":"moderate","goal":"loseWeight","pace":"moderate",
         "food_preferences":{"diet":"carnivore"},"sport_preferences":{}}
        """
        let row = try JSONDecoder().decode(ProfileRow.self, from: Data(json.utf8))
        return ProfileRow(
            id: row.id, weightKg: row.weightKg, heightCm: row.heightCm, ageYears: row.ageYears,
            sex: row.sex, activity: row.activity, goal: row.goal, pace: row.pace,
            foodPreferencesColumn: row.foodPreferences, sportPreferencesColumn: row.sportPreferences,
            updatedAt: updatedAt
        )
    }

    func testRowWithUnreadableBlockIsStillASyncedProfile() throws {
        let row = try rowWithUnreadableFood(updatedAt: newer)
        XCTAssertEqual(row.foodPreferences, .invalid)
        let cached = try CachedProfile(row: row)
        XCTAssertEqual(cached.ownerId, userId)
        XCTAssertNil(cached.profile.food)
        XCTAssertEqual(cached.updatedAt, newer)
        XCTAssertFalse(cached.pendingUpload)
    }

    func testRowWithUnreadableBlockIsComparedByDateLikeAnyOther() throws {
        let remote = try CachedProfile(row: try rowWithUnreadableFood(updatedAt: newer))
        // Le serveur n'est plus « absent » : un cache plus ancien ne l'écrase pas.
        XCTAssertEqual(
            ProfileSync.resolve(local: try cached(owner: userId, at: older, pending: true), remote: remote, userId: userId),
            .useRemote
        )
        XCTAssertEqual(ProfileSync.resolve(local: nil, remote: remote, userId: userId), .useRemote)
        // Après adoption, le cache est identique au serveur : rien à renvoyer.
        XCTAssertEqual(ProfileSync.resolve(local: remote, remote: remote, userId: userId), .useRemote)
    }
}
