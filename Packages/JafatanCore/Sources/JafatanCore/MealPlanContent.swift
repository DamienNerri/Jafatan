import Foundation

/// Une étape d'une recette (élément du tableau JSON `recipes.steps`).
public struct RecipeStep: Codable, Equatable, Sendable {
    public let text: String
    /// Minuteur facultatif de l'étape, en secondes.
    public let timerSeconds: Int?

    public init(text: String, timerSeconds: Int? = nil) {
        self.text = text
        self.timerSeconds = timerSeconds
    }

    enum CodingKeys: String, CodingKey {
        case text
        case timerSeconds = "timer_seconds"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decode(String.self, forKey: .text)
        // Un minuteur illisible ou absent n'empêche pas d'afficher l'étape.
        let timer: Int?? = try? container.decodeIfPresent(Int.self, forKey: .timerSeconds)
        timerSeconds = timer ?? nil
    }
}

/// Une recette d'un plan (table `recipes` et ses `recipe_ingredients`).
public struct Recipe: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    /// Nombre de portions pour lesquelles les quantités des ingrédients sont données.
    public let servings: Int
    public let durationMinutes: Int
    public let steps: [RecipeStep]
    public let ingredients: [Ingredient]

    public init(id: Int, title: String, servings: Int, durationMinutes: Int, steps: [RecipeStep], ingredients: [Ingredient]) {
        self.id = id
        self.title = title
        self.servings = servings
        self.durationMinutes = durationMinutes
        self.steps = steps
        self.ingredients = ingredients
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case servings
        case durationMinutes = "duration_minutes"
        case steps
        case ingredients = "recipe_ingredients"
    }
}

/// Un plan de repas complet, tel que relu sur le serveur et gardé en cache pour le mode hors ligne :
/// les repas, les recettes utilisées et les aliments de leurs ingrédients.
/// Aucune valeur nutritionnelle n'y est stockée : tout est recalculé en code depuis `foods`.
public struct StoredMealPlan: Codable, Equatable, Sendable {
    public let id: Int
    public let startDate: PlanDay
    public let days: Int
    public let meals: [PlannedMeal]
    public let recipes: [Recipe]
    public let foods: [Food]

    public init(id: Int, startDate: PlanDay, days: Int, meals: [PlannedMeal], recipes: [Recipe], foods: [Food]) {
        self.id = id
        self.startDate = startDate
        self.days = days
        self.meals = meals
        self.recipes = recipes
        self.foods = foods
    }

    enum CodingKeys: String, CodingKey {
        case id
        case startDate = "start_date"
        case days
        case meals
        case recipes
        case foods
    }

    /// Les jours couverts par le plan, dans l'ordre.
    public var planDays: [PlanDay] {
        (0..<max(0, days)).map { startDate.adding(days: $0) }
    }

    public func recipe(id: Int) -> Recipe? {
        recipes.first { $0.id == id }
    }

    public var foodsById: [Int: Food] {
        Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Repas d'un jour, triés petit-déjeuner, déjeuner, dîner puis collation.
    public func meals(on day: PlanDay) -> [PlannedMeal] {
        let order = MealType.allCases
        return meals
            .filter { $0.date == day }
            .sorted { (order.firstIndex(of: $0.mealType) ?? 0) < (order.firstIndex(of: $1.mealType) ?? 0) }
    }
}

/// Erreurs du calcul d'un plan de repas.
public enum MealPlanError: Error, Equatable, LocalizedError {
    case unknownRecipe(Int)

    public var errorDescription: String? {
        switch self {
        case .unknownRecipe(let id):
            return "La recette \(id) est introuvable dans ce plan."
        }
    }
}

/// Calculs d'un plan de repas : valeurs d'un repas, total d'un jour, écart à la cible, ingrédients
/// mis à l'échelle. Faits en code depuis la base `foods`, jamais par l'IA (règle n°3).
public enum MealPlanCalculator {

    /// Valeurs nutritionnelles d'un repas : une portion de la recette × le nombre de portions prévues.
    public static func values(of meal: PlannedMeal, in plan: StoredMealPlan) throws -> NutritionValues {
        guard let recipe = plan.recipe(id: meal.recipeId) else {
            throw MealPlanError.unknownRecipe(meal.recipeId)
        }
        guard meal.servings.isFinite, meal.servings > 0 else {
            throw RecipeNutritionError.invalidServings
        }
        let total = try RecipeNutritionCalculator.values(for: recipe.ingredients, foods: plan.foodsById)
        let portion = try RecipeNutritionCalculator.perServing(total, servings: recipe.servings)
        return NutritionValues(
            kcal: portion.kcal * meal.servings,
            proteinG: portion.proteinG * meal.servings,
            carbsG: portion.carbsG * meal.servings,
            fatG: portion.fatG * meal.servings
        )
    }

    /// Total d'un jour : somme des repas prévus ou mangés. Un repas remplacé n'est pas compté.
    public static func dayTotal(_ day: PlanDay, in plan: StoredMealPlan) throws -> NutritionValues {
        var total = NutritionValues.zero
        for meal in plan.meals(on: day) where meal.status != .replaced {
            let values = try values(of: meal, in: plan)
            total.kcal += values.kcal
            total.proteinG += values.proteinG
            total.carbsG += values.carbsG
            total.fatG += values.fatG
        }
        return total
    }

    /// Écart à la cible en kcal (arrondi) : positif au-dessus, négatif en dessous.
    public static func calorieGap(_ total: NutritionValues, target: Int) -> Int {
        Int(total.kcal.rounded()) - target
    }

    /// Ingrédients de la recette pour `servings` portions :
    /// quantité × portions voulues / portions de la recette.
    public static func scaledIngredients(of recipe: Recipe, servings: Double) throws -> [Ingredient] {
        guard recipe.servings > 0, servings.isFinite, servings > 0 else {
            throw RecipeNutritionError.invalidServings
        }
        let factor = servings / Double(recipe.servings)
        return recipe.ingredients.map {
            Ingredient(foodId: $0.foodId, quantity: $0.quantity * factor, unit: $0.unit)
        }
    }

    /// Quantité affichée : arrondie au gramme (ou au ml) pour g et ml, sinon à 0,1 près,
    /// avec une virgule décimale. Exemple : « 150 g », « 1,5 c. à soupe ».
    public static func quantityText(_ quantity: Double, unit: IngredientUnit) -> String {
        let number: String
        switch unit {
        case .g, .ml:
            number = String(Int(quantity.rounded()))
        default:
            let tenths = Int((quantity * 10).rounded())
            if tenths % 10 == 0 {
                number = String(tenths / 10)
            } else {
                number = "\(tenths / 10),\(abs(tenths % 10))"
            }
        }
        var label = unit.label
        if unit == .piece, quantity > 1 { label = "pièces" }
        return "\(number) \(label)"
    }
}

extension PlanDay {
    private static let weekdayNames = ["Dimanche", "Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi"]
    private static let monthNames = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre",
    ]

    /// Jour de la semaine, de 1 (dimanche) à 7 (samedi).
    public var weekday: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
        return calendar.component(.weekday, from: date)
    }

    /// Libellé en français, par exemple « Lundi 21 décembre ».
    public var frenchLabel: String {
        "\(PlanDay.weekdayNames[(weekday - 1 + 7) % 7]) \(day) \(PlanDay.monthNames[month - 1])"
    }
}
