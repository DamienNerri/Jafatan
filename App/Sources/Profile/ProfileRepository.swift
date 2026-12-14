import Foundation
import JafatanCore

/// Orchestre le profil : cache local (hors ligne) et table Supabase `profiles`.
///
/// - Enregistrement : d'abord sur l'iPhone (en attente d'envoi), puis envoi au serveur.
/// - Lancement : le cache de ce compte s'affiche tout de suite, puis la version la plus récente gagne.
/// - Sans réseau : le profil local reste affiché et sera envoyé plus tard.
@MainActor
final class ProfileRepository {
    let local: ProfileStore
    /// `nil` quand la configuration Supabase est absente : seul le cache local est utilisé.
    let remote: RemoteProfileStore?
    private let now: () -> Date

    init(local: ProfileStore, remote: RemoteProfileStore?, now: @escaping () -> Date = { Date() }) {
        self.local = local
        self.remote = remote
        self.now = now
    }

    /// Cache local de ce compte, ou `nil` (aucun cache, cache d'un autre compte ou fichier illisible).
    func cachedProfile(for userId: UUID) -> UserProfile? {
        ownCache(for: userId)?.profile
    }

    /// Enregistre le profil sur l'iPhone, marqué « à envoyer ». Ne touche pas au réseau.
    func saveLocally(_ profile: UserProfile, userId: UUID) throws {
        try local.save(CachedProfile(ownerId: userId, profile: profile, updatedAt: now(), pendingUpload: true))
    }

    /// Compare le cache et le serveur, applique la règle de conflit et envoie le local s'il est plus récent.
    /// Renvoie le profil à afficher (`nil` : questionnaire). Sans réseau, renvoie le cache local.
    func sync(userId: UUID) async -> UserProfile? {
        let mine = ownCache(for: userId)
        guard let remote else { return mine?.profile }

        let remoteCached: CachedProfile?
        do {
            // Une ligne invalide côté serveur est traitée comme absente : le local la remplacera.
            remoteCached = try await remote.fetch(userId: userId).flatMap { try? CachedProfile(row: $0) }
        } catch {
            return mine?.profile
        }

        switch ProfileSync.resolve(local: mine, remote: remoteCached, userId: userId) {
        case .none:
            return nil
        case .useRemote:
            guard let remoteCached else { return mine?.profile }
            try? local.save(remoteCached)
            return remoteCached.profile
        case .uploadLocal:
            guard let mine else { return nil }
            return await upload(mine, userId: userId)
        }
    }

    /// Envoie le profil local s'il attend un envoi (retour au premier plan, après un enregistrement).
    /// Renvoie le profil à afficher.
    func flushPending(userId: UUID) async -> UserProfile? {
        guard let mine = ownCache(for: userId) else { return nil }
        guard mine.pendingUpload, remote != nil else { return mine.profile }
        return await upload(mine, userId: userId)
    }

    // MARK: - Privé

    private func ownCache(for userId: UUID) -> CachedProfile? {
        guard let cached = try? local.load(), cached.belongs(to: userId) else { return nil }
        return cached
    }

    /// Envoie `cached`. Succès : le cache prend la version du serveur (arrondis, `updated_at`).
    /// Échec : le cache reste en attente, lié à ce compte.
    private func upload(_ cached: CachedProfile, userId: UUID) async -> UserProfile {
        var pending = cached
        pending.ownerId = userId
        pending.pendingUpload = true
        if pending != cached {
            try? local.save(pending)
        }
        guard let remote else { return pending.profile }

        let row = ProfileRow(profile: pending.profile, userId: userId)
        guard let savedRow = try? await remote.upsert(row),
              let saved = try? CachedProfile(row: savedRow) else {
            return pending.profile
        }
        // Le profil a pu être modifié pendant l'envoi : on n'écrase pas une modification plus récente.
        guard (try? local.load()) == pending else {
            return ownCache(for: userId)?.profile ?? saved.profile
        }
        try? local.save(saved)
        return saved.profile
    }
}
