import Foundation

/// Régime alimentaire suivi.
public enum Diet: String, Codable, CaseIterable, Sendable {
    case omnivore
    case vegetarian
    case vegan
    case pescatarian
}

/// Les 14 allergènes à déclaration obligatoire (règlement UE n° 1169/2011, annexe II), dans l'ordre officiel.
public enum Allergen: String, Codable, CaseIterable, Sendable {
    case gluten
    case crustaceans
    case eggs
    case fish
    case peanuts
    case soy
    case milk
    case nuts
    case celery
    case mustard
    case sesame
    case sulphites
    case lupin
    case molluscs
}

/// Budget courses.
public enum Budget: String, Codable, CaseIterable, Sendable {
    case tight
    case normal
    case generous
}

/// Erreurs de validation des préférences alimentaires.
public enum FoodPreferencesError: Error, Equatable, Sendable {
    case mealsPerDayOutOfRange
    case cookingTimeOutOfRange
    case otherIntolerancesTooLong
    case refusedFoodTooLong
    case tooManyRefusedFoods
}

/// Préférences alimentaires, enregistrées dans la colonne `profiles.food_preferences` (jsonb).
///
/// Ces données seront envoyées à l'IA pour générer les menus : elles ne contiennent ni nom ni e-mail,
/// et les textes libres sont bornés.
public struct FoodPreferences: Codable, Equatable, Sendable {
    public static let mealsPerDayRange: ClosedRange<Int> = 3...5
    public static let cookingMinutesRange: ClosedRange<Int> = 1...240
    public static let maxOtherIntolerancesLength = 200
    public static let maxRefusedFoodLength = 50
    public static let maxRefusedFoods = 30

    public let diet: Diet
    /// Aliments refusés, sans doublon (casse ignorée), sans entrée vide, dans l'ordre de saisie.
    public let refusedFoods: [String]
    /// Allergènes, sans doublon, dans l'ordre réglementaire.
    public let allergens: [Allergen]
    /// Autres allergies ou intolérances en texte libre (vide si aucune).
    public let otherIntolerances: String
    public let maxCookingMinutes: Int
    public let budget: Budget
    public let batchCooking: Bool
    public let mealsPerDay: Int

    public init(
        diet: Diet,
        refusedFoods: [String] = [],
        allergens: [Allergen] = [],
        otherIntolerances: String = "",
        maxCookingMinutes: Int,
        budget: Budget,
        batchCooking: Bool,
        mealsPerDay: Int
    ) throws {
        guard Self.mealsPerDayRange.contains(mealsPerDay) else { throw FoodPreferencesError.mealsPerDayOutOfRange }
        guard Self.cookingMinutesRange.contains(maxCookingMinutes) else { throw FoodPreferencesError.cookingTimeOutOfRange }

        let other = otherIntolerances.trimmingCharacters(in: .whitespacesAndNewlines)
        guard other.count <= Self.maxOtherIntolerancesLength else { throw FoodPreferencesError.otherIntolerancesTooLong }

        let foods = Self.normalizedFoods(refusedFoods)
        guard foods.allSatisfy({ $0.count <= Self.maxRefusedFoodLength }) else { throw FoodPreferencesError.refusedFoodTooLong }
        guard foods.count <= Self.maxRefusedFoods else { throw FoodPreferencesError.tooManyRefusedFoods }

        let chosen = Set(allergens)
        self.diet = diet
        self.refusedFoods = foods
        self.allergens = Allergen.allCases.filter { chosen.contains($0) }
        self.otherIntolerances = other
        self.maxCookingMinutes = maxCookingMinutes
        self.budget = budget
        self.batchCooking = batchCooking
        self.mealsPerDay = mealsPerDay
    }

    /// Supprime les espaces autour, les entrées vides et les doublons (casse et accents ignorés).
    public static func normalizedFoods(_ foods: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for food in foods {
            let trimmed = food.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// Clés JSON stables, lues aussi par les fonctions serveur.
    enum CodingKeys: String, CodingKey, CaseIterable {
        case diet
        case refusedFoods = "refused_foods"
        case allergens
        case otherIntolerances = "other_intolerances"
        case maxCookingMinutes = "max_cooking_minutes"
        case budget
        case batchCooking = "batch_cooking"
        case mealsPerDay = "meals_per_day"
    }

    /// Le décodage repasse par la validation : un JSON modifié ne contourne pas les bornes.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            diet: try container.decode(Diet.self, forKey: .diet),
            refusedFoods: try container.decodeIfPresent([String].self, forKey: .refusedFoods) ?? [],
            allergens: try container.decodeIfPresent([Allergen].self, forKey: .allergens) ?? [],
            otherIntolerances: try container.decodeIfPresent(String.self, forKey: .otherIntolerances) ?? "",
            maxCookingMinutes: try container.decode(Int.self, forKey: .maxCookingMinutes),
            budget: try container.decode(Budget.self, forKey: .budget),
            batchCooking: try container.decode(Bool.self, forKey: .batchCooking),
            mealsPerDay: try container.decode(Int.self, forKey: .mealsPerDay)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(diet, forKey: .diet)
        try container.encode(refusedFoods, forKey: .refusedFoods)
        try container.encode(allergens, forKey: .allergens)
        try container.encode(otherIntolerances, forKey: .otherIntolerances)
        try container.encode(maxCookingMinutes, forKey: .maxCookingMinutes)
        try container.encode(budget, forKey: .budget)
        try container.encode(batchCooking, forKey: .batchCooking)
        try container.encode(mealsPerDay, forKey: .mealsPerDay)
    }
}
