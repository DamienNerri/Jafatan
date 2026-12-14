import Foundation

/// Profil gardé sur l'iPhone : cache hors ligne de la ligne `profiles`.
public struct CachedProfile: Codable, Equatable, Sendable {
    /// Compte propriétaire ; `nil` pour un ancien fichier enregistré avant la connexion.
    public var ownerId: UUID?
    public var profile: UserProfile
    /// Date de la dernière modification (horloge du serveur une fois synchronisé).
    public var updatedAt: Date
    /// `true` tant que la dernière modification n'a pas été envoyée au serveur.
    public var pendingUpload: Bool

    public init(ownerId: UUID?, profile: UserProfile, updatedAt: Date, pendingUpload: Bool) {
        self.ownerId = ownerId
        self.profile = profile
        self.updatedAt = updatedAt
        self.pendingUpload = pendingUpload
    }

    /// Version synchronisée d'une ligne du serveur. Lève une erreur si la ligne est invalide.
    public init(row: ProfileRow) throws {
        self.init(
            ownerId: row.id,
            profile: try row.toUserProfile(),
            updatedAt: row.updatedAt ?? .distantPast,
            pendingUpload: false
        )
    }

    /// Ce cache peut-il être montré à ce compte ? Un ancien fichier sans propriétaire est adopté.
    public func belongs(to userId: UUID) -> Bool {
        ownerId == nil || ownerId == userId
    }
}

/// Décision de synchronisation entre le cache local et la ligne du serveur.
public enum ProfileSyncDecision: Equatable, Sendable {
    /// Le local est plus récent (ou le serveur est vide) : on le garde et on l'envoie.
    case uploadLocal
    /// Le serveur est plus récent (ou égal) : il remplace le cache local.
    case useRemote
    /// Aucun profil : questionnaire.
    case none
}

/// Règle de conflit : la version la plus récente (`updatedAt`) gagne ; à égalité, le serveur gagne.
/// Un cache appartenant à un autre compte est ignoré.
public enum ProfileSync {
    public static func resolve(local: CachedProfile?, remote: CachedProfile?, userId: UUID) -> ProfileSyncDecision {
        let mine = local.flatMap { $0.belongs(to: userId) ? $0 : nil }
        switch (mine, remote) {
        case (nil, nil):
            return .none
        case (.some, nil):
            return .uploadLocal
        case (nil, .some):
            return .useRemote
        case let (.some(local), .some(remote)):
            return local.updatedAt > remote.updatedAt ? .uploadLocal : .useRemote
        }
    }
}
