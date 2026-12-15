import XCTest
@testable import Jafatan

@MainActor
final class SettingsViewModelTests: XCTestCase {

    /// Compteurs des actions appelées par le ViewModel.
    private final class Calls {
        var signOut = 0
        var delete = 0
        var deleteError: Error?
    }

    private func makeViewModel(
        email: String? = "moi@example.com",
        calls: Calls = Calls()
    ) -> SettingsViewModel {
        SettingsViewModel(
            loadEmail: { email },
            versionText: "Version 0.1.0 (1)",
            signOut: { calls.signOut += 1 },
            deleteAccount: {
                calls.delete += 1
                if let error = calls.deleteError { throw error }
            }
        )
    }

    // MARK: - Affichage

    func testEmailAndVersionAreShown() async {
        let viewModel = makeViewModel()
        await viewModel.load()
        XCTAssertEqual(viewModel.emailText, "moi@example.com")
        XCTAssertEqual(viewModel.versionText, "Version 0.1.0 (1)")
    }

    func testMissingEmailShowsNeutralText() async {
        let viewModel = makeViewModel(email: nil)
        await viewModel.load()
        XCTAssertEqual(viewModel.emailText, "E-mail indisponible")
    }

    func testVersionTextFromInfoDictionary() {
        XCTAssertEqual(
            SettingsViewModel.versionText(info: ["CFBundleShortVersionString": "1.2.0", "CFBundleVersion": "7"]),
            "Version 1.2.0 (7)"
        )
        XCTAssertEqual(SettingsViewModel.versionText(info: ["CFBundleShortVersionString": "1.2.0"]), "Version 1.2.0")
        XCTAssertEqual(SettingsViewModel.versionText(info: nil), "Version inconnue")
    }

    // MARK: - Déconnexion

    func testSignOutCallsAction() async {
        let calls = Calls()
        let viewModel = makeViewModel(calls: calls)
        await viewModel.signOut()
        XCTAssertEqual(calls.signOut, 1)
        XCTAssertFalse(viewModel.isSigningOut)
    }

    // MARK: - Suppression

    func testDeletionNeedsBothConfirmations() async {
        let calls = Calls()
        let viewModel = makeViewModel(calls: calls)

        // Sans aucune confirmation.
        await viewModel.confirmDeletion()
        XCTAssertEqual(calls.delete, 0)

        // 1ʳᵉ confirmation seulement.
        viewModel.requestDeletion()
        XCTAssertEqual(viewModel.deletionStep, .warning)
        viewModel.confirmationText = SettingsViewModel.confirmationWord
        await viewModel.confirmDeletion()
        XCTAssertEqual(calls.delete, 0)

        // 2ᵉ étape, mais mauvais mot.
        viewModel.confirmWarning()
        XCTAssertEqual(viewModel.deletionStep, .typing)
        XCTAssertEqual(viewModel.confirmationText, "")
        viewModel.confirmationText = "supprime"
        XCTAssertFalse(viewModel.canConfirmDeletion)
        await viewModel.confirmDeletion()
        XCTAssertEqual(calls.delete, 0)

        // Bon mot (casse et espaces ignorés).
        viewModel.confirmationText = " supprimer "
        XCTAssertTrue(viewModel.canConfirmDeletion)
        await viewModel.confirmDeletion()
        XCTAssertEqual(calls.delete, 1)
        XCTAssertEqual(viewModel.deletionStep, .idle)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isDeleting)
    }

    func testCancelStopsDeletion() async {
        let calls = Calls()
        let viewModel = makeViewModel(calls: calls)
        viewModel.requestDeletion()
        viewModel.confirmWarning()
        viewModel.confirmationText = SettingsViewModel.confirmationWord
        viewModel.cancelDeletion()

        XCTAssertEqual(viewModel.deletionStep, .idle)
        XCTAssertFalse(viewModel.canConfirmDeletion)
        await viewModel.confirmDeletion()
        XCTAssertEqual(calls.delete, 0)
    }

    func testNetworkFailureShowsMessage() async {
        let calls = Calls()
        calls.deleteError = AuthServiceError.network
        let viewModel = makeViewModel(calls: calls)
        viewModel.requestDeletion()
        viewModel.confirmWarning()
        viewModel.confirmationText = SettingsViewModel.confirmationWord

        await viewModel.confirmDeletion()

        XCTAssertEqual(calls.delete, 1)
        XCTAssertEqual(viewModel.errorMessage, AuthServiceError.network.message)
        // On reste sur la 2ᵉ confirmation pour pouvoir réessayer.
        XCTAssertEqual(viewModel.deletionStep, .typing)
        XCTAssertFalse(viewModel.isDeleting)

        // Annuler efface le message.
        viewModel.cancelDeletion()
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.deletionStep, .idle)
    }

    func testUnexpectedFailureShowsGenericDeletionMessage() async {
        struct Boom: Error {}
        let calls = Calls()
        calls.deleteError = Boom()
        let viewModel = makeViewModel(calls: calls)
        viewModel.requestDeletion()
        viewModel.confirmWarning()
        viewModel.confirmationText = SettingsViewModel.confirmationWord

        await viewModel.confirmDeletion()

        XCTAssertEqual(viewModel.errorMessage, AuthServiceError.deleteFailed.message)
    }

    // MARK: - De bout en bout avec le RootViewModel

    func testEndToEndDeletionWithRootViewModel() async {
        let user = AuthUser(id: UUID())
        let auth = FakeAuthService(storedUser: user)
        let store = InMemoryProfileStore(stored: Fixtures.cached(owner: user.id))
        let root = RootViewModel(store: store, remote: FakeRemoteProfileStore(), auth: auth)
        await root.restoreSession()
        let viewModel = SettingsViewModel(
            loadEmail: { await root.currentEmail() },
            versionText: "Version 0.1.0 (1)",
            signOut: { await root.signOut() },
            deleteAccount: { try await root.deleteAccount() }
        )

        await viewModel.load()
        XCTAssertEqual(viewModel.emailText, "test@example.com")

        viewModel.requestDeletion()
        viewModel.confirmWarning()
        viewModel.confirmationText = SettingsViewModel.confirmationWord
        await viewModel.confirmDeletion()

        XCTAssertEqual(auth.deleteCount, 1)
        XCTAssertNil(store.stored)
        XCTAssertEqual(root.authState, .signedOut)
    }

    func testEndToEndFailureKeepsUserSignedInWithCache() async {
        let user = AuthUser(id: UUID())
        let auth = FakeAuthService(storedUser: user)
        auth.deleteError = .deleteFailed
        let cached = Fixtures.cached(owner: user.id)
        let store = InMemoryProfileStore(stored: cached)
        // Sans serveur de profils : le cache n'est pas modifié par la synchro.
        let root = RootViewModel(store: store, remote: nil, auth: auth)
        await root.restoreSession()
        let viewModel = SettingsViewModel(
            loadEmail: { await root.currentEmail() },
            versionText: "",
            signOut: { await root.signOut() },
            deleteAccount: { try await root.deleteAccount() }
        )

        viewModel.requestDeletion()
        viewModel.confirmWarning()
        viewModel.confirmationText = SettingsViewModel.confirmationWord
        await viewModel.confirmDeletion()

        XCTAssertEqual(viewModel.errorMessage, AuthServiceError.deleteFailed.message)
        XCTAssertEqual(store.stored, cached)
        XCTAssertEqual(root.authState, .signedIn(user))
    }
}
