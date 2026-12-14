import XCTest
import JafatanCore
@testable import Jafatan

@MainActor
final class RootViewModelTests: XCTestCase {

    private let user = AuthUser(id: UUID())
    private let older = Date(timeIntervalSince1970: 1_700_000_000)
    private let newer = Date(timeIntervalSince1970: 1_750_000_000)

    private func makeRoot(
        store: ProfileStore = InMemoryProfileStore(),
        remote: RemoteProfileStore? = FakeRemoteProfileStore(),
        signedIn: Bool = true
    ) -> RootViewModel {
        RootViewModel(store: store, remote: remote, auth: FakeAuthService(storedUser: signedIn ? user : nil))
    }

    // MARK: - Lancement

    func testNoProfileAnywhereMeansQuestionnaire() async {
        let root = makeRoot()
        await root.restoreSession()
        XCTAssertEqual(root.authState, .signedIn(user))
        XCTAssertNil(root.profile)
        XCTAssertFalse(root.isLoadingProfile)
    }

    func testRemoteProfileSkipsQuestionnaireOnNewPhone() async {
        let profile = Fixtures.profile(goal: .gainMass)
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore(row: Fixtures.row(profile, owner: user.id, updatedAt: newer))
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, profile)
        XCTAssertFalse(root.isLoadingProfile)
        XCTAssertEqual(store.stored, Fixtures.cached(profile, owner: user.id, updatedAt: newer))
        XCTAssertEqual(remote.upsertCount, 0)
    }

    func testOfflineLaunchShowsLocalProfile() async {
        let profile = Fixtures.profile()
        let store = InMemoryProfileStore(stored: Fixtures.cached(profile, owner: user.id, pending: true))
        let remote = FakeRemoteProfileStore()
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, profile)
        XCTAssertEqual(store.stored?.pendingUpload, true)
        XCTAssertEqual(remote.upsertCount, 0)
    }

    func testLocalNewerThanServerIsUploadedAtLaunch() async {
        let local = Fixtures.profile(weightKg: 78)
        let store = InMemoryProfileStore(stored: Fixtures.cached(local, owner: user.id, updatedAt: newer, pending: true))
        let remote = FakeRemoteProfileStore(row: Fixtures.row(Fixtures.profile(weightKg: 82), owner: user.id, updatedAt: older))
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, local)
        XCTAssertEqual(remote.upsertedRows, [ProfileRow(profile: local, userId: user.id)])
        XCTAssertEqual(store.stored?.pendingUpload, false)
        XCTAssertEqual(store.stored?.updatedAt, remote.serverNow)
    }

    func testServerNewerReplacesLocalCache() async {
        let server = Fixtures.profile(weightKg: 76)
        let store = InMemoryProfileStore(stored: Fixtures.cached(Fixtures.profile(weightKg: 80), owner: user.id, updatedAt: older))
        let remote = FakeRemoteProfileStore(row: Fixtures.row(server, owner: user.id, updatedAt: newer))
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, server)
        XCTAssertEqual(store.stored, Fixtures.cached(server, owner: user.id, updatedAt: newer))
        XCTAssertEqual(remote.upsertCount, 0)
    }

    func testCacheOfAnotherAccountIsNotShown() async {
        let store = InMemoryProfileStore(stored: Fixtures.cached(owner: UUID(), pending: true))
        let remote = FakeRemoteProfileStore()
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertNil(root.profile)
        XCTAssertEqual(remote.upsertCount, 0)
    }

    func testLegacyCacheIsAdoptedAndUploaded() async {
        let profile = Fixtures.profile()
        let store = InMemoryProfileStore(stored: Fixtures.cached(profile, owner: nil, updatedAt: .distantPast, pending: true))
        let remote = FakeRemoteProfileStore()
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, profile)
        XCTAssertEqual(remote.upsertCount, 1)
        XCTAssertEqual(store.stored?.ownerId, user.id)
        XCTAssertEqual(store.stored?.pendingUpload, false)
    }

    func testWithoutRemoteOnlyLocalCacheIsUsed() async {
        let profile = Fixtures.profile()
        let root = makeRoot(store: InMemoryProfileStore(stored: Fixtures.cached(profile, owner: user.id)), remote: nil)
        await root.restoreSession()
        XCTAssertEqual(root.profile, profile)
    }

    // MARK: - Enregistrement

    func testSaveUploadsAndStoresServerDate() async throws {
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore()
        let root = makeRoot(store: store, remote: remote)
        await root.restoreSession()

        let profile = Fixtures.profile()
        try root.saveLocally(profile)
        XCTAssertEqual(store.stored?.pendingUpload, true)
        await root.didSave(profile)

        XCTAssertEqual(root.profile, profile)
        XCTAssertEqual(remote.upsertCount, 1)
        XCTAssertEqual(remote.row?.id, user.id)
        XCTAssertEqual(store.stored, Fixtures.cached(profile, owner: user.id, updatedAt: remote.serverNow))
    }

    func testOfflineSaveIsKeptThenSentWhenNetworkReturns() async throws {
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore()
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)
        await root.restoreSession()

        let profile = Fixtures.profile()
        try root.saveLocally(profile)
        await root.didSave(profile)

        XCTAssertEqual(root.profile, profile)
        XCTAssertEqual(store.stored?.pendingUpload, true)
        XCTAssertNil(remote.row)

        // Retour du réseau puis retour au premier plan.
        remote.isOffline = false
        await root.flushPending()

        XCTAssertEqual(remote.row, Fixtures.row(profile, owner: user.id, updatedAt: remote.serverNow))
        XCTAssertEqual(store.stored?.pendingUpload, false)
        XCTAssertEqual(root.profile, profile)
    }

    func testUploadedWeightIsRoundedLikeTheServer() async throws {
        let store = InMemoryProfileStore()
        let root = makeRoot(store: store)
        await root.restoreSession()

        let profile = Fixtures.profile(weightKg: 80.123)
        try root.saveLocally(profile)
        await root.didSave(profile)

        XCTAssertEqual(root.profile?.body.weightKg, 80.12)
        XCTAssertEqual(store.stored?.profile.body.weightKg, 80.12)
    }

    func testSaveLocallyRequiresSession() {
        let root = makeRoot(signedIn: false)
        XCTAssertThrowsError(try root.saveLocally(Fixtures.profile()))
    }

    func testDidSaveClosesEditing() async throws {
        let root = makeRoot()
        await root.restoreSession()
        root.isEditingProfile = true
        let profile = Fixtures.profile()
        try root.saveLocally(profile)
        await root.didSave(profile)
        XCTAssertEqual(root.profile, profile)
        XCTAssertFalse(root.isEditingProfile)
    }

    func testProfileSurvivesRestartWithFileStore() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("JafatanTests-\(UUID().uuidString)/profile.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let remote = FakeRemoteProfileStore()
        remote.isOffline = true
        let first = makeRoot(store: FileProfileStore(fileURL: url), remote: remote)
        await first.restoreSession()
        let profile = Fixtures.profile()
        try first.saveLocally(profile)
        await first.didSave(profile)

        // Nouveau lancement : un nouveau RootViewModel relit le fichier.
        let second = makeRoot(store: FileProfileStore(fileURL: url), remote: remote)
        await second.restoreSession()
        XCTAssertEqual(second.profile, profile)
    }

    // MARK: - Session

    func testNoSessionMeansLoginScreen() async {
        let root = makeRoot(signedIn: false)
        XCTAssertEqual(root.authState, .loading)
        await root.restoreSession()
        XCTAssertEqual(root.authState, .signedOut)
    }

    func testMissingConfigIsShownWithoutAuthService() async {
        let root = RootViewModel(store: InMemoryProfileStore(), remote: nil, auth: nil)
        await root.restoreSession()
        XCTAssertEqual(root.authState, .missingConfig)
    }

    func testSignInLoadsProfileThenSignOutHidesIt() async {
        let auth = FakeAuthService()
        let profile = Fixtures.profile()
        let remote = FakeRemoteProfileStore(row: Fixtures.row(profile, owner: user.id, updatedAt: newer))
        let root = RootViewModel(store: InMemoryProfileStore(), remote: remote, auth: auth)
        await root.restoreSession()
        XCTAssertEqual(root.authState, .signedOut)

        await root.didSignIn(user)
        XCTAssertEqual(root.authState, .signedIn(user))
        XCTAssertEqual(root.profile, profile)

        root.isEditingProfile = true
        await root.signOut()
        XCTAssertEqual(root.authState, .signedOut)
        XCTAssertFalse(root.isEditingProfile)
        XCTAssertNil(root.profile)
        XCTAssertEqual(auth.signOutCount, 1)
    }

    func testSignOutWithoutNetworkStillReturnsToLogin() async {
        let auth = FakeAuthService(storedUser: user)
        auth.signOutError = .network
        let root = RootViewModel(store: InMemoryProfileStore(), remote: FakeRemoteProfileStore(), auth: auth)
        await root.restoreSession()
        await root.signOut()
        XCTAssertEqual(root.authState, .signedOut)
    }
}
