import Foundation

/// Utilisateur connecté. Seul l'identifiant est gardé : l'e-mail ne circule pas dans l'app.
struct AuthUser: Equatable, Sendable {
    let id: UUID
}

/// Erreurs d'authentification, indépendantes du SDK utilisé.
enum AuthServiceError: Error, Equatable {
    case invalidCode
    case network
    case rateLimited
    case deleteFailed
    case unknown

    /// Message affiché à l'utilisateur (français, tutoiement).
    var message: String {
        switch self {
        case .invalidCode:
            return "Ce code n'est pas bon ou a expiré. Vérifie-le ou demande-en un nouveau."
        case .network:
            return "Pas de connexion internet. Vérifie ton réseau et réessaie."
        case .rateLimited:
            return "Trop de demandes d'un coup. Patiente quelques minutes avant de redemander un code."
        case .deleteFailed:
            return "La suppression n'a pas abouti. Tes données sont intactes : réessaie dans un instant."
        case .unknown:
            return "Oups, quelque chose s'est mal passé. Réessaie dans un instant."
        }
    }
}

/// Connexion par e-mail avec un code à usage unique. L'implémentation réelle utilise Supabase Auth ;
/// les tests utilisent un faux.
protocol AuthService: AnyObject {
    /// Session enregistrée (Keychain), restaurée au lancement. `nil` si personne n'est connecté.
    func currentUser() async -> AuthUser?
    /// Envoie un code à 6 chiffres à l'adresse indiquée (crée le compte au besoin).
    func sendCode(email: String) async throws
    /// Vérifie le code reçu et ouvre la session.
    func verify(email: String, code: String) async throws -> AuthUser
    /// Ferme la session.
    func signOut() async throws
    /// E-mail du compte connecté, pour l'affichage dans les Réglages seulement (jamais stocké ni envoyé).
    func currentEmail() async -> String?
    /// Supprime le compte et toutes ses données sur le serveur (fonction `delete-account`),
    /// puis ferme la session locale. Lève une erreur si le serveur n'a pas confirmé la suppression.
    func deleteAccount() async throws
}
