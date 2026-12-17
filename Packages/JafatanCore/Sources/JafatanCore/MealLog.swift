import Foundation

/// Ce qui s'est passé pour un repas prévu (JAF-23). Les rawValue sont celles attendues par la
/// fonction SQL `log_meal` (paramètre `p_outcome`).
public enum MealOutcome: String, Codable, CaseIterable, Sendable {
    /// Mangé comme prévu : la recette prévue, aux portions prévues.
    case asPlanned = "as_planned"
    /// Autre chose : un aliment Ciqual et sa quantité, ou une recette favorite et ses portions.
    case other
    /// Repas sauté : rien n'est ajouté au journal.
    case skipped

    /// Libellé affiché dans l'app.
    public var label: String {
        switch self {
        case .asPlanned: return "Mangé comme prévu"
        case .other: return "Autre chose"
        case .skipped: return "Sauté"
        }
    }
}

/// Erreurs de la création d'une entrée du journal.
public enum MealLogError: Error, Equatable, LocalizedError {
    /// Quantité vide, nulle, négative ou démesurée.
    case invalidQuantity
    /// Portions hors de [0,25 ; 4].
    case invalidServings
    /// Valeurs nutritionnelles impossibles à calculer (aliment inconnu, densité ou poids unitaire
    /// manquant…).
    case nutrition(RecipeNutritionError)

    public var errorDescription: String? {
        switch self {
        case .invalidQuantity:
            return "Indique une quantité supérieure à 0 (5 kg au plus)."
        case .invalidServings:
            return "Indique entre 0,25 et 4 portions."
        case .nutrition(let error):
            return error.errorDescription
        }
    }
}

/// Une entrée du journal alimentaire (table `meal_logs`), prête à être envoyée à `log_meal`.
/// Les valeurs nutritionnelles sont calculées ici, EN CODE, depuis la base `foods` : jamais par
/// l'IA ni en SQL (règle n°3).
public struct MealLogEntry: Codable, Equatable, Sendable {
    public let recipeId: Int?
    public let foodId: Int?
    public let servings: Double?
    public let quantity: Double?
    public let unit: IngredientUnit?
    public let values: NutritionValues

    /// Portions acceptées pour une recette : de 0,25 à 4 (comme les repas du plan).
    public static let servingsRange: ClosedRange<Double> = 0.25...4
    /// Masse maximale d'un aliment noté : 5 kg (au-delà, c'est une erreur de saisie).
    public static let maxGrams = 5000.0

    public init(
        recipeId: Int? = nil,
        foodId: Int? = nil,
        servings: Double? = nil,
        quantity: Double? = nil,
        unit: IngredientUnit? = nil,
        values: NutritionValues
    ) {
        self.recipeId = recipeId
        self.foodId = foodId
        self.servings = servings
        self.quantity = quantity
        self.unit = unit
        self.values = values
    }

    enum CodingKeys: String, CodingKey {
        case recipeId = "recipe_id"
        case foodId = "food_id"
        case servings
        case quantity
        case unit
        case kcal
        case proteinG = "protein_g"
        case carbsG = "carbs_g"
        case fatG = "fat_g"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        recipeId = try container.decodeIfPresent(Int.self, forKey: .recipeId)
        foodId = try container.decodeIfPresent(Int.self, forKey: .foodId)
        servings = try container.decodeIfPresent(Double.self, forKey: .servings)
        quantity = try container.decodeIfPresent(Double.self, forKey: .quantity)
        unit = try container.decodeIfPresent(IngredientUnit.self, forKey: .unit)
        values = NutritionValues(
            kcal: try container.decode(Double.self, forKey: .kcal),
            proteinG: try container.decode(Double.self, forKey: .proteinG),
            carbsG: try container.decode(Double.self, forKey: .carbsG),
            fatG: try container.decode(Double.self, forKey: .fatG)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(recipeId, forKey: .recipeId)
        try container.encodeIfPresent(foodId, forKey: .foodId)
        try container.encodeIfPresent(servings, forKey: .servings)
        try container.encodeIfPresent(quantity, forKey: .quantity)
        try container.encodeIfPresent(unit, forKey: .unit)
        try container.encode(values.kcal, forKey: .kcal)
        try container.encode(values.proteinG, forKey: .proteinG)
        try container.encode(values.carbsG, forKey: .carbsG)
        try container.encode(values.fatG, forKey: .fatG)
    }

    // MARK: - Création (calculs en code)

    /// « Mangé comme prévu » : la recette prévue × les portions du repas.
    public static func asPlanned(_ meal: PlannedMeal, in plan: StoredMealPlan) throws -> MealLogEntry {
        guard servingsRange.contains(meal.servings) else { throw MealLogError.invalidServings }
        let values: NutritionValues
        do {
            values = try MealPlanCalculator.values(of: meal, in: plan)
        } catch let error as RecipeNutritionError {
            throw MealLogError.nutrition(error)
        } catch {
            throw MealLogError.nutrition(.unknownFood(meal.recipeId))
        }
        return MealLogEntry(recipeId: meal.recipeId, servings: meal.servings, values: rounded(values))
    }

    /// « Autre chose » : un aliment de la base Ciqual et sa quantité (g, ml, pièce…).
    public static func food(_ food: Food, quantity: Double, unit: IngredientUnit) throws -> MealLogEntry {
        let quantity = roundedQuantity(quantity)
        guard quantity.isFinite, quantity > 0 else { throw MealLogError.invalidQuantity }
        let ingredient = Ingredient(foodId: food.id, quantity: quantity, unit: unit)
        let grams: Double
        let values: NutritionValues
        do {
            grams = try RecipeNutritionCalculator.grams(of: ingredient, food: food)
            values = try RecipeNutritionCalculator.values(for: [ingredient], foods: [food.id: food])
        } catch RecipeNutritionError.invalidQuantity {
            throw MealLogError.invalidQuantity
        } catch let error as RecipeNutritionError {
            throw MealLogError.nutrition(error)
        }
        guard grams <= maxGrams else { throw MealLogError.invalidQuantity }
        return MealLogEntry(foodId: food.id, quantity: quantity, unit: unit, values: rounded(values))
    }

    /// « Autre chose » : une recette (favorite) × un nombre de portions (0,25 à 4).
    public static func recipe(_ recipe: Recipe, foods: [Int: Food], servings: Double) throws -> MealLogEntry {
        let servings = roundedQuantity(servings)
        guard servings.isFinite, servingsRange.contains(servings) else { throw MealLogError.invalidServings }
        let portion: NutritionValues
        do {
            let total = try RecipeNutritionCalculator.values(for: recipe.ingredients, foods: foods)
            portion = try RecipeNutritionCalculator.perServing(total, servings: recipe.servings)
        } catch let error as RecipeNutritionError {
            throw MealLogError.nutrition(error)
        }
        let values = NutritionValues(
            kcal: portion.kcal * servings,
            proteinG: portion.proteinG * servings,
            carbsG: portion.carbsG * servings,
            fatG: portion.fatG * servings
        )
        return MealLogEntry(recipeId: recipe.id, servings: servings, values: rounded(values))
    }

    /// Valeurs arrondies à la précision des colonnes de `meal_logs` : kcal à 0,1 près, macros à
    /// 0,01 g près.
    static func rounded(_ values: NutritionValues) -> NutritionValues {
        NutritionValues(
            kcal: (values.kcal * 10).rounded() / 10,
            proteinG: (values.proteinG * 100).rounded() / 100,
            carbsG: (values.carbsG * 100).rounded() / 100,
            fatG: (values.fatG * 100).rounded() / 100
        )
    }

    /// Quantité ou portions arrondies à 0,01 près (précision des colonnes `quantity` et `servings`).
    static func roundedQuantity(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}
