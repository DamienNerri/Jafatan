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
}
