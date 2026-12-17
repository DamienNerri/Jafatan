import Foundation
import JafatanCore
import Supabase

/// Recettes favorites via Supabase, avec la session de l'utilisateur (clé anon + RLS sur
/// `favorite_recipes`, `recipes` et `recipe_ingredients`). Aucune clé service.
final class SupabaseFavoritesService: FavoritesService {
    private let client: SupabaseClient

    /// Le client est partagé avec l'authentification (voir `SupabaseServices`).
    init(client: SupabaseClient) {
        self.client = client
    }

    /// Ligne `favorite_recipes` avec sa recette (`nil` si elle n'est plus lisible).
    private struct FavoriteRow: Decodable {
        let recipe: Recipe?
    }

    /// Insertion : `user_id` prend la valeur par défaut `auth.uid()` côté serveur.
    private struct FavoriteInsert: Encodable {
        let recipe_id: Int
    }

    /// Corps envoyé à `place-favorite` : les deux identifiants seulement.
    private struct PlaceBody: Encodable {
        let meal_id: Int
        let recipe_id: Int
    }

    /// Réponse d'erreur de la fonction : `{ "code": "…", "error": "…" }`.
    private struct ErrorBody: Decodable {
        let code: String?
    }

    private static let favoriteColumns =
        "created_at,recipe:recipes(id,title,servings,duration_minutes,steps,recipe_ingredients(food_id,quantity,unit))"
    private static let foodColumns =
        "id,name,aisle,kcal_per_100g,protein_g_per_100g,carbs_g_per_100g,fat_g_per_100g,unit_weight_g,density_g_per_ml"

    func list() async throws -> FavoriteRecipes {
        do {
            let rows: [FavoriteRow] = try await client
                .from("favorite_recipes")
                .select(Self.favoriteColumns)
                .order("created_at", ascending: false)
                .execute()
                .value
            let recipes = rows.compactMap(\.recipe)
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
            return FavoriteRecipes(recipes: recipes, foods: foods)
        } catch {
            throw Self.mapped(error)
        }
    }

    func add(recipeId: Int) async throws {
        do {
            try await client
                .from("favorite_recipes")
                .insert(FavoriteInsert(recipe_id: recipeId), returning: .minimal)
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {
            // Déjà en favori : rien à faire.
            return
        } catch {
            throw Self.mapped(error)
        }
    }

    func remove(recipeId: Int) async throws {
        do {
            try await client
                .from("favorite_recipes")
                .delete(returning: .minimal)
                .eq("recipe_id", value: recipeId)
                .execute()
        } catch {
            throw Self.mapped(error)
        }
    }

    func place(recipeId: Int, mealId: Int) async throws {
        do {
            // Le jeton de la session est joint par le SDK ; la fonction lit les données avec ce jeton.
            try await client.functions.invoke(
                "place-favorite",
                options: FunctionInvokeOptions(body: PlaceBody(meal_id: mealId, recipe_id: recipeId))
            )
        } catch FunctionsError.httpError(_, let data) {
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.code
            throw MealPlanServiceError.fromServerCode(code)
        } catch {
            throw Self.mapped(error)
        }
    }

    private static func mapped(_ error: Error) -> MealPlanServiceError {
        error is URLError ? .network : .unknown
    }
}
