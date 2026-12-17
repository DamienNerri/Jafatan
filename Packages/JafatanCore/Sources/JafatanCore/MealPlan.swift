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
        // Le calendrier grégorien renvoie toujours l'année, le mois et le jour demandés : un manque
        // serait un bug de Foundation. Mieux vaut s'arrêter que d'afficher (ou d'enregistrer) une
        // date fausse comme le 1er janvier 1970.
        guard let year = components.year, let month = components.month, let day = components.day else {
            preconditionFailure("Calendrier grégorien sans année, mois ou jour pour \(date)")
        }
        self.year = year
        self.month = month
        self.day = day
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
    /// Sauté (JAF-23) : ne compte pas dans le total du jour.
    case skipped
}

/// Un repas d'un plan (table `meals`).
public struct PlannedMeal: Codable, Equatable, Sendable {
    /// Identifiant de la ligne `meals` (nécessaire pour la remplacer). Facultatif : un plan mis en
    /// cache avant JAF-21 n'en a pas et se décode toujours.
    public let id: Int?
    public let date: PlanDay
    public let mealType: MealType
    public let recipeId: Int
    /// Nombre de portions de la recette prévues pour ce repas.
    public let servings: Double
    public let status: MealStatus
    /// Portions d'origine d'un repas ajusté après un repas noté (JAF-23), `nil` s'il n'a jamais été
    /// ajusté. Base des ± 30 % de `DayAdjustment`.
    public let plannedServings: Double?

    public init(
        id: Int? = nil,
        date: PlanDay,
        mealType: MealType,
        recipeId: Int,
        servings: Double,
        status: MealStatus = .planned,
        plannedServings: Double? = nil
    ) {
        self.id = id
        self.date = date
        self.mealType = mealType
        self.recipeId = recipeId
        self.servings = servings
        self.status = status
        self.plannedServings = plannedServings
    }

    enum CodingKeys: String, CodingKey {
        case id
        case date
        case mealType = "meal_type"
        case recipeId = "recipe_id"
        case servings
        case status
        case plannedServings = "planned_servings"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(Int.self, forKey: .id)
        date = try container.decode(PlanDay.self, forKey: .date)
        mealType = try container.decode(MealType.self, forKey: .mealType)
        recipeId = try container.decode(Int.self, forKey: .recipeId)
        servings = try container.decode(Double.self, forKey: .servings)
        status = try container.decode(MealStatus.self, forKey: .status)
        plannedServings = try container.decodeIfPresent(Double.self, forKey: .plannedServings)
    }

    /// Portions de référence pour l'ajustement : les portions d'origine, sinon les portions actuelles.
    public var baseServings: Double {
        plannedServings ?? servings
    }

    /// `true` si ce repas peut être noté (« Mangé comme prévu », « Autre chose », « Sauté ») :
    /// prévu et identifié.
    public var isLoggable: Bool {
        id != nil && status == .planned
    }

    /// `true` si ce repas peut être remplacé (« Propose-moi autre chose ») : prévu et identifié.
    public var isReplaceable: Bool {
        id != nil && status == .planned
    }
}
