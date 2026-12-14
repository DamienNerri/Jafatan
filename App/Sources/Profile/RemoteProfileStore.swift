import Foundation
import JafatanCore
import Supabase

/// Accès à la table Supabase `profiles`. L'implémentation réelle utilise la session de l'utilisateur
/// (clé anon + RLS) ; les tests utilisent un faux.
protocol RemoteProfileStore: AnyObject {
    /// Ligne du compte, ou `nil` si le profil n'a jamais été envoyé.
    func fetch(userId: UUID) async throws -> ProfileRow?
    /// Crée ou met à jour la ligne et renvoie la version enregistrée par le serveur (avec `updated_at`).
    func upsert(_ row: ProfileRow) async throws -> ProfileRow
}

/// Erreurs propres à l'accès distant.
enum RemoteProfileStoreError: Error, Equatable {
    /// Le serveur n'a renvoyé aucune ligne après l'écriture.
    case emptyResponse
}

/// `profiles` via PostgREST.
///
/// Pas d'upsert PostgREST : le droit `UPDATE` exclut la colonne `id`, donc `ON CONFLICT DO UPDATE`
/// serait refusé. On met à jour les colonnes métier, puis on insère si aucune ligne n'existait.
/// `food_preferences` est envoyée seulement si elle est remplie ; `sport_preferences` ne l'est jamais.
final class SupabaseRemoteProfileStore: RemoteProfileStore {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func fetch(userId: UUID) async throws -> ProfileRow? {
        let rows: [ProfileRow] = try await client
            .from("profiles")
            .select(ProfileRow.selectedColumns)
            .eq("id", value: Self.idValue(userId))
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func upsert(_ row: ProfileRow) async throws -> ProfileRow {
        let updated: [ProfileRow] = try await client
            .from("profiles")
            .update(row.updatePayload)
            .eq("id", value: Self.idValue(row.id))
            .select(ProfileRow.selectedColumns)
            .execute()
            .value
        if let saved = updated.first {
            return saved
        }
        let inserted: [ProfileRow] = try await client
            .from("profiles")
            .insert(row.insertPayload)
            .select(ProfileRow.selectedColumns)
            .execute()
            .value
        guard let saved = inserted.first else { throw RemoteProfileStoreError.emptyResponse }
        return saved
    }

    private static func idValue(_ id: UUID) -> String {
        id.uuidString.lowercased()
    }
}
