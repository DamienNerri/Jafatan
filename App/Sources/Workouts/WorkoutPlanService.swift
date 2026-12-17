import Foundation
import JafatanCore

/// Accès aux programmes sportifs sur le serveur (JAF-31). L'implémentation réelle utilise la session
/// de l'utilisateur (clé anon + RLS : chacun ne lit et n'écrit que ses programmes) ; les tests
/// utilisent un faux.
protocol WorkoutPlanService: AnyObject {
    /// Demande à la fonction serveur `generate-workout-plan` le programme de la semaine `weekStart`
    /// (un lundi). Seul `week_start` est envoyé (aucun nom ni e-mail).
    /// - Returns: `true` si le serveur a gardé un jour de repos en réduisant le nombre de séances.
    func generate(weekStart: PlanDay) async throws -> Bool
    /// Le programme de la semaine `weekStart` avec ses séances, exercices et séries faites, ou `nil`.
    func plan(weekStart: PlanDay) async throws -> StoredWorkoutPlan?
    /// Enregistre des séries réalisées (une ligne par exercice et numéro de série : la dernière
    /// saisie remplace la précédente).
    func saveSets(_ sets: [DoneSet]) async throws
    /// Marque la séance terminée (`workouts.status = 'done'`).
    func markDone(workoutId: Int) async throws
}

/// Erreurs remontées à l'écran, avec un message en français.
enum WorkoutPlanServiceError: Error, Equatable {
    case network
    case planExists
    case sportPreferencesMissing
    case noRestDay
    case planInvalid
    case profileMissing
    case aiUnavailable
    case personalData
    case unknown

    var message: String {
        switch self {
        case .network:
            return "Pas de connexion. Vérifie ton réseau et réessaie."
        case .planExists:
            return "Tu as déjà un programme pour cette semaine."
        case .sportPreferencesMissing:
            return "Avant ton programme, parle-nous de ton sport : niveau, matériel, activités fixes."
        case .noRestDay:
            return "Tes activités fixes occupent les 7 jours : garde au moins un jour de repos pour récupérer."
        case .planInvalid:
            return "On n'a pas réussi à composer un programme qui respecte toutes tes contraintes. Réessaie dans un instant."
        case .profileMissing:
            return "Complète ton profil pour générer ton programme."
        case .aiUnavailable:
            return "Le coach fait une pause. Réessaie dans quelques minutes, on y est presque !"
        case .personalData:
            return "Tes préférences sport contiennent une adresse e-mail : retire-la pour générer ton programme."
        case .unknown:
            return "Oups, ça n'a pas marché. Réessaie plus tard."
        }
    }

    /// Erreur correspondant au champ `code` des réponses d'erreur de `generate-workout-plan`.
    static func fromServerCode(_ code: String?) -> WorkoutPlanServiceError {
        switch code {
        case "plan_exists": return .planExists
        case "sport_preferences_missing": return .sportPreferencesMissing
        case "no_rest_day": return .noRestDay
        case "plan_invalid": return .planInvalid
        case "profile_missing", "profile_invalid": return .profileMissing
        case "ai_unavailable": return .aiUnavailable
        case "personal_data": return .personalData
        default: return .unknown
        }
    }
}
