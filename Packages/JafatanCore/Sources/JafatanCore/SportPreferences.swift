import Foundation

/// Niveau sportif déclaré.
public enum SportLevel: String, Codable, CaseIterable, Sendable {
    case beginner
    case intermediate
    case advanced
}

/// Lieu et matériel disponibles pour les séances, dans l'ordre d'affichage.
public enum Equipment: String, Codable, CaseIterable, Sendable {
    case fullGym = "full_gym"
    case dumbbells
    case bodyweight
    case resistanceBands = "resistance_bands"
    case kettlebell
    case pullUpBar = "pull_up_bar"
    case bench
}

/// Jour de la semaine, du lundi au dimanche.
public enum Weekday: String, Codable, CaseIterable, Sendable {
    case monday
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday
    case sunday
}

/// Erreurs de validation des préférences sport.
public enum SportPreferencesError: Error, Equatable, Sendable {
    case sessionsPerWeekOutOfRange
    case sessionMinutesOutOfRange
    case noEquipment
    case dislikedExerciseTooLong
    case tooManyDislikedExercises
    case fixedActivityNameEmpty
    case fixedActivityNameTooLong
    case fixedActivityMinutesOutOfRange
    case tooManyFixedActivities
    /// La somme des activités fixes de ce jour dépasse 24 h.
    case fixedActivitiesExceedDay(Weekday)
    case injuriesTooLong
}

/// Activité récurrente déjà calée dans la semaine (ex. piscine le mardi, 60 min).
public struct FixedActivity: Codable, Equatable, Hashable, Sendable {
    public static let maxNameLength = 50
    public static let minutesRange: ClosedRange<Int> = 5...600

    public let weekday: Weekday
    /// Nom de l'activité, sans espaces autour, 1 à 50 caractères.
    public let name: String
    public let minutes: Int

    public init(weekday: Weekday, name: String, minutes: Int) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SportPreferencesError.fixedActivityNameEmpty }
        guard trimmed.count <= Self.maxNameLength else { throw SportPreferencesError.fixedActivityNameTooLong }
        guard Self.minutesRange.contains(minutes) else { throw SportPreferencesError.fixedActivityMinutesOutOfRange }
        self.weekday = weekday
        self.name = trimmed
        self.minutes = minutes
    }

    enum CodingKeys: String, CodingKey {
        case weekday
        case name
        case minutes
    }

    /// Le décodage repasse par la validation.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            weekday: try container.decode(Weekday.self, forKey: .weekday),
            name: try container.decode(String.self, forKey: .name),
            minutes: try container.decode(Int.self, forKey: .minutes)
        )
    }
}

/// Préférences sport, enregistrées dans la colonne `profiles.sport_preferences` (jsonb).
///
/// Ces données seront envoyées à l'IA pour générer le programme : elles ne contiennent ni nom ni e-mail,
/// et les textes libres sont bornés. Les douleurs sont un simple texte transmis au générateur, sans diagnostic.
public struct SportPreferences: Codable, Equatable, Sendable {
    public static let sessionsPerWeekRange: ClosedRange<Int> = 1...7
    public static let sessionMinutesRange: ClosedRange<Int> = 10...180
    public static let maxDislikedExerciseLength = 50
    public static let maxDislikedExercises = 30
    public static let maxFixedActivities = 14
    public static let maxInjuriesLength = 200
    /// Une journée : 24 h.
    public static let maxFixedMinutesPerDay = 1440

    public let level: SportLevel
    public let sessionsPerWeek: Int
    /// Durée disponible par séance, en minutes.
    public let sessionMinutes: Int
    /// Matériel, au moins un, sans doublon, dans l'ordre de `Equipment.allCases`.
    public let equipment: [Equipment]
    /// Exercices détestés, sans doublon (casse et accents ignorés), sans entrée vide, dans l'ordre de saisie.
    public let dislikedExercises: [String]
    /// Activités fixes, dans l'ordre de saisie.
    public let fixedActivities: [FixedActivity]
    /// Douleurs ou blessures à éviter, en texte libre (vide si aucune).
    public let injuries: String

    public init(
        level: SportLevel,
        sessionsPerWeek: Int,
        sessionMinutes: Int,
        equipment: [Equipment],
        dislikedExercises: [String] = [],
        fixedActivities: [FixedActivity] = [],
        injuries: String = ""
    ) throws {
        guard Self.sessionsPerWeekRange.contains(sessionsPerWeek) else {
            throw SportPreferencesError.sessionsPerWeekOutOfRange
        }
        guard Self.sessionMinutesRange.contains(sessionMinutes) else {
            throw SportPreferencesError.sessionMinutesOutOfRange
        }

        let chosen = Set(equipment)
        guard !chosen.isEmpty else { throw SportPreferencesError.noEquipment }

        let exercises = Self.normalizedExercises(dislikedExercises)
        guard exercises.allSatisfy({ $0.count <= Self.maxDislikedExerciseLength }) else {
            throw SportPreferencesError.dislikedExerciseTooLong
        }
        guard exercises.count <= Self.maxDislikedExercises else {
            throw SportPreferencesError.tooManyDislikedExercises
        }

        guard fixedActivities.count <= Self.maxFixedActivities else {
            throw SportPreferencesError.tooManyFixedActivities
        }
        if let day = Self.firstOverbookedDay(fixedActivities) {
            throw SportPreferencesError.fixedActivitiesExceedDay(day)
        }

        let trimmedInjuries = injuries.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedInjuries.count <= Self.maxInjuriesLength else { throw SportPreferencesError.injuriesTooLong }

        self.level = level
        self.sessionsPerWeek = sessionsPerWeek
        self.sessionMinutes = sessionMinutes
        self.equipment = Equipment.allCases.filter { chosen.contains($0) }
        self.dislikedExercises = exercises
        self.fixedActivities = fixedActivities
        self.injuries = trimmedInjuries
    }

    /// Supprime les espaces autour, les entrées vides et les doublons (casse et accents ignorés).
    public static func normalizedExercises(_ exercises: [String]) -> [String] {
        FoodPreferences.normalizedFoods(exercises)
    }

    /// Durée totale des activités fixes de chaque jour, en minutes.
    public static func fixedMinutesByDay(_ activities: [FixedActivity]) -> [Weekday: Int] {
        activities.reduce(into: [:]) { totals, activity in
            totals[activity.weekday, default: 0] += activity.minutes
        }
    }

    /// Premier jour (du lundi au dimanche) dont les activités fixes dépassent 24 h, ou `nil`.
    public static func firstOverbookedDay(_ activities: [FixedActivity]) -> Weekday? {
        let totals = fixedMinutesByDay(activities)
        return Weekday.allCases.first { (totals[$0] ?? 0) > maxFixedMinutesPerDay }
    }

    /// Clés JSON stables, lues aussi par les fonctions serveur.
    enum CodingKeys: String, CodingKey, CaseIterable {
        case level
        case sessionsPerWeek = "sessions_per_week"
        case sessionMinutes = "session_minutes"
        case equipment
        case dislikedExercises = "disliked_exercises"
        case fixedActivities = "fixed_activities"
        case injuries
    }

    /// Le décodage repasse par la validation : un JSON modifié ne contourne pas les bornes.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            level: try container.decode(SportLevel.self, forKey: .level),
            sessionsPerWeek: try container.decode(Int.self, forKey: .sessionsPerWeek),
            sessionMinutes: try container.decode(Int.self, forKey: .sessionMinutes),
            equipment: try container.decode([Equipment].self, forKey: .equipment),
            dislikedExercises: try container.decodeIfPresent([String].self, forKey: .dislikedExercises) ?? [],
            fixedActivities: try container.decodeIfPresent([FixedActivity].self, forKey: .fixedActivities) ?? [],
            injuries: try container.decodeIfPresent(String.self, forKey: .injuries) ?? ""
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(level, forKey: .level)
        try container.encode(sessionsPerWeek, forKey: .sessionsPerWeek)
        try container.encode(sessionMinutes, forKey: .sessionMinutes)
        try container.encode(equipment, forKey: .equipment)
        try container.encode(dislikedExercises, forKey: .dislikedExercises)
        try container.encode(fixedActivities, forKey: .fixedActivities)
        try container.encode(injuries, forKey: .injuries)
    }
}
