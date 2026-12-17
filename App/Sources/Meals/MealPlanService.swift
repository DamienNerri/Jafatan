import Foundation
import JafatanCore

/// Accès aux plans de repas sur le serveur. L'implémentation réelle utilise la session de
/// l'utilisateur (clé anon + RLS) ; les tests utilisent un faux.
protocol MealPlanService: AnyObject {
    /// Demande à la fonction serveur `generate-meal-plan` un plan de `days` jours à partir de `start`.
    /// Seuls `start_date` et `days` sont envoyés (aucun nom ni e-mail).
    func generate(start: PlanDay, days: Int) async throws
    /// Demande à la fonction serveur `replace-meal` une autre recette pour le repas `mealId`.
    /// Seul `meal_id` est envoyé (aucun nom ni e-mail) ; le serveur contrôle tout en code.
    func replace(mealId: Int) async throws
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
    case mealNotFound
    case mealNotReplaceable
    case replacementInvalid
    case favoriteNotFound
    case favoriteNotAllowed
    case favoriteDoesNotFit
    case mealNotLoggable
    case logInvalid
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
        case .mealNotFound:
            return "Ce repas n'existe plus. Tire vers le bas pour actualiser ton plan."
        case .mealNotReplaceable:
            return "Ce repas a déjà été remplacé ou mangé. Tire vers le bas pour actualiser ton plan."
        case .replacementInvalid:
            return "On n'a pas trouvé d'autre recette qui respecte toutes tes règles. Réessaie dans un instant."
        case .favoriteNotFound:
            return "Cette recette n'est plus dans tes favoris. Tire vers le bas pour actualiser ta liste."
        case .favoriteNotAllowed:
            return "Cette recette ne colle plus à tes préférences (allergies, aliments refusés ou temps de cuisine). Choisis-en une autre !"
        case .favoriteDoesNotFit:
            return "Cette recette ne rentre pas dans les calories de ce repas, même en ajustant les portions. Essaie un autre favori !"
        case .mealNotLoggable:
            return "Ce repas est déjà noté ou remplacé. Tire vers le bas pour actualiser ton plan."
        case .logInvalid:
            return "On n'a pas pu enregistrer ce repas. Vérifie la quantité et réessaie."
        case .unknown:
            return "Oups, ça n'a pas marché. Réessaie plus tard."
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
        case "meal_not_found": return .mealNotFound
        case "meal_not_replaceable": return .mealNotReplaceable
        case "replacement_invalid", "meal_values_unknown": return .replacementInvalid
        case "favorite_not_found": return .favoriteNotFound
        case "favorite_not_allowed": return .favoriteNotAllowed
        case "favorite_does_not_fit": return .favoriteDoesNotFit
        default: return .unknown
        }
    }
}
