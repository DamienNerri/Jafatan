import Foundation
import JafatanCore

/// Bilan hebdomadaire sur le serveur (JAF-30). L'implémentation réelle appelle la fonction serveur
/// `weekly-review` et lit `weekly_reviews` avec la session de l'utilisateur (RLS) ; les tests
/// utilisent un faux. Les calculs (décision, ajustement, calories) sont faits en code côté serveur,
/// jamais par l'IA ; l'app ne fait qu'afficher le résultat.
protocol WeeklyReviewService: AnyObject {
    /// Jour du dernier bilan enregistré, ou `nil` s'il n'y en a jamais eu.
    func lastReviewDay() async throws -> PlanDay?
    /// Demande le bilan du jour `today` (jour local de l'iPhone). Seule la date est envoyée :
    /// aucun nom ni e-mail.
    func requestReview(today: PlanDay) async throws -> WeeklyReviewSummary
}

/// Erreurs du bilan, avec un message en français (tutoiement, ton motivant).
enum WeeklyReviewError: Error, Equatable {
    case network
    /// Dernier bilan il y a moins de 7 jours.
    case tooSoon
    case profileMissing
    /// Le profil a changé pendant le bilan.
    case profileChanged
    case unknown

    var message: String {
        switch self {
        case .network:
            return "Pas de connexion : ton bilan t'attend dès que le réseau revient."
        case .tooSoon:
            return "Ton dernier bilan date de moins de 7 jours : patiente encore un peu, tu es sur la bonne voie !"
        case .profileMissing:
            return "Complète ton profil pour faire ton bilan."
        case .profileChanged:
            return "Ton profil vient de changer : relance ton bilan."
        case .unknown:
            return "Ton bilan n'a pas pu être calculé. Réessaie dans un moment."
        }
    }

    static func fromServerCode(_ code: String?) -> WeeklyReviewError {
        switch code {
        case "review_too_soon": return .tooSoon
        case "profile_missing", "profile_invalid": return .profileMissing
        case "profile_changed": return .profileChanged
        default: return .unknown
        }
    }
}
