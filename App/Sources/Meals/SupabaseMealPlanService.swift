import Foundation
import JafatanCore
import Supabase

/// Plans de repas via Supabase, avec la session de l'utilisateur (clé anon + RLS : chacun ne lit
/// que ses plans, ses recettes et leurs ingrédients). Aucune clé service.
final class SupabaseMealPlanService: MealPlanService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    /// Corps envoyé à la fonction : la période seulement, aucun nom ni e-mail.
    private struct GenerateBody: Encodable {
        let start_date: String
        let days: Int
    }

    /// Réponse d'erreur de la fonction : `{ "code": "…", "error": "…" }`.
    private struct ErrorBody: Decodable {
        let code: String?
    }

    /// Ligne `meal_plans` avec ses repas.
    private struct PlanRow: Decodable {
        let id: Int
        let start_date: PlanDay
        let days: Int
        let meals: [PlannedMeal]
    }

    private static let planColumns = "id,start_date,days,meals(date,meal_type,recipe_id,servings,status)"
    private static let recipeColumns = "id,title,servings,duration_minutes,steps,recipe_ingredients(food_id,quantity,unit)"
    private static let foodColumns =
        "id,name,aisle,kcal_per_100g,protein_g_per_100g,carbs_g_per_100g,fat_g_per_100g,unit_weight_g,density_g_per_ml"

    func generate(start: PlanDay, days: Int) async throws {
        let body = GenerateBody(start_date: start.description, days: days)
        do {
            // Le jeton de la session est joint par le SDK ; la fonction lit le profil avec ce jeton.
            try await client.functions.invoke("generate-meal-plan", options: FunctionInvokeOptions(body: body))
        } catch FunctionsError.httpError(_, let data) {
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.code
            throw MealPlanServiceError.fromServerCode(code)
        } catch {
            throw Self.isNetworkError(error) ? MealPlanServiceError.network : MealPlanServiceError.unknown
        }
    }

    func latestPlan() async throws -> StoredMealPlan? {
        do {
            let plans: [PlanRow] = try await client
                .from("meal_plans")
                .select(Self.planColumns)
                .order("created_at", ascending: false)
                .limit(1)
                .execute()
                .value
            guard let row = plans.first else { return nil }

            let recipeIds = Array(Set(row.meals.map { $0.recipeId })).sorted()
            var recipes: [Recipe] = []
            if !recipeIds.isEmpty {
                recipes = try await client
                    .from("recipes")
                    .select(Self.recipeColumns)
                    .in("id", values: recipeIds)
                    .execute()
                    .value
            }

            let foodIds = Array(Set(recipes.flatMap { $0.ingredients.map { $0.foodId } })).sorted()
            var foods: [Food] = []
            if !foodIds.isEmpty {
                foods = try await client
                    .from("foods")
                    .select(Self.foodColumns)
                    .in("id", values: foodIds)
                    .execute()
                    .value
            }

            return StoredMealPlan(
                id: row.id,
                startDate: row.start_date,
                days: row.days,
                meals: row.meals,
                recipes: recipes,
                foods: foods
            )
        } catch {
            throw Self.isNetworkError(error) ? MealPlanServiceError.network : MealPlanServiceError.unknown
        }
    }

    private static func isNetworkError(_ error: Error) -> Bool {
        error is URLError
    }
}
