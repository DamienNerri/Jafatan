import Foundation
import JafatanCore

/// Listes de courses sur le serveur (table `shopping_lists`, JAF-27). L'implémentation réelle utilise
/// la session de l'utilisateur (clé anon + RLS : chacun ne voit que ses listes) ; les tests utilisent
/// un faux. Les erreurs remontées sont des `MealPlanServiceError` (messages en français).
protocol ShoppingListService: AnyObject {
    /// La dernière liste modifiée de l'utilisateur, ou `nil` s'il n'en a pas.
    func latest() async throws -> ShoppingListRow?
    /// Crée ou met à jour la liste (même identifiant). Aucun nom ni e-mail n'est envoyé, aucun appel
    /// à l'IA : les quantités sont celles calculées par JafatanCore.
    func save(_ row: ShoppingListRow) async throws
}
