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

    // MARK: - Bloc de préférences illisible sur le serveur

    func testUnreadableServerFoodKeepsProfileAndSportWithoutQuestionnaire() async {
        let server = Fixtures.profile(goal: .gainMass, sport: Fixtures.sport())
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore(row: Fixtures.rowWithUnreadable(food: true, server, owner: user.id, updatedAt: newer))
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, server)
        XCTAssertNil(root.profile?.food)
        XCTAssertEqual(root.profile?.sport, Fixtures.sport())
        XCTAssertFalse(root.isLoadingProfile)
        XCTAssertEqual(store.stored, Fixtures.cached(server, owner: user.id, updatedAt: newer))
        XCTAssertEqual(remote.upsertCount, 0)
    }

    func testUnreadableServerSportKeepsProfileAndFood() async {
        let server = Fixtures.profile(food: Fixtures.food())
        let remote = FakeRemoteProfileStore(row: Fixtures.rowWithUnreadable(sport: true, server, owner: user.id, updatedAt: newer))
        let root = makeRoot(remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, server)
        XCTAssertNil(root.profile?.sport)
        XCTAssertEqual(root.profile?.food, Fixtures.food())
        XCTAssertEqual(remote.upsertCount, 0)
    }

    func testUnreadableServerBlockIsNotResentInALoop() async {
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore(row: Fixtures.rowWithUnreadable(food: true, sport: true, owner: user.id, updatedAt: newer))
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()
        await root.loadProfile(for: user)
        await root.flushPending()

        XCTAssertEqual(remote.upsertCount, 0)
        XCTAssertEqual(store.stored?.pendingUpload, false)
        XCTAssertEqual(remote.row?.foodPreferences, .invalid)
        XCTAssertEqual(remote.row?.sportPreferences, .invalid)
        XCTAssertEqual(root.profile, Fixtures.profile())
    }

    func testOlderPendingCacheDoesNotOverwriteServerWithUnreadableBlock() async {
        // Avant : la ligne serveur était traitée comme absente et le cache plus ancien l'écrasait.
        let local = Fixtures.profile(weightKg: 90)
        let server = Fixtures.profile(weightKg: 76)
        let store = InMemoryProfileStore(stored: Fixtures.cached(local, owner: user.id, updatedAt: older, pending: true))
        let remote = FakeRemoteProfileStore(row: Fixtures.rowWithUnreadable(food: true, server, owner: user.id, updatedAt: newer))
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(remote.upsertCount, 0)
        XCTAssertEqual(remote.row?.weightKg, 76)
        XCTAssertEqual(root.profile, server)
        XCTAssertEqual(store.stored, Fixtures.cached(server, owner: user.id, updatedAt: newer))
    }

    func testNewerPendingCacheIsSentWithoutTheUnreadableBlock() async {
        let local = Fixtures.profile(weightKg: 78)
        let store = InMemoryProfileStore(stored: Fixtures.cached(local, owner: user.id, updatedAt: newer, pending: true))
        let remote = FakeRemoteProfileStore(row: Fixtures.rowWithUnreadable(food: true, Fixtures.profile(weightKg: 82), owner: user.id, updatedAt: older))
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(remote.upsertCount, 1)
        let sent = remote.upsertedRows.last
        XCTAssertEqual(sent?.foodPreferences, .empty)
        XCTAssertNil(sent?.updatePayload.foodPreferences)
        // Le serveur garde sa colonne : ni `null` ni `{}` envoyé à la place du bloc illisible.
        XCTAssertEqual(remote.row?.foodPreferences, .invalid)
        XCTAssertEqual(remote.row?.weightKg, 78)
        XCTAssertEqual(root.profile, local)
        XCTAssertEqual(store.stored?.pendingUpload, false)

        // Plus rien à envoyer ensuite.
        await root.loadProfile(for: user)
        XCTAssertEqual(remote.upsertCount, 1)
    }

    func testRefillingUnreadableFoodSendsItToTheServer() async throws {
        let remote = FakeRemoteProfileStore(row: Fixtures.rowWithUnreadable(food: true, owner: user.id, updatedAt: older))
        let root = makeRoot(remote: remote)
        await root.restoreSession()
        XCTAssertNil(root.profile?.food)

        try root.saveFoodLocally(Fixtures.food())
        await root.didSaveFood()

        XCTAssertEqual(remote.upsertCount, 1)
        XCTAssertEqual(remote.row?.foodPreferences, .value(Fixtures.food()))
        XCTAssertEqual(root.profile?.food, Fixtures.food())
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

    // MARK: - Retour du réseau (relecture n°1)

    func testPendingCacheOlderThanServerIsNotUploadedWhenNetworkReturns() async {
        let local = Fixtures.profile(weightKg: 82)
        let server = Fixtures.profile(weightKg: 76)
        let store = InMemoryProfileStore(stored: Fixtures.cached(local, owner: user.id, updatedAt: older, pending: true))
        let remote = FakeRemoteProfileStore(row: Fixtures.row(server, owner: user.id, updatedAt: newer))
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()
        XCTAssertEqual(root.profile, local)

        remote.isOffline = false
        await root.flushPending()

        XCTAssertEqual(remote.upsertCount, 0)
        XCTAssertEqual(remote.row, Fixtures.row(server, owner: user.id, updatedAt: newer))
        XCTAssertEqual(root.profile, server)
        XCTAssertEqual(store.stored, Fixtures.cached(server, owner: user.id, updatedAt: newer))
        XCTAssertEqual(store.stored?.pendingUpload, false)
    }

    func testLegacyFileDoesNotOverwriteServerProfileWhenNetworkReturns() async {
        let legacy = Fixtures.profile(weightKg: 90)
        let server = Fixtures.profile(goal: .gainMass)
        let store = InMemoryProfileStore(stored: Fixtures.cached(legacy, owner: nil, updatedAt: .distantPast, pending: true))
        let remote = FakeRemoteProfileStore(row: Fixtures.row(server, owner: user.id, updatedAt: older))
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()
        XCTAssertEqual(root.profile, legacy)

        remote.isOffline = false
        await root.flushPending()

        XCTAssertEqual(remote.upsertCount, 0)
        XCTAssertEqual(root.profile, server)
        XCTAssertEqual(store.stored, Fixtures.cached(server, owner: user.id, updatedAt: older))
    }

    func testPendingCacheNewerThanServerIsSentWhenNetworkReturns() async {
        let local = Fixtures.profile(weightKg: 78)
        let store = InMemoryProfileStore(stored: Fixtures.cached(local, owner: user.id, updatedAt: newer, pending: true))
        let remote = FakeRemoteProfileStore(row: Fixtures.row(Fixtures.profile(weightKg: 82), owner: user.id, updatedAt: older))
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)
        await root.restoreSession()

        remote.isOffline = false
        await root.flushPending()

        XCTAssertEqual(remote.upsertedRows, [ProfileRow(profile: local, userId: user.id)])
        XCTAssertEqual(root.profile, local)
        XCTAssertEqual(store.stored, Fixtures.cached(local, owner: user.id, updatedAt: remote.serverNow))
    }

    func testPendingCacheIsSentWhenServerHasNoRow() async {
        let local = Fixtures.profile()
        let store = InMemoryProfileStore(stored: Fixtures.cached(local, owner: user.id, updatedAt: older, pending: true))
        let remote = FakeRemoteProfileStore()
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)
        await root.restoreSession()

        remote.isOffline = false
        await root.flushPending()

        XCTAssertEqual(remote.upsertCount, 1)
        XCTAssertEqual(remote.row?.id, user.id)
        XCTAssertEqual(store.stored?.pendingUpload, false)
    }

    func testStillOfflineKeepsPendingCache() async {
        let cached = Fixtures.cached(Fixtures.profile(), owner: user.id, updatedAt: newer, pending: true)
        let store = InMemoryProfileStore(stored: cached)
        let remote = FakeRemoteProfileStore(row: Fixtures.row(owner: user.id, updatedAt: older))
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)
        await root.restoreSession()

        await root.flushPending()

        XCTAssertEqual(store.stored, cached)
        XCTAssertEqual(root.profile, cached.profile)
        XCTAssertEqual(remote.upsertedRows, [])
    }

    func testSecondSaveIsSentEvenIfPhoneClockIsBehindServer() async throws {
        // Le faux serveur date ses écritures en 2027 : l'horloge de l'iPhone est « en retard ».
        let store = InMemoryProfileStore()
        let remote = FakeRemoteProfileStore()
        let root = makeRoot(store: store, remote: remote)
        await root.restoreSession()

        let first = Fixtures.profile(weightKg: 80)
        try root.saveLocally(first)
        await root.didSave(first)
        let second = Fixtures.profile(weightKg: 79)
        try root.saveLocally(second)
        await root.didSave(second)

        XCTAssertEqual(remote.upsertCount, 2)
        XCTAssertEqual(remote.row?.weightKg, 79)
        XCTAssertEqual(root.profile, second)
        XCTAssertEqual(store.stored?.pendingUpload, false)
    }

    func testLocalEditDuringSlowFetchIsNotOverwrittenByServer() async {
        let server = Fixtures.profile(weightKg: 76)
        let edited = Fixtures.cached(Fixtures.profile(weightKg: 74), owner: user.id, updatedAt: newer, pending: true)
        let store = InMemoryProfileStore(stored: Fixtures.cached(Fixtures.profile(weightKg: 80), owner: user.id, updatedAt: older))
        let remote = FakeRemoteProfileStore(row: Fixtures.row(server, owner: user.id, updatedAt: newer))
        remote.duringFetch = { store.stored = edited }
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(store.stored, edited)
        XCTAssertEqual(root.profile, edited.profile)
    }

    func testFailedFetchAttachesLegacyCacheToAccount() async {
        let profile = Fixtures.profile()
        let store = InMemoryProfileStore(stored: Fixtures.cached(profile, owner: nil, updatedAt: .distantPast, pending: true))
        let remote = FakeRemoteProfileStore()
        remote.isOffline = true
        let root = makeRoot(store: store, remote: remote)

        await root.restoreSession()

        XCTAssertEqual(root.profile, profile)
        XCTAssertEqual(store.stored?.ownerId, user.id)
        XCTAssertEqual(store.stored?.pendingUpload, true)

        // Un autre compte sur cet iPhone ne voit pas ce cache.
        let other = RootViewModel(store: store, remote: remote, auth: FakeAuthService(storedUser: AuthUser(id: UUID())))
        await other.restoreSession()
        XCTAssertNil(other.profile)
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

    // MARK: - Suppression du compte

    func testDeleteAccountClearsLocalCacheAndSignsOut() async throws {
        let auth = FakeAuthService(storedUser: user)
        let store = InMemoryProfileStore(stored: Fixtures.cached(owner: user.id, pending: true))
        let root = RootViewModel(store: store, remote: FakeRemoteProfileStore(), auth: auth)
        await root.restoreSession()
        root.isShowingSettings = true

        try await root.deleteAccount()

        XCTAssertEqual(auth.deleteCount, 1)
        XCTAssertNil(store.stored)
        XCTAssertNil(root.profile)
        XCTAssertFalse(root.isShowingSettings)
        XCTAssertEqual(root.authState, .signedOut)
    }

    func testDeleteAccountAlsoClearsMealPlanCache() async throws {
        let auth = FakeAuthService(storedUser: user)
        let mealStore = InMemoryMealPlanStore(stored: CachedMealPlan(ownerId: user.id, plan: MealFixtures.plan(), savedAt: Date()))
        let root = RootViewModel(
            store: InMemoryProfileStore(stored: Fixtures.cached(owner: user.id)),
            remote: FakeRemoteProfileStore(),
            auth: auth,
            mealPlans: FakeMealPlanService(),
            mealPlanStore: mealStore
        )
        await root.restoreSession()

        try await root.deleteAccount()

        XCTAssertNil(mealStore.stored)
    }

    func testDeleteAccountAlsoClearsShoppingList() async throws {
        let auth = FakeAuthService(storedUser: user)
        let shoppingStore = InMemoryShoppingListStore(stored: SavedShoppingList(
            id: UUID(), ownerId: user.id, shoppingDate: MealFixtures.monday, days: 7,
            lines: [], updatedAt: Date(), needsSync: false))
        let root = RootViewModel(
            store: InMemoryProfileStore(stored: Fixtures.cached(owner: user.id)),
            remote: FakeRemoteProfileStore(),
            auth: auth,
            shoppingLists: FakeShoppingListService(),
            shoppingListStore: shoppingStore
        )
        await root.restoreSession()

        try await root.deleteAccount()

        XCTAssertNil(shoppingStore.stored)
    }

    func testDeleteAccountAlsoClearsWeighIns() async throws {
        let auth = FakeAuthService(storedUser: user)
        let weighInStore = InMemoryWeighInStore(stored: .empty(ownerId: user.id))
        let root = RootViewModel(
            store: InMemoryProfileStore(stored: Fixtures.cached(owner: user.id)),
            remote: FakeRemoteProfileStore(),
            auth: auth,
            weighIns: FakeWeighInService(),
            weighInStore: weighInStore
        )
        await root.restoreSession()

        try await root.deleteAccount()

        XCTAssertNil(weighInStore.stored)
    }

    func testDeleteAccountAlsoClearsWorkoutPlan() async throws {
        let auth = FakeAuthService(storedUser: user)
        let workoutStore = InMemoryWorkoutPlanStore(stored: WorkoutFixtures.cached(owner: user.id))
        let root = RootViewModel(
            store: InMemoryProfileStore(stored: Fixtures.cached(owner: user.id)),
            remote: FakeRemoteProfileStore(),
            auth: auth,
            workoutPlans: FakeWorkoutPlanService(),
            workoutPlanStore: workoutStore
        )
        await root.restoreSession()

        try await root.deleteAccount()

        XCTAssertNil(workoutStore.stored)
    }

        func testRequestFoodPreferencesOpensSheetWithMessageThenSaveClearsIt() async throws {
        let root = makeRoot(store: InMemoryProfileStore(stored: Fixtures.cached(owner: user.id)))
        await root.restoreSession()

        root.requestFoodPreferences(message: MealPlanViewModel.foodPreferencesMessage)
        XCTAssertTrue(root.isEditingFood)
        XCTAssertEqual(root.foodPreferencesIntro, MealPlanViewModel.foodPreferencesMessage)

        try root.saveFoodLocally(Fixtures.food())
        await root.didSaveFood()
        XCTAssertFalse(root.isEditingFood)
        XCTAssertNil(root.foodPreferencesIntro)
        XCTAssertNotNil(root.profile?.food)
    }

    func testFailedDeletionKeepsCacheAndSession() async {
        let auth = FakeAuthService(storedUser: user)
        auth.deleteError = .network
        let profile = Fixtures.profile()
        let cached = Fixtures.cached(profile, owner: user.id, pending: true)
        let store = InMemoryProfileStore(stored: cached)
        let remote = FakeRemoteProfileStore()
        remote.isOffline = true
        let root = RootViewModel(store: store, remote: remote, auth: auth)
        await root.restoreSession()

        do {
            try await root.deleteAccount()
            XCTFail("La suppression aurait dû échouer")
        } catch {
            XCTAssertEqual(error as? AuthServiceError, .network)
        }

        XCTAssertEqual(store.stored, cached)
        XCTAssertEqual(root.profile, profile)
        XCTAssertEqual(root.authState, .signedIn(user))
    }

    func testDeleteAccountRequiresSession() async {
        let auth = FakeAuthService()
        let root = RootViewModel(store: InMemoryProfileStore(), remote: nil, auth: auth)
        await root.restoreSession()
        do {
            try await root.deleteAccount()
            XCTFail("Sans session, rien ne doit être supprimé")
        } catch {}
        XCTAssertEqual(auth.deleteCount, 0)
    }

    func testCurrentEmailComesFromAuth() async {
        let auth = FakeAuthService(storedUser: user)
        auth.email = "moi@example.com"
        let root = RootViewModel(store: InMemoryProfileStore(), remote: nil, auth: auth)
        await root.restoreSession()
        let email = await root.currentEmail()
        XCTAssertEqual(email, "moi@example.com")
    }
}
