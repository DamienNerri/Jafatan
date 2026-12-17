import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class CookingModeViewModelTests: XCTestCase {

    private let ingredients = [
        IngredientLine(id: 0, quantityText: "200 g", name: "Riz cuit"),
        IngredientLine(id: 1, quantityText: "100 g", name: "Courgette"),
    ]

    private func makeViewModel(
        stepCount: Int = 3,
        screen: FakeScreenAwake? = nil,
        notifications: FakeTimerNotifications? = nil,
        clock: FakeClock? = nil
    ) -> CookingModeViewModel {
        let texts = ["Cuire le riz.", "Couper les courgettes.", "Mélanger et servir chaud."]
        // Minuteurs : 10 min sur l'étape 1, aucun sur l'étape 2, 2 min sur l'étape 3.
        let timers: [Int?] = [600, nil, 120]
        let steps = (0..<stepCount).map {
            StepLine(id: $0 + 1, text: texts[$0 % texts.count], timerSeconds: timers[$0 % timers.count])
        }
        let clock = clock ?? FakeClock()
        return CookingModeViewModel(
            title: "Bol de riz",
            steps: steps,
            ingredients: ingredients,
            screen: screen ?? FakeScreenAwake(),
            notifications: notifications ?? FakeTimerNotifications(),
            now: { clock.now }
        )
    }

    // MARK: - Navigation

    func testFirstStep() {
        let viewModel = makeViewModel()
        XCTAssertEqual(viewModel.currentIndex, 0)
        XCTAssertEqual(viewModel.progressText, "Étape 1 sur 3")
        XCTAssertEqual(viewModel.currentStepText, "Cuire le riz.")
        XCTAssertFalse(viewModel.canGoBack)
        XCTAssertTrue(viewModel.canGoForward)
        XCTAssertEqual(viewModel.primaryLabel, CookingModeViewModel.nextLabel)
        viewModel.previous()
        XCTAssertEqual(viewModel.currentIndex, 0)
    }

    func testLastStep() {
        let viewModel = makeViewModel()
        viewModel.next()
        viewModel.next()
        XCTAssertEqual(viewModel.progressText, "Étape 3 sur 3")
        XCTAssertTrue(viewModel.canGoBack)
        XCTAssertFalse(viewModel.canGoForward)
        XCTAssertEqual(viewModel.primaryLabel, CookingModeViewModel.finishLabel)
        viewModel.next()
        XCTAssertEqual(viewModel.currentIndex, 2)
        XCTAssertFalse(viewModel.isFinished)
    }

    func testBackAfterForward() {
        let viewModel = makeViewModel()
        viewModel.primaryAction()
        XCTAssertEqual(viewModel.currentIndex, 1)
        viewModel.previous()
        XCTAssertEqual(viewModel.currentIndex, 0)
        XCTAssertEqual(viewModel.currentStepText, "Cuire le riz.")
    }

    func testSwipeIsClamped() {
        let viewModel = makeViewModel()
        viewModel.go(to: 2)
        XCTAssertEqual(viewModel.currentIndex, 2)
        viewModel.go(to: 7)
        XCTAssertEqual(viewModel.currentIndex, 2)
    }

    func testFinishOnLastStepRestoresScreen() {
        let screen = FakeScreenAwake()
        let viewModel = makeViewModel(stepCount: 1, screen: screen)
        viewModel.start()
        viewModel.primaryAction()
        XCTAssertTrue(viewModel.isFinished)
        XCTAssertFalse(screen.isIdleTimerDisabled)
    }

    func testRecipeWithoutSteps() {
        let viewModel = makeViewModel(stepCount: 0)
        XCTAssertTrue(viewModel.isEmpty)
        XCTAssertEqual(viewModel.progressText, "Aucune étape")
        XCTAssertEqual(viewModel.currentStepText, CookingModeViewModel.emptyText)
        XCTAssertEqual(viewModel.stepIngredients, [])
        XCTAssertEqual(viewModel.primaryLabel, CookingModeViewModel.finishLabel)
    }

    // MARK: - Ingrédients de l'étape

    func testStepIngredients() {
        let viewModel = makeViewModel()
        XCTAssertEqual(viewModel.stepIngredients.map(\.name), ["Riz cuit"])
        viewModel.next()
        XCTAssertEqual(viewModel.stepIngredients.map(\.quantityText), ["100 g"])
        viewModel.next()
        XCTAssertEqual(viewModel.stepIngredients, [])
    }

    // MARK: - Écran toujours allumé

    func testStartKeepsScreenOnAndStopRestoresIt() {
        let screen = FakeScreenAwake(isIdleTimerDisabled: false)
        let viewModel = makeViewModel(screen: screen)
        viewModel.start()
        XCTAssertTrue(screen.isIdleTimerDisabled)
        viewModel.stop()
        XCTAssertFalse(screen.isIdleTimerDisabled)
    }

    func testStopRestoresPreviousTrueValue() {
        let screen = FakeScreenAwake(isIdleTimerDisabled: true)
        let viewModel = makeViewModel(screen: screen)
        viewModel.start()
        viewModel.stop()
        XCTAssertTrue(screen.isIdleTimerDisabled)
    }

    func testDoubleStopHasNoEffect() {
        let screen = FakeScreenAwake()
        let viewModel = makeViewModel(screen: screen)
        viewModel.start()
        viewModel.stop()
        screen.isIdleTimerDisabled = true
        viewModel.stop()
        XCTAssertTrue(screen.isIdleTimerDisabled)
        XCTAssertEqual(screen.writes, [true, false, true])
    }

    func testStopWithoutStartHasNoEffect() {
        let screen = FakeScreenAwake()
        makeViewModel(screen: screen).stop()
        XCTAssertEqual(screen.writes, [])
    }

    func testDoubleStartKeepsOriginalValue() {
        let screen = FakeScreenAwake(isIdleTimerDisabled: false)
        let viewModel = makeViewModel(screen: screen)
        viewModel.start()
        viewModel.start()
        viewModel.stop()
        XCTAssertFalse(screen.isIdleTimerDisabled)
    }

    // MARK: - Depuis le détail de la recette

    func testRecipeDetailBuildsCookingMode() {
        let detail = RecipeDetailViewModel(recipe: MealFixtures.riceBowl, meal: nil, plan: MealFixtures.plan())
        let viewModel = detail.cookingModeViewModel(screen: FakeScreenAwake(), notifications: FakeTimerNotifications())
        XCTAssertEqual(viewModel.title, MealFixtures.riceBowl.title)
        XCTAssertEqual(viewModel.steps.map(\.timerSeconds), [600, nil])
        XCTAssertEqual(viewModel.startTimerLabel(at: 0), "Lancer le minuteur (10 min)")
        XCTAssertNil(viewModel.startTimerLabel(at: 1))
        XCTAssertEqual(viewModel.steps, detail.steps)
        XCTAssertEqual(viewModel.ingredients, detail.ingredients)
        XCTAssertEqual(viewModel.stepIngredients.map(\.name), ["Riz cuit"])
    }

    // MARK: - Minuteurs

    func testStepWithoutTimerHasNoButton() async {
        let notifications = FakeTimerNotifications()
        let viewModel = makeViewModel(notifications: notifications)
        XCTAssertNil(viewModel.timerSeconds(at: 1))
        XCTAssertNil(viewModel.startTimerLabel(at: 1))
        XCTAssertNil(viewModel.startTimerLabel(at: 9))
        await viewModel.startTimer(step: 1)
        XCTAssertFalse(viewModel.isTimerActive(step: 1))
        XCTAssertEqual(notifications.scheduled, [])
    }

    func testStartSchedulesNotificationWithDelayAndId() async {
        let notifications = FakeTimerNotifications()
        let clock = FakeClock()
        let viewModel = makeViewModel(notifications: notifications, clock: clock)
        XCTAssertEqual(viewModel.startTimerLabel(at: 0), "Lancer le minuteur (10 min)")
        await viewModel.startTimer(step: 0)
        XCTAssertTrue(viewModel.isTimerActive(step: 0))
        XCTAssertEqual(viewModel.remainingText(step: 0, at: clock.now), "10:00")
        XCTAssertEqual(notifications.scheduled, [
            .init(id: "jafatan.cooking.0", title: CookingModeViewModel.timerDoneTitle, body: "Étape 1 : Bol de riz", after: 600),
        ])
        XCTAssertFalse(viewModel.showsPermissionExplanation)
        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(notifications.requestCount, 0)

        // Double appui : rien de plus.
        await viewModel.startTimer(step: 0)
        XCTAssertEqual(notifications.scheduled.count, 1)
    }

    func testPauseCancelsAndResumeReschedulesRemaining() async {
        let notifications = FakeTimerNotifications()
        let clock = FakeClock()
        let viewModel = makeViewModel(notifications: notifications, clock: clock)
        await viewModel.startTimer(step: 0)
        clock.advance(125)
        XCTAssertEqual(viewModel.remainingText(step: 0, at: clock.now), "7:55")
        viewModel.pauseTimer(step: 0)
        XCTAssertTrue(viewModel.isTimerPaused(step: 0))
        XCTAssertEqual(notifications.cancelled, ["jafatan.cooking.0"])
        clock.advance(300)
        XCTAssertEqual(viewModel.remaining(step: 0, at: clock.now), 475)
        await viewModel.resumeTimer(step: 0)
        XCTAssertFalse(viewModel.isTimerPaused(step: 0))
        XCTAssertEqual(notifications.scheduled.map(\.after), [600, 475])
        XCTAssertEqual(notifications.scheduled.last?.id, "jafatan.cooking.0")
    }

    func testCancelRemovesTimerAndNotification() async {
        let notifications = FakeTimerNotifications()
        let viewModel = makeViewModel(notifications: notifications)
        await viewModel.startTimer(step: 2)
        viewModel.cancelTimer(step: 2)
        XCTAssertFalse(viewModel.isTimerActive(step: 2))
        XCTAssertEqual(notifications.cancelled, ["jafatan.cooking.2"])
        XCTAssertNotNil(viewModel.startTimerLabel(at: 2))
    }

    func testSeveralTimersAndBannerOfOtherSteps() async {
        let notifications = FakeTimerNotifications()
        let clock = FakeClock()
        let viewModel = makeViewModel(notifications: notifications, clock: clock)
        await viewModel.startTimer(step: 0)
        viewModel.go(to: 2)
        await viewModel.startTimer(step: 2)
        XCTAssertEqual(viewModel.otherActiveTimers, [0])
        XCTAssertEqual(notifications.scheduled.map(\.id), ["jafatan.cooking.0", "jafatan.cooking.2"])
        XCTAssertEqual(notifications.scheduled.map(\.body), ["Étape 1 : Bol de riz", "Étape 3 : Bol de riz"])
        clock.advance(130)
        XCTAssertTrue(viewModel.isTimerFinished(step: 2, at: clock.now))
        XCTAssertEqual(viewModel.remainingText(step: 2, at: clock.now), CookingModeViewModel.timerDoneText)
        XCTAssertEqual(viewModel.remainingText(step: 0, at: clock.now), "7:50")
    }

    func testBackFromBackgroundRecomputesFromEndDate() async {
        let clock = FakeClock()
        let viewModel = makeViewModel(clock: clock)
        await viewModel.startTimer(step: 0)
        clock.advance(3600)
        viewModel.refresh()
        XCTAssertEqual(viewModel.lastRefresh, clock.now)
        XCTAssertEqual(viewModel.remaining(step: 0, at: clock.now), 0)
        XCTAssertTrue(viewModel.isTimerFinished(step: 0, at: clock.now))
        XCTAssertEqual(viewModel.remainingText(step: 0, at: clock.now), "C'est prêt !")
    }

    func testFirstTimerExplainsThenAsksPermission() async {
        let notifications = FakeTimerNotifications(status: .notDetermined, grants: true)
        let viewModel = makeViewModel(notifications: notifications)
        await viewModel.startTimer(step: 0)
        XCTAssertTrue(viewModel.isTimerActive(step: 0), "Le minuteur tourne avant même la réponse")
        XCTAssertTrue(viewModel.showsPermissionExplanation)
        XCTAssertEqual(notifications.requestCount, 0)
        XCTAssertEqual(notifications.scheduled, [])

        await viewModel.confirmPermission()
        XCTAssertFalse(viewModel.showsPermissionExplanation)
        XCTAssertEqual(notifications.requestCount, 1)
        XCTAssertEqual(notifications.scheduled.map(\.id), ["jafatan.cooking.0"])
        XCTAssertNil(viewModel.notice)
    }

    func testPermissionDeniedKeepsTimerWithMessage() async {
        let notifications = FakeTimerNotifications(status: .notDetermined, grants: false)
        let viewModel = makeViewModel(notifications: notifications)
        await viewModel.startTimer(step: 0)
        await viewModel.confirmPermission()
        XCTAssertTrue(viewModel.isTimerActive(step: 0))
        XCTAssertEqual(notifications.scheduled, [])
        XCTAssertEqual(viewModel.notice, CookingModeViewModel.deniedNotice)

        // Déjà refusé : message direct, pas de nouvelle demande.
        viewModel.dismissNotice()
        await viewModel.startTimer(step: 2)
        XCTAssertTrue(viewModel.isTimerActive(step: 2))
        XCTAssertEqual(notifications.requestCount, 1)
        XCTAssertFalse(viewModel.showsPermissionExplanation)
        XCTAssertEqual(viewModel.notice, CookingModeViewModel.deniedNotice)
        XCTAssertEqual(notifications.scheduled, [])
    }

    func testDeclineExplanation() async {
        let notifications = FakeTimerNotifications(status: .notDetermined)
        let viewModel = makeViewModel(notifications: notifications)
        await viewModel.startTimer(step: 0)
        viewModel.declinePermission()
        XCTAssertFalse(viewModel.showsPermissionExplanation)
        XCTAssertTrue(viewModel.isTimerActive(step: 0))
        XCTAssertEqual(notifications.requestCount, 0)
        XCTAssertEqual(viewModel.notice, CookingModeViewModel.deniedNotice)
    }

    func testScheduleFailureShowsMessage() async {
        let notifications = FakeTimerNotifications()
        notifications.failOnSchedule = true
        let viewModel = makeViewModel(notifications: notifications)
        await viewModel.startTimer(step: 0)
        XCTAssertTrue(viewModel.isTimerActive(step: 0))
        XCTAssertEqual(viewModel.notice, CookingModeViewModel.scheduleFailedNotice)
    }

    func testStopCancelsAllTimers() async {
        let notifications = FakeTimerNotifications()
        let screen = FakeScreenAwake()
        let viewModel = makeViewModel(screen: screen, notifications: notifications)
        viewModel.start()
        await viewModel.startTimer(step: 0)
        await viewModel.startTimer(step: 2)
        viewModel.stop()
        XCTAssertFalse(viewModel.isTimerActive(step: 0))
        XCTAssertFalse(viewModel.isTimerActive(step: 2))
        XCTAssertEqual(Set(notifications.cancelled), ["jafatan.cooking.0", "jafatan.cooking.2"])
        XCTAssertFalse(screen.isIdleTimerDisabled)

        // Idempotent : rien de plus au second appel.
        viewModel.stop()
        XCTAssertEqual(notifications.cancelled.count, 2)
        XCTAssertEqual(screen.writes, [true, false])
    }
}
