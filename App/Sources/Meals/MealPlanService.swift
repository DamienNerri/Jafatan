import Foundation
import JafatanCore

/// Accès aux plans de repas sur le serveur. L'implémentation réelle utilise la session de
/// l'utilisateur (clé anon + RLS) ; les tests utilisent un faux.
protocol MealPlanService: AnyObject {
    /// Demande à la fonction serveur `generate-meal-plan` un plan de `days` jours à partir de `start`.
    /// Seuls `start_date` et `days` sont envoyés (aucun nom ni e-mail).
    func generate(start: PlanDay, days: Int) async throws
    /// Le dernier plan créé par l'utilisateur, avec ses recettes et ses aliments, ou `nil` s'il n'y en a pas.
    func latestPlan() async throws -> StoredMealPlan?
}

/// Erreurs remontées à l'écran, avec un message en français.
enum MealPlanServiceError: Error, Equatable {
    case network
    case foodPreferencesMissing
    case profileMissing
    case aiUnavailable
    case planInvalid
    case catalogTooSmall
    case personalData
    case unknown

    var message: String {
        switch self {
        case .network:
            return "Pas de connexion. Vérifie ton réseau et réessaie."
        case .foodPreferencesMissing:
            return "Avant tes menus, dis-nous ce que tu manges et surtout tes allergies."
        case .profileMissing:
            return "Complète ton profil pour générer tes menus."
        case .aiUnavailable:
            return "Le service de menus fait une pause. Réessaie dans quelques minutes, on y est presque !"
        case .planInvalid:
            return "On n'a pas réussi à composer un menu qui respecte toutes tes règles. Réessaie dans un instant."
        case .catalogTooSmall:
            return "Avec tes allergies et aliments refusés, il reste trop peu d'aliments pour un menu varié. Revois tes préférences."
        case .personalData:
            return "Tes préférences contiennent une adresse e-mail : retire-la pour générer tes menus."
        case .unknown:
            return "Oups, la génération a échoué. Réessaie plus tard."
        }
    }

    /// Erreur correspondant au champ `code` des réponses d'erreur de la fonction serveur.
    static func fromServerCode(_ code: String?) -> MealPlanServiceError {
        switch code {
        case "food_preferences_missing": return .foodPreferencesMissing
        case "profile_missing", "profile_invalid": return .profileMissing
        case "ai_unavailable": return .aiUnavailable
        case "plan_invalid": return .planInvalid
        case "catalog_too_small": return .catalogTooSmall
        case "personal_data": return .personalData
        default: return .unknown
        }
    }
}
