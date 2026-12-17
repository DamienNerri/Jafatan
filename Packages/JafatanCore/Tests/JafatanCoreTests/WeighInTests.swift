import Foundation
import XCTest
@testable import JafatanCore

final class WeighInTests: XCTestCase {

    private let day = PlanDay(string: "2026-12-17")!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Bornes (garde-fou santé)

    func testWeightBoundsAreThoseOfTheProfile() {
        XCTAssertEqual(BodyProfile.weightRangeKg, 30...300)
    }

    func testAcceptsWeightsOnTheBounds() throws {
        XCTAssertEqual(try WeighIn(day: day, weightKg: 30, measuredAt: t0).weightKg, 30)
        XCTAssertEqual(try WeighIn(day: day, weightKg: 300, measuredAt: t0).weightKg, 300)
    }

    func testRejectsWeightsOutsideTheBounds() {
        XCTAssertThrowsError(try WeighIn(day: day, weightKg: 29.9, measuredAt: t0)) {
            XCTAssertEqual($0 as? WeighInError, .weightOutOfRange)
        }
        XCTAssertThrowsError(try WeighIn(day: day, weightKg: 300.1, measuredAt: t0)) {
            XCTAssertEqual($0 as? WeighInError, .weightOutOfRange)
        }
        XCTAssertThrowsError(try WeighIn(day: day, weightKg: .nan, measuredAt: t0))
        XCTAssertThrowsError(try WeighIn(day: day, weightKg: .infinity, measuredAt: t0))
    }

    func testRoundsToTwoDecimals() throws {
        XCTAssertEqual(try WeighIn(day: day, weightKg: 72.456, measuredAt: t0).weightKg, 72.46)
        XCTAssertEqual(try WeighIn(day: day, weightKg: 72.454, measuredAt: t0).weightKg, 72.45)
    }

    func testOutOfRangeMessageIsInFrench() {
        XCTAssertEqual(WeighInError.weightOutOfRange.errorDescription, "Ton poids doit être compris entre 30 et 300 kg.")
    }

    // MARK: - Saisie

    func testEntryAcceptsFrenchComma() throws {
        let weighIn = try WeighIn.entry(text: " 72,5 ", day: day, today: day, at: t0)
        XCTAssertEqual(weighIn, try WeighIn(day: day, weightKg: 72.5, measuredAt: t0))
    }

    func testEntryRejectsEmptyOrNonNumericText() {
        for text in ["", "   ", "abc", "72,5kg"] {
            XCTAssertThrowsError(try WeighIn.entry(text: text, day: day, today: day, at: t0), text) {
                XCTAssertEqual($0 as? WeighInError, .invalidNumber)
            }
        }
    }

    func testEntryRejectsOutOfRangeText() {
        XCTAssertThrowsError(try WeighIn.entry(text: "29,9", day: day, today: day, at: t0)) {
            XCTAssertEqual($0 as? WeighInError, .weightOutOfRange)
        }
        XCTAssertThrowsError(try WeighIn.entry(text: "300,1", day: day, today: day, at: t0)) {
            XCTAssertEqual($0 as? WeighInError, .weightOutOfRange)
        }
    }

    func testEntryRejectsFutureDayButAcceptsPastDays() throws {
        XCTAssertThrowsError(try WeighIn.entry(text: "70", day: day.adding(days: 1), today: day, at: t0)) {
            XCTAssertEqual($0 as? WeighInError, .futureDay)
        }
        XCTAssertEqual(try WeighIn.entry(text: "70", day: day.adding(days: -3), today: day, at: t0).day,
                       day.adding(days: -3))
    }

    // MARK: - Codable

    func testDecodingGoesThroughTheBounds() throws {
        let json = #"{"day":"2026-12-17","weightKg":12,"measuredAt":0}"#
        XCTAssertThrowsError(try JSONDecoder().decode(WeighIn.self, from: Data(json.utf8)))
    }

    func testRowUsesSnakeCaseWithoutIdNorUserId() throws {
        let row = WeighInRow(try WeighIn(day: day, weightKg: 80.25, measuredAt: t0))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let object = try JSONSerialization.jsonObject(with: encoder.encode(row)) as? [String: Any]
        XCTAssertEqual(Set(object.map { Array($0.keys) } ?? []), ["weight_kg", "measured_on", "measured_at"])
        XCTAssertEqual(object?["measured_on"] as? String, "2026-12-17")
        XCTAssertEqual(object?["weight_kg"] as? Double, 80.25)
    }

    func testRowDecodesServerResponse() throws {
        let json = #"[{"weight_kg":79.4,"measured_on":"2026-12-01","measured_at":"2026-12-01T20:00:00Z"}]"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let rows = try decoder.decode([WeighInRow].self, from: Data(json.utf8))
        let weighIn = try rows[0].weighIn()
        XCTAssertEqual(weighIn.day, PlanDay(string: "2026-12-01"))
        XCTAssertEqual(weighIn.weightKg, 79.4)
    }

    func testRowOutOfRangeIsRejected() {
        XCTAssertThrowsError(try WeighInRow(weightKg: 20, measuredOn: day, measuredAt: t0).weighIn())
    }

    // MARK: - Une pesée par jour

    func testSameDayKeepsTheLatest() throws {
        let morning = try WeighIn(day: day, weightKg: 80, measuredAt: t0)
        let evening = try WeighIn(day: day, weightKg: 81, measuredAt: t0.addingTimeInterval(3600))
        XCTAssertEqual(WeighInLog.merged([evening, morning]), [evening])
        XCTAssertEqual(WeighInLog.merged([morning, evening]), [evening])
    }

    func testSameInstantKeepsTheLastOfTheList() throws {
        let first = try WeighIn(day: day, weightKg: 80, measuredAt: t0)
        let second = try WeighIn(day: day, weightKg: 79, measuredAt: t0)
        XCTAssertEqual(WeighInLog.merged([first, second]), [second])
    }

    func testMergedIsSortedByDay() throws {
        let a = try WeighIn(day: day, weightKg: 80, measuredAt: t0)
        let b = try WeighIn(day: day.adding(days: -2), weightKg: 81, measuredAt: t0)
        let c = try WeighIn(day: day.adding(days: -1), weightKg: 82, measuredAt: t0)
        XCTAssertEqual(WeighInLog.merged([a, b, c]).map(\.day), [b.day, c.day, a.day])
    }

    func testPendingWinsOverServerForItsDay() throws {
        let server = [
            try WeighIn(day: day.adding(days: -1), weightKg: 80, measuredAt: t0),
            // Plus récente côté serveur, mais la saisie locale en attente gagne.
            try WeighIn(day: day, weightKg: 79, measuredAt: t0.addingTimeInterval(7200)),
        ]
        let pending = [try WeighIn(day: day, weightKg: 78.5, measuredAt: t0)]
        let merged = WeighInLog.merging(server: server, pending: pending)
        XCTAssertEqual(merged.map(\.weightKg), [80, 78.5])
    }
}
