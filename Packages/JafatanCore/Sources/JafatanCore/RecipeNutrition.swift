import Foundation

/// Unité de quantité d'un ingrédient.
public enum IngredientUnit: String, Codable, CaseIterable, Sendable {
    case g
    case kg
    case ml
    case cl
    case l
    /// Cuillère à soupe : 15 ml.
    case tablespoon
    /// Cuillère à café : 5 ml.
    case teaspoon
    /// Pièce (un œuf, une banane…), convertie avec le poids unitaire de l'aliment.
    case piece

    /// Libellé court affiché dans l'app.
    public var label: String {
        switch self {
        case .g: return "g"
        case .kg: return "kg"
        case .ml: return "ml"
        case .cl: return "cl"
        case .l: return "l"
        case .tablespoon: return "c. à soupe"
        case .teaspoon: return "c. à café"
        case .piece: return "pièce"
        }
    }

    /// Grammes par unité pour les unités de masse, `nil` sinon.
    var gramsPerUnit: Double? {
        switch self {
        case .g: return 1
        case .kg: return 1000
        default: return nil
        }
    }

    /// Millilitres par unité pour les unités de volume, `nil` sinon.
    var millilitersPerUnit: Double? {
        switch self {
        case .ml: return 1
        case .cl: return 10
        case .l: return 1000
        case .tablespoon: return 15
        case .teaspoon: return 5
        default: return nil
        }
    }
}

/// Un ingrédient d'une recette : un aliment de la base, une quantité et son unité.
public struct Ingredient: Codable, Equatable, Sendable {
    public let foodId: Int
    public let quantity: Double
    public let unit: IngredientUnit

    public init(foodId: Int, quantity: Double, unit: IngredientUnit) {
        self.foodId = foodId
        self.quantity = quantity
        self.unit = unit
    }

    enum CodingKeys: String, CodingKey {
        case foodId = "food_id"
        case quantity
        case unit
    }
}

/// Valeurs nutritionnelles d'une recette ou d'une portion.
public struct NutritionValues: Codable, Equatable, Sendable {
    public var kcal: Double
    public var proteinG: Double
    public var carbsG: Double
    public var fatG: Double

    public init(kcal: Double, proteinG: Double, carbsG: Double, fatG: Double) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
    }

    public static let zero = NutritionValues(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0)
}

/// Erreurs du calcul nutritionnel d'une recette.
public enum RecipeNutritionError: Error, Equatable, LocalizedError {
    case unknownFood(Int)
    case missingDensity(Int)
    case missingUnitWeight(Int)
    case invalidQuantity
    case invalidServings

    public var errorDescription: String? {
        switch self {
        case .unknownFood(let id):
            return "L'aliment \(id) est introuvable dans la base nutritionnelle."
        case .missingDensity(let id):
            return "Impossible de convertir ce volume en grammes : la densité de l'aliment \(id) est inconnue. Indique la quantité en grammes."
        case .missingUnitWeight(let id):
            return "Impossible de compter l'aliment \(id) à la pièce : son poids unitaire est inconnu. Indique la quantité en grammes."
        case .invalidQuantity:
            return "La quantité doit être un nombre supérieur à 0."
        case .invalidServings:
            return "Le nombre de portions doit être supérieur à 0."
        }
    }
}

/// Calcul des valeurs nutritionnelles d'une recette. Fait en code, jamais par l'IA (règle n°3).
public enum RecipeNutritionCalculator {

    /// Convertit la quantité d'un ingrédient en grammes.
    public static func grams(of ingredient: Ingredient, food: Food) throws -> Double {
        guard ingredient.quantity.isFinite, ingredient.quantity > 0 else {
            throw RecipeNutritionError.invalidQuantity
        }
        if let gramsPerUnit = ingredient.unit.gramsPerUnit {
            return ingredient.quantity * gramsPerUnit
        }
        if let millilitersPerUnit = ingredient.unit.millilitersPerUnit {
            guard let density = food.densityGPerMl, density.isFinite, density > 0 else {
                throw RecipeNutritionError.missingDensity(food.id)
            }
            return ingredient.quantity * millilitersPerUnit * density
        }
        // Pièce
        guard let unitWeight = food.unitWeightG, unitWeight.isFinite, unitWeight > 0 else {
            throw RecipeNutritionError.missingUnitWeight(food.id)
        }
        return ingredient.quantity * unitWeight
    }

    /// Valeurs nutritionnelles totales d'une liste d'ingrédients.
    /// Une liste vide donne des valeurs nulles.
    public static func values(for ingredients: [Ingredient], foods: [Int: Food]) throws -> NutritionValues {
        var total = NutritionValues.zero
        for ingredient in ingredients {
            guard let food = foods[ingredient.foodId] else {
                throw RecipeNutritionError.unknownFood(ingredient.foodId)
            }
            let ratio = try grams(of: ingredient, food: food) / 100
            total.kcal += food.kcalPer100g * ratio
            total.proteinG += food.proteinGPer100g * ratio
            total.carbsG += food.carbsGPer100g * ratio
            total.fatG += food.fatGPer100g * ratio
        }
        return total
    }

    /// Valeurs d'une portion : la recette divisée par le nombre de portions.
    public static func perServing(_ values: NutritionValues, servings: Int) throws -> NutritionValues {
        guard servings > 0 else { throw RecipeNutritionError.invalidServings }
        let n = Double(servings)
        return NutritionValues(
            kcal: values.kcal / n,
            proteinG: values.proteinG / n,
            carbsG: values.carbsG / n,
            fatG: values.fatG / n
        )
    }
}
