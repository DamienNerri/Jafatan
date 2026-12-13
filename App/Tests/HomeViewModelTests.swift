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

@MainActor
final class RootViewModelTests: XCTestCase {

    func testNoSavedProfileMeansQuestionnaire() {
        let root = RootViewModel(store: InMemoryProfileStore())
        root.load()
        XCTAssertNil(root.profile)
    }

    func testLoadsSavedProfile() {
        let profile = Fixtures.profile()
        let root = RootViewModel(store: InMemoryProfileStore(stored: profile))
        root.load()
        XCTAssertEqual(root.profile, profile)
    }

    func testDidSaveClosesEditing() {
        let root = RootViewModel(store: InMemoryProfileStore())
        root.isEditingProfile = true
        let profile = Fixtures.profile()
        root.didSave(profile)
        XCTAssertEqual(root.profile, profile)
        XCTAssertFalse(root.isEditingProfile)
    }
}
