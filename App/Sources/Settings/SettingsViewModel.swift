import Foundation

/// État de l'écran Réglages : e-mail du compte (affiché seulement), version de l'app, déconnexion
/// et suppression du compte en deux confirmations.
@MainActor
final class SettingsViewModel: ObservableObject {
    /// Étapes de la suppression du compte.
    enum DeletionStep: Equatable {
        /// Aucune suppression en cours.
        case idle
        /// 1ʳᵉ confirmation : alerte « Supprimer ton compte ? ».
        case warning
        /// 2ᵉ confirmation : il faut taper le mot de confirmation.
        case typing
    }

    /// Mot à taper pour confirmer la suppression.
    static let confirmationWord = "SUPPRIMER"

    @Published private(set) var email: String?
    @Published private(set) var deletionStep: DeletionStep = .idle
    @Published var confirmationText = ""
    @Published private(set) var isDeleting = false
    @Published private(set) var isSigningOut = false
    @Published var errorMessage: String?

    let versionText: String

    private let loadEmail: () async -> String?
    private let signOutAction: () async -> Void
    private let deleteAccountAction: () async throws -> Void

    init(
        loadEmail: @escaping () async -> String?,
        versionText: String,
        signOut: @escaping () async -> Void,
        deleteAccount: @escaping () async throws -> Void
    ) {
        self.loadEmail = loadEmail
        self.versionText = versionText
        self.signOutAction = signOut
        self.deleteAccountAction = deleteAccount
    }

    /// Texte de la version, par exemple « Version 0.1.0 (1) ».
    static func versionText(info: [String: Any]?) -> String {
        let version = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (version, build) {
        case let (version?, build?): return "Version \(version) (\(build))"
        case let (version?, nil): return "Version \(version)"
        default: return "Version inconnue"
        }
    }

    /// E-mail à afficher, ou un texte neutre s'il est inconnu.
    var emailText: String { email ?? "E-mail indisponible" }

    func load() async {
        email = await loadEmail()
    }

    func signOut() async {
        guard !isSigningOut, !isDeleting else { return }
        isSigningOut = true
        await signOutAction()
        isSigningOut = false
    }

    // MARK: - Suppression du compte

    /// Bouton « Supprimer mon compte » : ouvre la 1ʳᵉ confirmation.
    func requestDeletion() {
        guard !isDeleting else { return }
        errorMessage = nil
        confirmationText = ""
        deletionStep = .warning
    }

    /// 1ʳᵉ confirmation acceptée : on demande de taper le mot de confirmation.
    func confirmWarning() {
        guard deletionStep == .warning else { return }
        confirmationText = ""
        deletionStep = .typing
    }

    func cancelDeletion() {
        guard !isDeleting else { return }
        deletionStep = .idle
        confirmationText = ""
        errorMessage = nil
    }

    /// La 2ᵉ confirmation est valide (mot tapé, espaces et casse ignorés).
    var canConfirmDeletion: Bool {
        deletionStep == .typing
            && confirmationText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == Self.confirmationWord
            && !isDeleting
    }

    /// Lance la suppression, seulement après les deux confirmations.
    func confirmDeletion() async {
        guard canConfirmDeletion else { return }
        isDeleting = true
        errorMessage = nil
        do {
            try await deleteAccountAction()
            deletionStep = .idle
            confirmationText = ""
        } catch let error as AuthServiceError {
            // On reste sur la 2ᵉ confirmation : le message s'affiche et on peut réessayer.
            errorMessage = error.message
        } catch {
            errorMessage = AuthServiceError.deleteFailed.message
        }
        isDeleting = false
    }
}
