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
}
