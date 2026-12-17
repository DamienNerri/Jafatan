import XCTest
import JafatanCore
@testable import Jafatan

/// Bilan hebdomadaire sur l'écran Progression (JAF-30) : état du bouton, affichage, erreurs.
@MainActor
final class WeeklyReviewViewModelTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let clock = FakeClock()

    private var today: PlanDay { PlanDay(clock.now, in: utc) }

    private func makeViewModel(
        reviews: WeeklyReviewService?,
        weighIns: FakeWeighInService = FakeWeighInService(),
        onReviewApplied: @escaping @MainActor () async -> Void = {}
    ) -> ProgressViewModel {
        let clock = self.clock
        return ProgressViewModel(
            ownerId: owner,
            goal: .loseWeight,
            service: weighIns,
            store: InMemoryWeighInStore(),
            reviewService: reviews,
            onReviewApplied: onReviewApplied,
            now: { clock.now },
            timeZone: utc
        )
    }

    private func summary(
        decision: WeeklyReviewDecision = .tooFast,
        reviewedOn: PlanDay?,
        changeKg: Double? = -1.1,
        delta: Int = 100
    ) -> WeeklyReviewSummary {
        WeeklyReviewSummary(
            decision: decision,
            reviewedOn: reviewedOn,
            changeKg: changeKg,
            deltaKcal: delta,
            adjustmentKcal: delta,
            caloriesKcal: 2444,
            message: "Tu avances vite : on remonte un peu tes calories. Continue comme ça !"
        )
    }

    // MARK: - Bouton

    func testButtonEnabledWithoutPreviousReview() async {
        let viewModel = makeViewModel(reviews: FakeWeeklyReviewService())
        await viewModel.load()
        XCTAssertTrue(viewModel.isReviewAvailable)
        XCTAssertTrue(viewModel.canReview)
        XCTAssertNil(viewModel.nextReviewText)
    }

    func testButtonDisabledLessThanSevenDaysAfterLastReview() async {
        let viewModel = makeViewModel(reviews: FakeWeeklyReviewService(lastDay: today.adding(days: -6)))
        await viewModel.load()
        XCTAssertFalse(viewModel.canReview)
        let next = today.adding(days: 1).frenchLabel.lowercased()
        XCTAssertEqual(viewModel.nextReviewText, "Prochain bilan à partir du \(next).")
    }

    func testButtonEnabledSevenDaysAfterLastReview() async {
        let viewModel = makeViewModel(reviews: FakeWeeklyReviewService(lastDay: today.adding(days: -7)))
        await viewModel.load()
        XCTAssertTrue(viewModel.canReview)
    }

    func testNoReviewWithoutServer() async {
        let viewModel = makeViewModel(reviews: nil)
        await viewModel.load()
        XCTAssertFalse(viewModel.isReviewAvailable)
        XCTAssertFalse(viewModel.canReview)
    }

    // MARK: - Bilan

    func testReviewIsShownAndProfileReloaded() async throws {
        let service = FakeWeeklyReviewService(summary: summary(reviewedOn: today))
        var reloads = 0
        let viewModel = makeViewModel(reviews: service, onReviewApplied: { reloads += 1 })
        await viewModel.load()

        await viewModel.requestReview()

        XCTAssertEqual(service.requestedDays, [today])
        XCTAssertTrue(viewModel.isShowingReview)
        XCTAssertEqual(viewModel.review?.decision, .tooFast)
        XCTAssertEqual(viewModel.lastReviewDay, today)
        XCTAssertFalse(viewModel.canReview)
        XCTAssertFalse(viewModel.isReviewing)
        XCTAssertNil(viewModel.reviewError)
        XCTAssertEqual(reloads, 1)

        let review = try XCTUnwrap(viewModel.review)
        XCTAssertEqual(ProgressViewModel.reviewTitle(review), "Tu avances vite !")
        XCTAssertEqual(ProgressViewModel.reviewChangeText(review), "−1,1 kg en une semaine (moyenne sur 7 jours)")
        XCTAssertEqual(ProgressViewModel.reviewDeltaText(review), "+100 kcal par jour")
        XCTAssertEqual(ProgressViewModel.reviewCaloriesText(review), "2444 kcal par jour")
    }

    func testInsufficientDataIsShownWithoutSavingOrReloading() async throws {
        let service = FakeWeeklyReviewService(summary: summary(decision: .insufficientData, reviewedOn: nil, changeKg: nil, delta: 0))
        var reloads = 0
        let viewModel = makeViewModel(reviews: service, onReviewApplied: { reloads += 1 })

        await viewModel.requestReview()

        XCTAssertTrue(viewModel.isShowingReview)
        XCTAssertNil(viewModel.lastReviewDay)
        XCTAssertTrue(viewModel.canReview)
        XCTAssertEqual(reloads, 0)
        let review = try XCTUnwrap(viewModel.review)
        XCTAssertNil(ProgressViewModel.reviewChangeText(review))
        XCTAssertEqual(ProgressViewModel.reviewDeltaText(review), "Calories inchangées")
    }

    func testPendingWeighInsAreSentBeforeTheReview() async {
        let weighIns = FakeWeighInService()
        let viewModel = makeViewModel(reviews: FakeWeeklyReviewService(summary: summary(reviewedOn: today)), weighIns: weighIns)
        viewModel.startEntry()
        viewModel.weightText = "80,2"
        weighIns.isOffline = true
        await viewModel.saveEntry()
        XCTAssertEqual(viewModel.pendingCount, 1)

        weighIns.isOffline = false
        await viewModel.requestReview()

        XCTAssertEqual(viewModel.pendingCount, 0)
        XCTAssertEqual(weighIns.saved.map(\.weightKg), [80.2])
    }

    // MARK: - Erreurs

    func testOfflineReviewShowsMessage() async {
        let service = FakeWeeklyReviewService()
        service.error = .network
        let viewModel = makeViewModel(reviews: service)

        await viewModel.requestReview()

        XCTAssertEqual(viewModel.reviewError, WeeklyReviewError.network.message)
        XCTAssertFalse(viewModel.isShowingReview)
        XCTAssertFalse(viewModel.isReviewing)
        viewModel.dismissReviewError()
        XCTAssertNil(viewModel.reviewError)
    }

    func testTooSoonRefreshesTheLastReviewDay() async {
        let service = FakeWeeklyReviewService()
        service.error = .tooSoon
        let viewModel = makeViewModel(reviews: service)
        service.lastDay = today.adding(days: -2)

        await viewModel.requestReview()

        XCTAssertEqual(viewModel.reviewError, WeeklyReviewError.tooSoon.message)
        XCTAssertEqual(viewModel.lastReviewDay, today.adding(days: -2))
        XCTAssertFalse(viewModel.canReview)
    }

    func testServerCodesAreMapped() {
        XCTAssertEqual(WeeklyReviewError.fromServerCode("review_too_soon"), .tooSoon)
        XCTAssertEqual(WeeklyReviewError.fromServerCode("profile_missing"), .profileMissing)
        XCTAssertEqual(WeeklyReviewError.fromServerCode("profile_changed"), .profileChanged)
        XCTAssertEqual(WeeklyReviewError.fromServerCode(nil), .unknown)
    }
}
