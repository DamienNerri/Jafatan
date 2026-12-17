import Foundation
import JafatanCore
import Supabase

/// `shopping_lists` via PostgREST, avec la session de l'utilisateur (clé anon + RLS). Aucune clé service.
///
/// Pas d'upsert PostgREST : le droit `UPDATE` exclut les colonnes `id` et `user_id`, donc
/// `ON CONFLICT DO UPDATE` serait refusé. On met à jour les colonnes métier, puis on insère si
/// aucune ligne n'existait (même modèle que `SupabaseRemoteProfileStore`).
final class SupabaseShoppingListService: ShoppingListService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    private static let columns = "id,shopping_date,days,items,updated_at"

    /// Colonnes modifiables (droit `UPDATE` de la migration).
    private struct UpdateBody: Encodable {
        let shopping_date: PlanDay
        let days: Int
        let items: [ShoppingLine]
        let updated_at: Date
    }

    /// Réponse minimale d'une écriture : l'identifiant des lignes touchées.
    private struct IdRow: Decodable {
        let id: UUID
    }

    func latest() async throws -> ShoppingListRow? {
        do {
            let rows: [ShoppingListRow] = try await client
                .from("shopping_lists")
                .select(Self.columns)
                .order("updated_at", ascending: false)
                .limit(1)
                .execute()
                .value
            return rows.first
        } catch {
            throw Self.mapped(error)
        }
    }

    func save(_ row: ShoppingListRow) async throws {
        do {
            let body = UpdateBody(shopping_date: row.shoppingDate, days: row.days, items: row.items, updated_at: row.updatedAt)
            let updated: [IdRow] = try await client
                .from("shopping_lists")
                .update(body)
                .eq("id", value: row.id.uuidString.lowercased())
                .select("id")
                .execute()
                .value
            guard updated.isEmpty else { return }
            try await client
                .from("shopping_lists")
                .insert(row, returning: .minimal)
                .execute()
        } catch {
            throw Self.mapped(error)
        }
    }

    private static func mapped(_ error: Error) -> MealPlanServiceError {
        error is URLError ? .network : .unknown
    }
}
