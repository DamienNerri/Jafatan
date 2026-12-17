import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class ProgressViewModelTests: XCTestCase {

    private let owner = UUID()
    private let utc = TimeZone(secondsFromGMT: 0)!
    /// Nouvelle horloge pour chaque test (XCTest crée une instance par test).
    private let clock = FakeClock()

    private var today: PlanDay { PlanDay(clock.now, in: utc) }

    private func makeViewModel(
        goal: Goal = .loseWeight,
        service: WeighInService? = FakeWeighInService(),
        store: InMemoryWeighInStore = InMemoryWeighInStore()
    ) -> ProgressViewModel {
        let clock = self.clock
        return ProgressViewModel(
            ownerId: owner,
            goal: goal,
            service: service,
            store: store,
            now: { clock.now },
            timeZone: utc
        )
    }

    private func row(_ daysAgo: Int, _ kg: Double) -> WeighInRow {
        WeighInRow(weightKg: kg, measuredOn: today.adding(days: -daysAgo), measuredAt: clock.now.addingTimeInterval(-Double(daysAgo) * 86_400))
    }

    // MARK: - Chargement

    func testEmptyStateWithoutWeighIns() async {
        let viewModel = makeViewModel()
        await viewModel.load()
        XCTAssertTrue(viewModel.isEmpty)
        XCTAssertNil(viewModel.latestText)
        XCTAssertNil(viewModel.changeText)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isLoading)
    }

    func testLoadShowsServerWeighInsAndCachesThem() async {
        let service = FakeWeighInService(rows: [row(10, 85.3), row(3, 84), row(0, 83.5)])
        let store = InMemoryWeighInStore()
        let viewModel = makeViewModel(service: service, store: store)

        await viewModel.load()

        XCTAssertEqual(viewModel.weighIns.map(\.weightKg), [85.3, 84, 83.5])
        XCTAssertEqual(viewModel.latestText, "83,5 kg")
        XCTAssertEqual(viewModel.changeText, "−1,8 kg depuis le début, bravo !")
        XCTAssertEqual(store.stored?.synced.count, 3)
        XCTAssertFalse(viewModel.isOffline)
    }

    func testServerErrorWithoutCacheShowsMessage() async {
        let service = FakeWeighInService()
        service.fetchError = .unknown
        let viewModel = makeViewModel(service: service)

        await viewModel.load()

        XCTAssertEqual(viewModel.errorMessage, ProgressViewModel.loadErrorMessage)
        XCTAssertTrue(viewModel.isEmpty)
    }

    func testCacheOfAnotherAccountIsIgnored() throws {
        let other = SavedWeighIns(ownerId: UUID(), synced: [try row(0, 80).weighIn()], pending: [])
        let viewModel = makeViewModel(store: InMemoryWeighInStore(stored: other))
        XCTAssertTrue(viewModel.isEmpty)
    }

    func testCachedWeighInsAreShownOffline() async throws {
        let cached = SavedWeighIns(ownerId: owner, synced: [try row(1, 80).weighIn()], pending: [])
        let service = FakeWeighInService()
        service.isOffline = true
        let viewModel = makeViewModel(service: service, store: InMemoryWeighInStore(stored: cached))

        await viewModel.load()

        XCTAssertEqual(viewModel.weighIns.map(\.weightKg), [80])
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertNil(viewModel.errorMessage)
    }

    // MARK: - Saisie

    func testStartEntryDefaultsToTodayAndLastWeight() async {
        let viewModel = makeViewModel(service: FakeWeighInService(rows: [row(2, 81.5)]))
        await viewModel.load()

        viewModel.startEntry()

        XCTAssertTrue(viewModel.isShowingEntry)
        XCTAssertEqual(PlanDay(viewModel.entryDate, in: utc), today)
        XCTAssertEqual(viewModel.weightText, "81,5")
    }

    func testOutOfRangeWeightsAreRefusedWithFrenchMessage() async {
        let service = FakeWeighInService()
        let viewModel = makeViewModel(service: service)
        for text in ["29,9", "300,1"] {
            viewModel.weightText = text
            let saved = await viewModel.saveEntry()
            XCTAssertFalse(saved, text)
            XCTAssertEqual(viewModel.entryError, "Ton poids doit être compris entre 30 et 300 kg.")
        }
        XCTAssertTrue(service.saved.isEmpty)
        XCTAssertTrue(viewModel.isEmpty)
    }

    func testBoundsAreAccepted() async {
        let service = FakeWeighInService()
        let viewModel = makeViewModel(service: service)
        viewModel.weightText = "30"
        let low = await viewModel.saveEntry()
        viewModel.entryDate = clock.now.addingTimeInterval(-86_400)
        viewModel.weightText = "300"
        let high = await viewModel.saveEntry()
        XCTAssertTrue(low)
        XCTAssertTrue(high)
        XCTAssertEqual(Set(service.saved.map(\.weightKg)), [30, 300])
    }

    func testNonNumericTextIsRefused() async {
        let viewModel = makeViewModel()
        for text in ["", "abc"] {
            viewModel.weightText = text
            let saved = await viewModel.saveEntry()
            XCTAssertFalse(saved)
            XCTAssertEqual(viewModel.entryError, WeighInError.invalidNumber.errorDescription)
        }
    }

    func testFutureDayIsRefused() async {
        let viewModel = makeViewModel()
        viewModel.weightText = "70"
        viewModel.entryDate = clock.now.addingTimeInterval(86_400)
        let saved = await viewModel.saveEntry()
        XCTAssertFalse(saved)
        XCTAssertEqual(viewModel.entryError, WeighInError.futureDay.errorDescription)
    }

    func testSaveSendsRowAndClosesEntry() async {
        let service = FakeWeighInService()
        let store = InMemoryWeighInStore()
        let viewModel = makeViewModel(service: service, store: store)
        viewModel.startEntry()
        viewModel.weightText = "72,5"

        let saved = await viewModel.saveEntry()

        XCTAssertTrue(saved)
        XCTAssertFalse(viewModel.isShowingEntry)
        XCTAssertNil(viewModel.entryError)
        XCTAssertEqual(service.saved, [WeighInRow(weightKg: 72.5, measuredOn: today, measuredAt: clock.now)])
        XCTAssertEqual(viewModel.pendingCount, 0)
        XCTAssertEqual(store.stored?.pending, [])
        XCTAssertEqual(viewModel.latestText, "72,5 kg")
    }

    func testSecondWeighInOfTheSameDayReplacesTheFirst() async {
        let service = FakeWeighInService()
        let viewModel = makeViewModel(service: service)
        viewModel.weightText = "80"
        await viewModel.saveEntry()
        clock.advance(3600)
        viewModel.entryDate = clock.now
        viewModel.weightText = "79,6"
        await viewModel.saveEntry()

        XCTAssertEqual(viewModel.weighIns.map(\.weightKg), [79.6])
        XCTAssertEqual(service.rows.map(\.weightKg), [79.6])
    }

    // MARK: - Hors ligne

    func testOfflineWeighInIsKeptThenSentWhenNetworkReturns() async {
        let service = FakeWeighInService()
        service.isOffline = true
        let store = InMemoryWeighInStore()
        let viewModel = makeViewModel(service: service, store: store)
        viewModel.weightText = "78,4"

        let saved = await viewModel.saveEntry()

        XCTAssertTrue(saved)
        XCTAssertTrue(viewModel.isOffline)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.pendingCount, 1)
        XCTAssertEqual(viewModel.weighIns.map(\.weightKg), [78.4])
        XCTAssertEqual(store.stored?.pending.map(\.weightKg), [78.4])
        XCTAssertTrue(service.saved.isEmpty)

        // Le réseau revient : l'envoi part au prochain chargement.
        service.isOffline = false
        await viewModel.load()

        XCTAssertFalse(viewModel.isOffline)
        XCTAssertEqual(viewModel.pendingCount, 0)
        XCTAssertEqual(service.saved.map(\.weightKg), [78.4])
        XCTAssertEqual(store.stored?.pending, [])
        XCTAssertEqual(viewModel.weighIns.map(\.weightKg), [78.4])
    }

    func testPendingFromPreviousSessionIsSentOnSync() async throws {
        let pending = try row(0, 77).weighIn()
        let store = InMemoryWeighInStore(stored: SavedWeighIns(ownerId: owner, synced: [], pending: [pending]))
        let service = FakeWeighInService()
        let viewModel = makeViewModel(service: service, store: store)
        XCTAssertEqual(viewModel.pendingCount, 1)

        await viewModel.syncPending()

        XCTAssertEqual(service.saved, [WeighInRow(pending)])
        XCTAssertEqual(viewModel.pendingCount, 0)
    }

    func testPendingWinsOverServerForItsDay() async {
        let service = FakeWeighInService(rows: [row(1, 91), row(0, 90)])
        let viewModel = makeViewModel(service: service)
        await viewModel.load()
        XCTAssertEqual(viewModel.weighIns.map(\.weightKg), [91, 90])

        service.isOffline = true
        viewModel.weightText = "89"
        await viewModel.saveEntry()
        await viewModel.load()

        XCTAssertEqual(viewModel.weighIns.map(\.weightKg), [91, 89])
        XCTAssertEqual(viewModel.pendingCount, 1)
    }

    // MARK: - Courbe

    func testPeriodFiltersPointsAndTrend() async {
        let viewModel = makeViewModel(service: FakeWeighInService(rows: [row(40, 90), row(20, 88), row(5, 86), row(0, 85)]))
        await viewModel.load()

        viewModel.period = .week
        XCTAssertEqual(viewModel.visibleWeighIns.map(\.weightKg), [86, 85])
        XCTAssertEqual(viewModel.trendPoints.map(\.averageKg), [86, 85.5])

        viewModel.period = .month
        XCTAssertEqual(viewModel.visibleWeighIns.map(\.weightKg), [88, 86, 85])

        viewModel.period = .all
        XCTAssertEqual(viewModel.visibleWeighIns.count, 4)
        XCTAssertEqual(viewModel.chartRange, 84...91)
    }

    // MARK: - Variation (toujours encourageante)

    func testGainWhileLosingWeightIsNeverGuiltTripping() async {
        let viewModel = makeViewModel(goal: .loseWeight, service: FakeWeighInService(rows: [row(7, 80), row(0, 80.6)]))
        await viewModel.load()
        XCTAssertEqual(viewModel.changeText, "+0,6 kg depuis le début : le poids fluctue, c'est normal. Garde le cap, tu es sur la bonne voie !")
    }

    func testGainIsCelebratedWhenGainingMass() async {
        let viewModel = makeViewModel(goal: .gainMass, service: FakeWeighInService(rows: [row(7, 60), row(0, 61.2)]))
        await viewModel.load()
        XCTAssertEqual(viewModel.changeText, "+1,2 kg depuis le début, bravo !")
    }

    func testStableWeight() async {
        let viewModel = makeViewModel(service: FakeWeighInService(rows: [row(7, 70), row(0, 70)]))
        await viewModel.load()
        XCTAssertEqual(viewModel.changeText, "Stable depuis le début : continue comme ça !")
    }
}
