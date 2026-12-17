import XCTest
@testable import JafatanCore

final class CookingTimersTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testStartGivesFullDuration() {
        var timers = CookingTimers()
        XCTAssertTrue(timers.start(step: 0, seconds: 600, now: t0))
        XCTAssertEqual(timers.remaining(step: 0, at: t0), 600)
        XCTAssertTrue(timers.isActive(step: 0))
        XCTAssertFalse(timers.isPaused(step: 0))
        XCTAssertFalse(timers.isFinished(step: 0, at: t0))
        XCTAssertEqual(timers.active, [0])
    }

    func testRemainingFollowsClock() {
        var timers = CookingTimers()
        timers.start(step: 0, seconds: 600, now: t0)
        XCTAssertEqual(timers.remaining(step: 0, at: t0.addingTimeInterval(125)), 475)
    }

    func testPauseAndResumeIgnoreTimeSpentPaused() {
        var timers = CookingTimers()
        timers.start(step: 0, seconds: 600, now: t0)
        XCTAssertTrue(timers.pause(step: 0, now: t0.addingTimeInterval(100)))
        XCTAssertTrue(timers.isPaused(step: 0))
        // 10 minutes en pause : le restant ne bouge pas.
        XCTAssertEqual(timers.remaining(step: 0, at: t0.addingTimeInterval(700)), 500)
        XCTAssertFalse(timers.isFinished(step: 0, at: t0.addingTimeInterval(10_000)))
        XCTAssertEqual(timers.resume(step: 0, now: t0.addingTimeInterval(700)), 500)
        XCTAssertFalse(timers.isPaused(step: 0))
        XCTAssertEqual(timers.remaining(step: 0, at: t0.addingTimeInterval(800)), 400)
        XCTAssertTrue(timers.isFinished(step: 0, at: t0.addingTimeInterval(1200)))
    }

    func testPauseAndResumeWithoutEffect() {
        var timers = CookingTimers()
        XCTAssertFalse(timers.pause(step: 0, now: t0))
        XCTAssertNil(timers.resume(step: 0, now: t0))
        timers.start(step: 0, seconds: 60, now: t0)
        XCTAssertNil(timers.resume(step: 0, now: t0), "Pas de reprise d'un minuteur qui tourne")
        XCTAssertTrue(timers.pause(step: 0, now: t0))
        XCTAssertFalse(timers.pause(step: 0, now: t0), "Déjà en pause")
        timers.resume(step: 0, now: t0)
        XCTAssertFalse(timers.pause(step: 0, now: t0.addingTimeInterval(61)), "Terminé")
    }

    func testCancel() {
        var timers = CookingTimers()
        timers.start(step: 1, seconds: 60, now: t0)
        XCTAssertTrue(timers.cancel(step: 1))
        XCTAssertFalse(timers.isActive(step: 1))
        XCTAssertEqual(timers.remaining(step: 1, at: t0), 0)
        XCTAssertFalse(timers.cancel(step: 1))
        XCTAssertEqual(timers.active, [])
    }

    func testSeveralTimersAreIndependent() {
        var timers = CookingTimers()
        timers.start(step: 2, seconds: 300, now: t0)
        timers.start(step: 0, seconds: 60, now: t0.addingTimeInterval(30))
        XCTAssertEqual(timers.active, [0, 2])
        timers.pause(step: 2, now: t0.addingTimeInterval(60))
        let later = t0.addingTimeInterval(90)
        XCTAssertEqual(timers.remaining(step: 0, at: later), 0)
        XCTAssertTrue(timers.isFinished(step: 0, at: later))
        XCTAssertEqual(timers.remaining(step: 2, at: later), 240)
        timers.cancel(step: 0)
        XCTAssertEqual(timers.active, [2])
        XCTAssertEqual(timers.cancelAll(), [2])
        XCTAssertEqual(timers.active, [])
    }

    func testBackFromBackgroundNeverNegative() {
        var timers = CookingTimers()
        timers.start(step: 0, seconds: 600, now: t0)
        let anHourLater = t0.addingTimeInterval(3600)
        XCTAssertEqual(timers.remaining(step: 0, at: anHourLater), 0)
        XCTAssertTrue(timers.isFinished(step: 0, at: anHourLater))
        XCTAssertTrue(timers.isActive(step: 0), "Un minuteur terminé reste affiché jusqu'à l'annulation")
    }

    func testDoubleStartHasNoEffect() {
        var timers = CookingTimers()
        timers.start(step: 0, seconds: 600, now: t0)
        XCTAssertFalse(timers.start(step: 0, seconds: 30, now: t0.addingTimeInterval(100)))
        XCTAssertEqual(timers.remaining(step: 0, at: t0.addingTimeInterval(100)), 500)
    }

    func testInvalidAndHugeDurations() {
        var timers = CookingTimers()
        XCTAssertFalse(timers.start(step: 0, seconds: 0, now: t0))
        XCTAssertFalse(timers.start(step: 0, seconds: -5, now: t0))
        XCTAssertEqual(timers.active, [])
        XCTAssertTrue(timers.start(step: 0, seconds: 10_000_000, now: t0))
        XCTAssertEqual(timers.remaining(step: 0, at: t0), CookingTimers.maximumDuration)
        XCTAssertEqual(timers.timer(step: 0)?.duration, 86_400)
    }

    func testFormatted() {
        XCTAssertEqual(CookingTimers.formatted(545), "9:05")
        XCTAssertEqual(CookingTimers.formatted(544.2), "9:05")
        XCTAssertEqual(CookingTimers.formatted(0), "0:00")
        XCTAssertEqual(CookingTimers.formatted(-3), "0:00")
        XCTAssertEqual(CookingTimers.formatted(59), "0:59")
        XCTAssertEqual(CookingTimers.formatted(3720), "1:02:00")
        XCTAssertEqual(CookingTimers.formatted(.infinity), "0:00")
    }

    func testDurationLabel() {
        XCTAssertEqual(CookingTimers.durationLabel(seconds: 45), "45 s")
        XCTAssertEqual(CookingTimers.durationLabel(seconds: 600), "10 min")
        XCTAssertEqual(CookingTimers.durationLabel(seconds: 5400), "1 h 30")
        XCTAssertEqual(CookingTimers.durationLabel(seconds: 3900), "1 h 05")
        XCTAssertEqual(CookingTimers.durationLabel(seconds: 7200), "2 h")
    }
}
