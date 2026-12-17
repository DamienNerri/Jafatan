import Foundation
import JafatanCore
import Supabase

/// Bilan hebdomadaire via Supabase, avec la session de l'utilisateur (clé anon + RLS). Aucune clé
/// service dans l'app : l'écriture du bilan est faite par la fonction serveur `weekly-review`.
final class SupabaseWeeklyReviewService: WeeklyReviewService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    /// Corps envoyé à la fonction : le jour local seulement, aucun nom ni e-mail.
    private struct ReviewBody: Encodable {
        let today: String
    }

    /// Réponse d'erreur de la fonction : `{ "code": "…", "error": "…" }`.
    private struct ErrorBody: Decodable {
        let code: String?
    }

    func lastReviewDay() async throws -> PlanDay? {
        do {
            let rows: [WeeklyReviewRow] = try await client
                .from("weekly_reviews")
                .select("reviewed_on")
                .order("reviewed_on", ascending: false)
                .limit(1)
                .execute()
                .value
            return rows.first?.reviewedOn
        } catch {
            throw error is URLError ? WeeklyReviewError.network : WeeklyReviewError.unknown
        }
    }

    func requestReview(today: PlanDay) async throws -> WeeklyReviewSummary {
        do {
            // Le jeton de la session est joint par le SDK ; la fonction lit les données avec ce jeton.
            let summary: WeeklyReviewSummary = try await client.functions.invoke(
                "weekly-review",
                options: FunctionInvokeOptions(body: ReviewBody(today: today.description))
            )
            return summary
        } catch FunctionsError.httpError(_, let data) {
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.code
            throw WeeklyReviewError.fromServerCode(code)
        } catch {
            throw error is URLError ? WeeklyReviewError.network : WeeklyReviewError.unknown
        }
    }
}
