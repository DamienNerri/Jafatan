import Foundation
import JafatanCore

/// Accès aux recettes favorites sur le serveur. L'implémentation réelle utilise la session de
/// l'utilisateur (clé anon + RLS : chacun ne voit que ses favoris) ; les tests utilisent un faux.
/// Les erreurs remontées sont des `MealPlanServiceError` (messages en français).
protocol FavoritesService: AnyObject {
    /// Les recettes favorites (la plus récente d'abord), avec les aliments de leurs ingrédients.
    func list() async throws -> FavoriteRecipes
    /// Ajoute la recette `recipeId` aux favoris (sans effet si elle y est déjà).
    func add(recipeId: Int) async throws
    /// Retire la recette `recipeId` des favoris. La recette elle-même n'est pas supprimée.
    func remove(recipeId: Int) async throws
    /// Demande à la fonction serveur `place-favorite` de placer la recette favorite sur le repas
    /// prévu `mealId`. Seuls les deux identifiants sont envoyés (aucun nom ni e-mail) ; le serveur
    /// revérifie les préférences et calcule les portions en code. Aucun appel à l'IA.
    func place(recipeId: Int, mealId: Int) async throws
}
