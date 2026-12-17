import Foundation
import JafatanCore
import Supabase

/// `weigh_ins` via PostgREST, avec la session de l'utilisateur (clé anon + RLS). Aucune clé service.
///
/// Upsert sur la contrainte unique `(user_id, measured_on)` en n'envoyant que les colonnes métier
/// (`weight_kg`, `measured_on`, `measured_at`) : `user_id` prend `auth.uid()` par défaut et
/// `ON CONFLICT DO UPDATE` ne touche que ces colonnes, couvertes par le droit `UPDATE` (voir JAF-12).
final class SupabaseWeighInService: WeighInService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    private static let columns = "weight_kg,measured_on,measured_at"

    func fetchAll() async throws -> [WeighInRow] {
        do {
            return try await client
                .from("weigh_ins")
                .select(Self.columns)
                .order("measured_on", ascending: true)
                .execute()
                .value
        } catch {
            throw Self.mapped(error)
        }
    }

    func save(_ row: WeighInRow) async throws {
        do {
            try await client
                .from("weigh_ins")
                .upsert(row, onConflict: "user_id,measured_on", returning: .minimal)
                .execute()
        } catch {
            throw Self.mapped(error)
        }
    }

    private static func mapped(_ error: Error) -> MealPlanServiceError {
        error is URLError ? .network : .unknown
    }
}
