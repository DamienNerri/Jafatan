import Foundation
import JafatanCore

/// Erreurs des groupes d'amis, avec un message en français pour l'écran.
enum GroupServiceError: Error, Equatable {
    case network
    /// Code inconnu, expiré ou épuisé : le serveur ne dit pas lequel.
    case invalidCode
    /// Nom ou pseudo refusé par le serveur.
    case invalidInput
    /// Groupe introuvable (ou l'utilisateur n'en fait plus partie).
    case notFound
    case unknown

    var message: String {
        switch self {
        case .network:
            return "Pas de connexion. Vérifie ton réseau et réessaie."
        case .invalidCode:
            return "Code invalide ou expiré. Demande un nouveau code à ton ami."
        case .invalidInput:
            return "Nom ou pseudo invalide. Vérifie ta saisie."
        case .notFound:
            return "Ce groupe n'existe plus ou tu n'en fais plus partie."
        case .unknown:
            return "Oups, quelque chose s'est mal passé. Réessaie dans un instant."
        }
    }
}

/// Groupes d'amis sur le serveur (JAF-29). L'implémentation réelle appelle les fonctions SQL
/// `create_group`, `create_group_invite`, `join_group`, `leave_group` et `group_members_of`
/// avec la session de l'utilisateur ; les tests utilisent un faux. Aucun e-mail n'est envoyé ni
/// reçu : seul le pseudo choisi est visible des autres membres.
protocol GroupService: AnyObject {
    /// Groupes dont l'utilisateur fait partie.
    func myGroups() async throws -> [GroupSummary]
    /// Crée un groupe et y ajoute l'utilisateur. Renvoie l'identifiant du groupe.
    func createGroup(name: String, displayName: String) async throws -> Int64
    /// Rejoint un groupe avec un code d'invitation. Renvoie l'identifiant du groupe.
    func joinGroup(code: String, displayName: String) async throws -> Int64
    /// Crée un code d'invitation (8 caractères, 5 usages, 7 jours).
    func createInvite(groupId: Int64) async throws -> String
    /// Membres du groupe : pseudo et réglages de partage.
    func members(groupId: Int64) async throws -> [GroupMember]
    /// Quitte le groupe.
    func leaveGroup(groupId: Int64) async throws
    /// Réglages de partage de l'utilisateur (rien de partagé sans ligne en base).
    func sharingSettings() async throws -> SharingSettings
    /// Enregistre les réglages de partage de l'utilisateur.
    func saveSharingSettings(_ settings: SharingSettings) async throws
}
