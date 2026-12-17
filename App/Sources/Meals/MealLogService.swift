import Foundation
import JafatanCore

/// Journal alimentaire sur le serveur (JAF-23). L'implémentation réelle utilise la session de
/// l'utilisateur (clé anon + RLS : chacun ne note et n'ajuste que ses repas) ; les tests utilisent
/// un faux. Les erreurs remontées sont des `MealPlanServiceError` (messages en français).
protocol MealLogService: AnyObject {
    /// Aliments de la base Ciqual dont le nom contient `query` (20 au plus). Seul le texte cherché
    /// est envoyé : aucune donnée personnelle.
    func searchFoods(_ query: String) async throws -> [Food]
    /// Note le repas `mealId` et applique les nouvelles portions des repas restants du jour, en une
    /// transaction (fonction SQL `log_meal`). `entry` est `nil` pour un repas sauté. Les valeurs et
    /// les portions sont calculées en code (JafatanCore) ; le serveur revérifie les bornes.
    func log(mealId: Int, outcome: MealOutcome, entry: MealLogEntry?, adjustments: [ServingsAdjustment]) async throws
}
