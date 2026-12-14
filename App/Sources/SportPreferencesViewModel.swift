import Foundation
import JafatanCore

/// État du formulaire des préférences sport (questionnaire et écran d'édition).
/// La validation s'appuie sur les bornes de `SportPreferences` (JafatanCore).
@MainActor
final class SportPreferencesViewModel: ObservableObject {
    @Published var level: SportLevel = .beginner
    /// Valeurs par défaut à la première saisie : 3 séances de 45 min, au poids du corps.
    @Published var sessionsPerWeek = 3
    @Published var sessionMinutes = 45
    @Published var equipment: Set<Equipment> = [.bodyweight]
    @Published private(set) var dislikedExercises: [String] = []
    /// Saisie en cours dans le champ « exercice détesté ».
    @Published var newDislikedExercise = ""
    @Published private(set) var dislikedExerciseError: String?
    @Published private(set) var fixedActivities: [FixedActivity] = []
    /// Activité fixe en cours de saisie.
    @Published var newActivityWeekday: Weekday = .monday
    @Published var newActivityName = ""
    @Published var newActivityMinutes = 60
    @Published private(set) var fixedActivityError: String?
    @Published var injuries = ""
    /// Erreur de l'enregistrement.
    @Published private(set) var errorMessage: String?

    /// Enregistre les préférences (sur l'iPhone ; la synchro existante les envoie ensuite).
    private let save: (SportPreferences) throws -> Void

    init(existing: SportPreferences? = nil, save: @escaping (SportPreferences) throws -> Void = { _ in }) {
        self.save = save
        if let existing {
            level = existing.level
            sessionsPerWeek = existing.sessionsPerWeek
            sessionMinutes = existing.sessionMinutes
            equipment = Set(existing.equipment)
            dislikedExercises = existing.dislikedExercises
            fixedActivities = existing.fixedActivities
            injuries = existing.injuries
        }
    }

    // MARK: - Saisie

    func toggle(_ item: Equipment) {
        if equipment.contains(item) {
            equipment.remove(item)
        } else {
            equipment.insert(item)
        }
    }

    /// Ajoute l'exercice saisi. Vide : ignoré ; déjà présent : champ simplement vidé.
    func addDislikedExercise() {
        let candidate = newDislikedExercise.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        guard candidate.count <= SportPreferences.maxDislikedExerciseLength else {
            dislikedExerciseError = Self.message(for: .dislikedExerciseTooLong)
            return
        }
        let merged = SportPreferences.normalizedExercises(dislikedExercises + [candidate])
        guard merged.count <= SportPreferences.maxDislikedExercises else {
            dislikedExerciseError = Self.message(for: .tooManyDislikedExercises)
            return
        }
        dislikedExercises = merged
        newDislikedExercise = ""
        dislikedExerciseError = nil
    }

    func removeDislikedExercise(_ exercise: String) {
        dislikedExercises.removeAll { $0 == exercise }
        dislikedExerciseError = nil
    }

    /// Ajoute l'activité fixe saisie, si elle est valide et ne fait pas dépasser 24 h à ce jour.
    func addFixedActivity() {
        let activity: FixedActivity
        do {
            activity = try FixedActivity(weekday: newActivityWeekday, name: newActivityName, minutes: newActivityMinutes)
        } catch let error as SportPreferencesError {
            fixedActivityError = Self.message(for: error)
            return
        } catch {
            fixedActivityError = Self.genericError
            return
        }
        let merged = fixedActivities + [activity]
        guard merged.count <= SportPreferences.maxFixedActivities else {
            fixedActivityError = Self.message(for: .tooManyFixedActivities)
            return
        }
        if let day = SportPreferences.firstOverbookedDay(merged) {
            fixedActivityError = Self.message(for: .fixedActivitiesExceedDay(day))
            return
        }
        fixedActivities = merged
        newActivityName = ""
        fixedActivityError = nil
    }

    func removeFixedActivity(at index: Int) {
        guard fixedActivities.indices.contains(index) else { return }
        fixedActivities.remove(at: index)
        fixedActivityError = nil
    }

    // MARK: - Validation

    /// Préférences complètes, ou `nil` si une valeur sort des bornes.
    var preferences: SportPreferences? { try? build() }

    /// Erreur de validation courante, ou `nil`.
    var validationError: SportPreferencesError? {
        do {
            _ = try build()
            return nil
        } catch let error as SportPreferencesError {
            return error
        } catch {
            return nil
        }
    }

    /// Message pour l'écran « niveau, séances, durée » du questionnaire.
    var levelStepError: String? {
        switch validationError {
        case .sessionsPerWeekOutOfRange?, .sessionMinutesOutOfRange?:
            return validationError.map(Self.message(for:))
        default:
            return nil
        }
    }

    /// Message pour l'écran « équipement, exercices, activités fixes, douleurs » du questionnaire.
    var weekStepError: String? {
        switch validationError {
        case nil, .sessionsPerWeekOutOfRange?, .sessionMinutesOutOfRange?:
            return nil
        case let error?:
            return Self.message(for: error)
        }
    }

    static let genericError = "Oups, une valeur n'est pas valide. Vérifie tes réponses."

    /// Message clair, en tutoiement, pour chaque erreur.
    static func message(for error: SportPreferencesError) -> String {
        switch error {
        case .sessionsPerWeekOutOfRange:
            let range = SportPreferences.sessionsPerWeekRange
            return "Choisis entre \(range.lowerBound) et \(range.upperBound) séances par semaine."
        case .sessionMinutesOutOfRange:
            let range = SportPreferences.sessionMinutesRange
            return "Une séance dure entre \(range.lowerBound) et \(range.upperBound) minutes."
        case .noEquipment:
            return "Choisis au moins un équipement : le poids du corps, ça compte !"
        case .dislikedExerciseTooLong:
            return "Un exercice tient en \(SportPreferences.maxDislikedExerciseLength) caractères maximum."
        case .tooManyDislikedExercises:
            return "Tu peux écarter jusqu'à \(SportPreferences.maxDislikedExercises) exercices : garde l'essentiel !"
        case .fixedActivityNameEmpty:
            return "Donne un nom à ton activité, par exemple « Piscine »."
        case .fixedActivityNameTooLong:
            return "Le nom d'une activité tient en \(FixedActivity.maxNameLength) caractères maximum."
        case .fixedActivityMinutesOutOfRange:
            let range = FixedActivity.minutesRange
            return "Une activité fixe dure entre \(range.lowerBound) et \(range.upperBound) minutes."
        case .tooManyFixedActivities:
            return "Tu peux caler jusqu'à \(SportPreferences.maxFixedActivities) activités fixes par semaine."
        case let .fixedActivitiesExceedDay(day):
            return "\(day.label) dépasse 24 h d'activités fixes : réduis une durée."
        case .injuriesTooLong:
            return "Résume tes douleurs en \(SportPreferences.maxInjuriesLength) caractères maximum."
        }
    }

    // MARK: - Enregistrement

    /// Enregistre les préférences. Renvoie les préférences enregistrées, ou `nil` (message dans `errorMessage`).
    @discardableResult
    func submit() -> SportPreferences? {
        let preferences: SportPreferences
        do {
            preferences = try build()
        } catch let error as SportPreferencesError {
            errorMessage = Self.message(for: error)
            return nil
        } catch {
            errorMessage = Self.genericError
            return nil
        }
        do {
            try save(preferences)
            errorMessage = nil
            return preferences
        } catch {
            errorMessage = "Oups, impossible d'enregistrer tes préférences. Réessaie !"
            return nil
        }
    }

    private func build() throws -> SportPreferences {
        try SportPreferences(
            level: level,
            sessionsPerWeek: sessionsPerWeek,
            sessionMinutes: sessionMinutes,
            equipment: Array(equipment),
            dislikedExercises: dislikedExercises,
            fixedActivities: fixedActivities,
            injuries: injuries
        )
    }
}
