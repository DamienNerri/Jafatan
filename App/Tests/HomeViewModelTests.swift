import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class HomeViewModelTests: XCTestCase {

    func testShowsTargetsOfProfile() {
        let profile = Fixtures.profile()
        let viewModel = HomeViewModel(profile: profile)
        XCTAssertEqual(viewModel.targets, profile.targets)
        XCTAssertEqual(viewModel.caloriesText, "\(profile.targets.calories) kcal")
    }

    func testUpdateRefreshesTargets() {
        let viewModel = HomeViewModel(profile: Fixtures.profile(goal: .loseWeight))
        let gain = Fixtures.profile(goal: .gainMass)
        viewModel.update(gain)
        XCTAssertEqual(viewModel.targets, gain.targets)
        XCTAssertTrue(viewModel.greeting.contains("muscle"))
    }

    func testFoodSummaryInvitesToFillPreferences() {
        let viewModel = HomeViewModel(profile: Fixtures.profile())
        XCTAssertEqual(viewModel.foodSummary, "Dis-nous ce que tu aimes manger pour des menus faits pour toi.")
    }

    func testFoodSummaryShowsPreferences() {
        let viewModel = HomeViewModel(profile: Fixtures.profile(food: Fixtures.food(diet: .vegetarian, meals: 4)))
        XCTAssertEqual(viewModel.foodSummary, "Végétarien · 4 repas par jour · 20 min max · allergies prises en compte")
    }
}
