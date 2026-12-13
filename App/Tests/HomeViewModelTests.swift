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
        let root = RootViewModel(store: InMemoryProfileStore(), auth: FakeAuthService())
        root.load()
        XCTAssertNil(root.profile)
    }

    func testLoadsSavedProfile() {
        let profile = Fixtures.profile()
        let root = RootViewModel(store: InMemoryProfileStore(stored: profile), auth: FakeAuthService())
        root.load()
        XCTAssertEqual(root.profile, profile)
    }

    func testDidSaveClosesEditing() {
        let root = RootViewModel(store: InMemoryProfileStore(), auth: FakeAuthService())
        root.isEditingProfile = true
        let profile = Fixtures.profile()
        root.didSave(profile)
        XCTAssertEqual(root.profile, profile)
        XCTAssertFalse(root.isEditingProfile)
    }

    // MARK: - Session

    func testNoSessionMeansLoginScreen() async {
        let root = RootViewModel(store: InMemoryProfileStore(), auth: FakeAuthService())
        XCTAssertEqual(root.authState, .loading)
        await root.restoreSession()
        XCTAssertEqual(root.authState, .signedOut)
    }

    func testExistingSessionIsRestoredAtLaunch() async {
        let user = AuthUser(id: UUID())
        let root = RootViewModel(store: InMemoryProfileStore(), auth: FakeAuthService(storedUser: user))
        await root.restoreSession()
        XCTAssertEqual(root.authState, .signedIn(user))
    }

    func testMissingConfigIsShownWithoutAuthService() async {
        let root = RootViewModel(store: InMemoryProfileStore(), auth: nil)
        await root.restoreSession()
        XCTAssertEqual(root.authState, .missingConfig)
    }

    func testSignInThenSignOutReturnsToLogin() async {
        let auth = FakeAuthService()
        let root = RootViewModel(store: InMemoryProfileStore(), auth: auth)
        await root.restoreSession()
        let user = AuthUser(id: UUID())
        root.didSignIn(user)
        XCTAssertEqual(root.authState, .signedIn(user))

        root.isEditingProfile = true
        await root.signOut()
        XCTAssertEqual(root.authState, .signedOut)
        XCTAssertFalse(root.isEditingProfile)
        XCTAssertEqual(auth.signOutCount, 1)
    }

    func testSignOutWithoutNetworkStillReturnsToLogin() async {
        let auth = FakeAuthService(storedUser: AuthUser(id: UUID()))
        auth.signOutError = .network
        let root = RootViewModel(store: InMemoryProfileStore(), auth: auth)
        await root.restoreSession()
        await root.signOut()
        XCTAssertEqual(root.authState, .signedOut)
    }
}
