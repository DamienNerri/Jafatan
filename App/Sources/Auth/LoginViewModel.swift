import Foundation
import JafatanCore

/// Connexion en deux étapes : saisie de l'e-mail, puis du code à 6 chiffres reçu par e-mail.
@MainActor
final class LoginViewModel: ObservableObject {
    enum Step: Equatable {
        case email
        case code
    }

    @Published var email = ""
    @Published var code = ""
    @Published private(set) var step: Step = .email
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var infoMessage: String?

    /// Adresse normalisée à laquelle le code a été envoyé.
    private(set) var sentEmail: String?

    private let auth: AuthService
    private let onSignedIn: (AuthUser) -> Void

    init(auth: AuthService, onSignedIn: @escaping (AuthUser) -> Void) {
        self.auth = auth
        self.onSignedIn = onSignedIn
    }

    /// Valide l'e-mail localement puis demande l'envoi du code.
    func sendCode() async {
        guard !isLoading else { return }
        let normalized: String
        do {
            normalized = try LoginInput.normalizedEmail(email)
        } catch {
            show(error)
            return
        }
        if await requestCode(for: normalized) {
            sentEmail = normalized
            email = normalized
            code = ""
            step = .code
            infoMessage = "Code envoyé à \(normalized). Regarde ta boîte mail (et les indésirables)."
        }
    }

    /// Valide le code localement puis le vérifie auprès du serveur.
    func verifyCode() async {
        guard !isLoading, let sentEmail else { return }
        let normalizedCode: String
        do {
            normalizedCode = try LoginInput.normalizedCode(code)
        } catch {
            show(error)
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let user = try await auth.verify(email: sentEmail, code: normalizedCode)
            onSignedIn(user)
        } catch {
            show(error)
        }
    }

    /// Renvoie un nouveau code à la même adresse.
    func resendCode() async {
        guard !isLoading, let sentEmail else { return }
        if await requestCode(for: sentEmail) {
            code = ""
            infoMessage = "Nouveau code envoyé à \(sentEmail) 📬"
        }
    }

    /// Revient à la saisie de l'e-mail.
    func changeEmail() {
        guard !isLoading else { return }
        step = .email
        code = ""
        sentEmail = nil
        errorMessage = nil
        infoMessage = nil
    }

    // MARK: - Privé

    private func requestCode(for email: String) async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await auth.sendCode(email: email)
            return true
        } catch {
            show(error)
            return false
        }
    }

    private func show(_ error: Error) {
        infoMessage = nil
        if let input = error as? LoginInputError {
            errorMessage = input.message
        } else if let authError = error as? AuthServiceError {
            errorMessage = authError.message
        } else {
            errorMessage = AuthServiceError.unknown.message
        }
    }
}
