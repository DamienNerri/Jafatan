import Foundation
import JafatanCore
import Supabase

/// Journal alimentaire via Supabase, avec la session de l'utilisateur (clé anon + RLS sur `foods`,
/// `meals` et `meal_logs`). Aucune clé service, aucun appel à l'IA.
final class SupabaseMealLogService: MealLogService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    /// Paramètres de la fonction SQL `log_meal`. Tous sont envoyés, `null` compris : PostgREST
    /// choisit la fonction d'après les noms des paramètres.
    private struct LogParams: Encodable {
        let mealId: Int
        let outcome: MealOutcome
        let entry: MealLogEntry?
        let adjustments: [ServingsAdjustment]

        enum CodingKeys: String, CodingKey {
            case mealId = "p_meal_id"
            case outcome = "p_outcome"
            case entry = "p_log"
            case adjustments = "p_adjustments"
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(mealId, forKey: .mealId)
            try container.encode(outcome, forKey: .outcome)
            if let entry {
                try container.encode(entry, forKey: .entry)
            } else {
                try container.encodeNil(forKey: .entry)
            }
            try container.encode(adjustments, forKey: .adjustments)
        }
    }

    static let searchLimit = 20
    private static let foodColumns =
        "id,name,aisle,kcal_per_100g,protein_g_per_100g,carbs_g_per_100g,fat_g_per_100g,unit_weight_g,density_g_per_ml"

    func searchFoods(_ query: String) async throws -> [Food] {
        let text = Self.searchText(query)
        guard !text.isEmpty else { return [] }
        do {
            return try await client
                .from("foods")
                .select(Self.foodColumns)
                .ilike("name", pattern: "%\(text)%")
                .order("name")
                .limit(Self.searchLimit)
                .execute()
                .value
        } catch {
            throw Self.mapped(error)
        }
    }

    func log(mealId: Int, outcome: MealOutcome, entry: MealLogEntry?, adjustments: [ServingsAdjustment]) async throws {
        do {
            try await client
                .rpc("log_meal", params: LogParams(mealId: mealId, outcome: outcome, entry: entry, adjustments: adjustments))
                .execute()
        } catch {
            throw Self.mapped(error)
        }
    }

    /// Texte cherché sans les caractères spéciaux des motifs (`%`, `_`, `*`) ni ceux de la syntaxe
    /// des filtres PostgREST (virgules, parenthèses, barre oblique inverse).
    static func searchText(_ query: String) -> String {
        let special: Set<Character> = ["%", "_", "*", ",", "(", ")", "\\", "\""]
        return String(query.filter { !special.contains($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func mapped(_ error: Error) -> MealPlanServiceError {
        if error is URLError { return .network }
        if let error = error as? PostgrestError {
            switch error.code {
            case "P0002": return .mealNotFound
            case "55000": return .mealNotLoggable
            case "22023", "23514": return .logInvalid
            default: return .unknown
            }
        }
        return .unknown
    }
}
