import Foundation

/// Un jour calendaire d'un plan de repas (colonne Postgres `date`, sans heure ni fuseau).
/// Encodé en JSON sous la forme `"yyyy-MM-dd"`. Les calculs se font en UTC sur des jours,
/// jamais sur des instants : le résultat ne dépend pas du fuseau de l'appareil.
public struct PlanDay: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Renvoie `nil` si la date n'existe pas (30 février, mois 13…).
    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = PlanDay.calendar.date(from: components) else { return nil }
        let check = PlanDay.calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Le jour calendaire d'un instant, vu dans un fuseau donné (par défaut celui de l'appareil).
    public init(_ date: Date, in timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = components.year ?? 1970
        self.month = components.month ?? 1
        self.day = components.day ?? 1
    }

    /// Lit une date au format `"yyyy-MM-dd"`. Renvoie `nil` si le texte est invalide.
    public init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// Le jour décalé de `days` jours (négatif pour reculer).
    public func adding(days: Int) -> PlanDay {
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = PlanDay.calendar.date(from: components),
              let shifted = PlanDay.calendar.date(byAdding: .day, value: days, to: date)
        else { return self }
        let result = PlanDay.calendar.dateComponents([.year, .month, .day], from: shifted)
        return PlanDay(year: result.year ?? year, month: result.month ?? month, day: result.day ?? day) ?? self
    }

    public var description: String {
        let y = String(year)
        let m = month < 10 ? "0\(month)" : String(month)
        let d = day < 10 ? "0\(day)" : String(day)
        return String(repeating: "0", count: max(0, 4 - y.count)) + y + "-" + m + "-" + d
    }

    public static func < (lhs: PlanDay, rhs: PlanDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = PlanDay(string: text) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Date invalide : « \(text) » (format attendu yyyy-MM-dd).")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Type de repas. Les rawValue sont celles de la colonne `meals.meal_type`.
public enum MealType: String, Codable, CaseIterable, Sendable {
    case breakfast
    case lunch
    case dinner
    case snack

    /// Libellé affiché dans l'app.
    public var label: String {
        switch self {
        case .breakfast: return "Petit-déjeuner"
        case .lunch: return "Déjeuner"
        case .dinner: return "Dîner"
        case .snack: return "Collation"
        }
    }
}

/// Statut d'un repas prévu. Les rawValue sont celles de la colonne `meals.status`.
public enum MealStatus: String, Codable, CaseIterable, Sendable {
    /// Prévu, pas encore mangé.
    case planned
    /// Déjà mangé.
    case eaten
    /// Remplacé par autre chose.
    case replaced
}

/// Un repas d'un plan (table `meals`).
public struct PlannedMeal: Codable, Equatable, Sendable {
    public let date: PlanDay
    public let mealType: MealType
    public let recipeId: Int
    /// Nombre de portions de la recette prévues pour ce repas.
    public let servings: Double
    public let status: MealStatus

    public init(date: PlanDay, mealType: MealType, recipeId: Int, servings: Double, status: MealStatus = .planned) {
        self.date = date
        self.mealType = mealType
        self.recipeId = recipeId
        self.servings = servings
        self.status = status
    }

    enum CodingKeys: String, CodingKey {
        case date
        case mealType = "meal_type"
        case recipeId = "recipe_id"
        case servings
        case status
    }
}
