import Foundation
import JafatanCore

/// Pesées sur le serveur (table `weigh_ins`, JAF-18). L'implémentation réelle utilise la session de
/// l'utilisateur (clé anon + RLS : chacun ne voit que ses pesées) ; les tests utilisent un faux.
/// Les erreurs remontées sont des `MealPlanServiceError` (messages en français).
protocol WeighInService: AnyObject {
    /// Toutes les pesées de l'utilisateur, triées par jour croissant.
    func fetchAll() async throws -> [WeighInRow]
    /// Enregistre la pesée du jour : la dernière remplace la précédente du même jour. Aucun nom ni
    /// e-mail, aucun appel à l'IA.
    func save(_ row: WeighInRow) async throws
}
