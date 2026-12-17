import Foundation
import XCTest
@testable import JafatanCore

final class WeightTrendTests: XCTestCase {

    private let today = PlanDay(string: "2026-12-17")!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Pesée `daysAgo` jours avant aujourd'hui.
    private func weighIn(_ daysAgo: Int, _ kg: Double) throws -> WeighIn {
        try WeighIn(day: today.adding(days: -daysAgo), weightKg: kg, measuredAt: t0)
    }

    // MARK: - Moyenne mobile

    func testMovingAverageOnACompleteSeries() throws {
        // 8 jours consécutifs : 80, 79, …, 73.
        let series = try (0..<8).map { try weighIn(7 - $0, 80 - Double($0)) }
        let points = WeightTrend.movingAverage(series)
        XCTAssertEqual(points.count, 8)
        XCTAssertEqual(points[0].averageKg, 80)
        XCTAssertEqual(points[1].averageKg, 79.5)
        // Jour 7 (index 6) : moyenne de 80…74 = 77.
        XCTAssertEqual(points[6].averageKg, 77)
        // Jour 8 : fenêtre glissante exacte, 80 sort, moyenne de 79…73 = 76.
        XCTAssertEqual(points[7].averageKg, 76)
        XCTAssertEqual(points[7].day, today)
    }

    func testMovingAverageIgnoresMissingDays() throws {
        // Pesées à J-10, J-6, J-5 et J0 : pas d'interpolation des jours manquants.
        let series = [try weighIn(10, 82), try weighIn(6, 80), try weighIn(5, 79), try weighIn(0, 76)]
        let points = WeightTrend.movingAverage(series)
        XCTAssertEqual(points.count, 4)
        XCTAssertEqual(points[0].averageKg, 82)          // J-10 seul
        XCTAssertEqual(points[1].averageKg, 81)          // J-6 : fenêtre [J-12, J-6] → (82 + 80) / 2
        XCTAssertEqual(points[2].averageKg, 80.33)       // J-5 : (82 + 80 + 79) / 3
        XCTAssertEqual(points[3].averageKg, 78.33)       // J0 : fenêtre [J-6, J0] → (80 + 79 + 76) / 3
    }

    func testMovingAverageWithASingleWeighIn() throws {
        let points = WeightTrend.movingAverage([try weighIn(0, 70.4)])
        XCTAssertEqual(points, [WeightTrendPoint(day: today, averageKg: 70.4)])
    }

    func testMovingAverageOfNothingIsEmpty() {
        XCTAssertTrue(WeightTrend.movingAverage([]).isEmpty)
    }

    func testMovingAverageUsesOneWeighInPerDay() throws {
        let morning = try WeighIn(day: today, weightKg: 90, measuredAt: t0)
        let evening = try WeighIn(day: today, weightKg: 80, measuredAt: t0.addingTimeInterval(60))
        XCTAssertEqual(WeightTrend.movingAverage([morning, evening]).map(\.averageKg), [80])
    }

    // MARK: - Variation depuis le début

    func testChangeIsLastMinusFirst() throws {
        let series = [try weighIn(20, 85.3), try weighIn(10, 84), try weighIn(0, 83.5)]
        XCTAssertEqual(WeightTrend.change(series), -1.8)
        XCTAssertEqual(WeightTrend.change(series.reversed()), -1.8)
    }

    func testChangeCanBeAGain() throws {
        XCTAssertEqual(WeightTrend.change([try weighIn(3, 60), try weighIn(0, 60.6)]), 0.6)
    }

    func testChangeNeedsTwoWeighIns() throws {
        XCTAssertNil(WeightTrend.change([]))
        XCTAssertNil(WeightTrend.change([try weighIn(0, 80)]))
    }

    // MARK: - Périodes

    func testPeriodFirstDays() {
        XCTAssertEqual(WeightPeriod.week.firstDay(today: today), today.adding(days: -6))
        XCTAssertEqual(WeightPeriod.month.firstDay(today: today), today.adding(days: -29))
        XCTAssertNil(WeightPeriod.all.firstDay(today: today))
        XCTAssertEqual(WeightPeriod.allCases.map(\.label), ["7 jours", "30 jours", "Tout"])
    }

    func testFilterByPeriod() throws {
        let series = [try weighIn(40, 90), try weighIn(29, 88), try weighIn(30, 89), try weighIn(7, 86),
                      try weighIn(6, 85), try weighIn(0, 84)]
        XCTAssertEqual(WeightTrend.filter(series, period: .week, today: today).map(\.weightKg), [85, 84])
        XCTAssertEqual(WeightTrend.filter(series, period: .month, today: today).map(\.weightKg), [88, 86, 85, 84])
        XCTAssertEqual(WeightTrend.filter(series, period: .all, today: today).map(\.weightKg), [90, 89, 88, 86, 85, 84])
    }

    func testPeriodAverageUsesEarlierWeighIns() throws {
        // J-7 est hors de la période « 7 jours » mais compte dans la moyenne de J-1.
        let series = [try weighIn(7, 90), try weighIn(1, 80)]
        let points = WeightTrend.movingAverage(series, period: .week, today: today)
        XCTAssertEqual(points, [WeightTrendPoint(day: today.adding(days: -1), averageKg: 85)])
    }
}
