import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class CookingModeViewModelTests: XCTestCase {

    private let ingredients = [
        IngredientLine(id: 0, quantityText: "200 g", name: "Riz cuit"),
        IngredientLine(id: 1, quantityText: "100 g", name: "Courgette"),
    ]

    private func makeViewModel(stepCount: Int = 3, screen: FakeScreenAwake? = nil) -> CookingModeViewModel {
        let texts = ["Cuire le riz.", "Couper les courgettes.", "Mélanger et servir chaud."]
        let steps = (0..<stepCount).map { StepLine(id: $0 + 1, text: texts[$0 % texts.count]) }
        return CookingModeViewModel(title: "Bol de riz", steps: steps, ingredients: ingredients, screen: screen ?? FakeScreenAwake())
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
        let viewModel = detail.cookingModeViewModel(screen: FakeScreenAwake())
        XCTAssertEqual(viewModel.title, MealFixtures.riceBowl.title)
        XCTAssertEqual(viewModel.steps, detail.steps)
        XCTAssertEqual(viewModel.ingredients, detail.ingredients)
        XCTAssertEqual(viewModel.stepIngredients.map(\.name), ["Riz cuit"])
    }
}
