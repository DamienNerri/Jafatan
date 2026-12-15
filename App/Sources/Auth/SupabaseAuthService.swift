import Foundation
import Supabase

/// Connexion par code à usage unique avec Supabase Auth.
/// Pas de lien magique (pas de `redirectTo`, donc pas de lien profond) ; la session est
/// enregistrée dans le Keychain par le stockage par défaut du SDK.
final class SupabaseAuthService: AuthService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'accès aux données (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    func currentUser() async -> AuthUser? {
        do {
            // Rafraîchit la session si elle a expiré.
            let session = try await client.auth.session
            return AuthUser(id: session.user.id)
        } catch {
            // Hors ligne : on garde la session locale pour ne pas déconnecter sans raison.
            if Self.isNetworkError(error), let session = client.auth.currentSession {
                return AuthUser(id: session.user.id)
            }
            return nil
        }
    }

    func sendCode(email: String) async throws {
        do {
            try await client.auth.signInWithOTP(email: email, shouldCreateUser: true)
        } catch {
            throw Self.map(error, verifying: false)
        }
    }

    func verify(email: String, code: String) async throws -> AuthUser {
        do {
            let response = try await client.auth.verifyOTP(email: email, token: code, type: .email)
            return AuthUser(id: response.user.id)
        } catch {
            throw Self.map(error, verifying: true)
        }
    }

    func signOut() async throws {
        do {
            try await client.auth.signOut()
        } catch {
            throw Self.map(error, verifying: false)
        }
    }

    func currentEmail() async -> String? {
        client.auth.currentSession?.user.email
    }

    func deleteAccount() async throws {
        do {
            // Le jeton de la session est joint par le SDK ; le serveur ne supprime que son titulaire.
            // Sans méthode précisée, le SDK envoie un POST.
            try await client.functions.invoke("delete-account")
        } catch {
            throw Self.isNetworkError(error) ? AuthServiceError.network : AuthServiceError.deleteFailed
        }
        // Le compte n'existe plus : on ferme seulement la session locale (Keychain).
        try? await client.auth.signOut(scope: .local)
    }

    // MARK: - Erreurs

    private static func isNetworkError(_ error: Error) -> Bool {
        error is URLError
    }

    private static func map(_ error: Error, verifying: Bool) -> AuthServiceError {
        if isNetworkError(error) { return .network }
        if let authError = error as? AuthError {
            let code = authError.errorCode.rawValue
            if code.hasPrefix("over_") && code.hasSuffix("rate_limit") {
                return .rateLimited
            }
            if verifying {
                // Code faux ou expiré : Supabase renvoie « otp_expired » dans les deux cas.
                return .invalidCode
            }
        }
        return .unknown
    }
}
