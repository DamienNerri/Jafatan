import Foundation

/// Période couverte par une liste de courses : du jour `start` inclus, pendant `days` jours (1 à 14).
public struct ShoppingPeriod: Equatable, Sendable {
    public static let allowedDays = 1...14
    /// Les courses se font au plus tard 13 jours après aujourd'hui (deux semaines, aujourd'hui inclus).
    public static let maxStartOffset = 13

    public let start: PlanDay
    public let days: Int

    public init(start: PlanDay, days: Int) {
        self.start = start
        self.days = days
    }

    /// `true` si le nombre de jours est accepté (1 à 14). L'écran s'en sert pour griser les choix
    /// impossibles au lieu d'attendre l'erreur de `ShoppingListCalculator.list`.
    public var isValid: Bool { Self.isValid(days: days) }

    public static func isValid(days: Int) -> Bool { allowedDays.contains(days) }

    /// Dates de courses proposées : d'aujourd'hui à aujourd'hui + 13 jours.
    public static func startChoices(today: PlanDay) -> [PlanDay] {
        (0...maxStartOffset).map { today.adding(days: $0) }
    }

    /// `true` si `start` fait partie des dates de courses proposées à partir de `today`.
    public static func isValidStart(_ start: PlanDay, today: PlanDay) -> Bool {
        today <= start && start <= today.adding(days: maxStartOffset)
    }

    /// Dernier jour inclus de la période.
    public var end: PlanDay { start.adding(days: days - 1) }

    public func contains(_ day: PlanDay) -> Bool {
        start <= day && day <= end
    }
}

/// Ce dont la liste de courses a besoin d'une recette : son nombre de portions et ses ingrédients.
public struct ShoppingRecipe: Equatable, Sendable {
    public let servings: Int
    public let ingredients: [Ingredient]

    public init(servings: Int, ingredients: [Ingredient]) {
        self.servings = servings
        self.ingredients = ingredients
    }
}

/// Une ligne de la liste de courses : un aliment, une quantité achetable (arrondie) et son unité
/// (`g`, `kg`, `ml`, `l` ou `piece`).
public struct ShoppingItem: Equatable, Sendable {
    public let food: Food
    public let quantity: Double
    public let unit: IngredientUnit

    public init(food: Food, quantity: Double, unit: IngredientUnit) {
        self.food = food
        self.quantity = quantity
        self.unit = unit
    }
}

/// Un rayon de magasin et ses articles, triés par nom.
public struct ShoppingSection: Equatable, Sendable {
    public let aisle: StoreAisle
    public let items: [ShoppingItem]

    public init(aisle: StoreAisle, items: [ShoppingItem]) {
        self.aisle = aisle
        self.items = items
    }
}

/// Erreurs propres au calcul de la liste de courses.
public enum ShoppingListError: Error, Equatable, LocalizedError {
    case invalidPeriod
    case unknownRecipe(Int)
    /// Article ajouté à la main sans nom (vide ou seulement des espaces).
    case emptyItemName
    /// Article ajouté à la main dont le nom dépasse `SavedShoppingList.maxNameLength` caractères.
    case itemNameTooLong
    /// La liste a déjà `SavedShoppingList.maxLines` articles.
    case tooManyItems

    public var errorDescription: String? {
        switch self {
        case .invalidPeriod:
            return "Choisis une période de 1 à 14 jours."
        case .unknownRecipe(let id):
            return "La recette \(id) est introuvable."
        case .emptyItemName:
            return "Écris le nom de l'article à ajouter."
        case .itemNameTooLong:
            return "Nom trop long : \(SavedShoppingList.maxNameLength) caractères maximum."
        case .tooManyItems:
            return "Ta liste est pleine : \(SavedShoppingList.maxLines) articles maximum."
        }
    }
}

/// Calcul de la liste de courses à partir des repas prévus. Fait en code, jamais par l'IA (règle n°3).
public enum ShoppingListCalculator {

    /// Famille d'unités : on n'additionne que des quantités de même famille.
    /// Pas de conversion masse ↔ volume ↔ pièces (densité, poids unitaire) : lignes séparées.
    enum UnitFamily: Int, Hashable, Comparable {
        case mass, volume, piece

        static func < (lhs: UnitFamily, rhs: UnitFamily) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private struct Key: Hashable {
        let foodId: Int
        let family: UnitFamily
    }

    /// Marge pour absorber les erreurs d'arrondi binaire avant un arrondi vers le haut.
    private static let epsilon = 1e-9

    /// Liste de courses des repas prévus sur `period`, à partir de `today`.
    ///
    /// - Seuls les repas `planned` dont la date est dans la période et pas avant `today` sont pris.
    /// - Quantité d'un ingrédient = quantité de la recette × portions du repas ÷ portions de la recette.
    /// - Les quantités d'un même aliment sont additionnées par famille d'unités (masse, volume, pièces),
    ///   puis arrondies vers le haut à une quantité achetable.
    /// - Le résultat est regroupé par rayon (ordre de `StoreAisle.allCases`, rayons vides omis),
    ///   articles triés par nom.
    public static func list(
        meals: [PlannedMeal],
        recipes: [Int: ShoppingRecipe],
        foods: [Int: Food],
        period: ShoppingPeriod,
        today: PlanDay
    ) throws -> [ShoppingSection] {
        guard period.isValid else {
            throw ShoppingListError.invalidPeriod
        }

        var totals: [Key: Double] = [:]
        for meal in meals where meal.status == .planned && period.contains(meal.date) && meal.date >= today {
            guard let recipe = recipes[meal.recipeId] else {
                throw ShoppingListError.unknownRecipe(meal.recipeId)
            }
            guard meal.servings.isFinite, meal.servings > 0, recipe.servings > 0 else {
                throw RecipeNutritionError.invalidServings
            }
            let scale = meal.servings / Double(recipe.servings)
            for ingredient in recipe.ingredients {
                guard foods[ingredient.foodId] != nil else {
                    throw RecipeNutritionError.unknownFood(ingredient.foodId)
                }
                guard ingredient.quantity.isFinite, ingredient.quantity > 0 else {
                    throw RecipeNutritionError.invalidQuantity
                }
                let (family, base) = baseAmount(ingredient.quantity, ingredient.unit)
                totals[Key(foodId: ingredient.foodId, family: family), default: 0] += base * scale
            }
        }

        var byAisle: [StoreAisle: [(key: Key, item: ShoppingItem)]] = [:]
        for (key, amount) in totals {
            guard let food = foods[key.foodId] else { continue }
            let (quantity, unit) = purchasable(amount, family: key.family)
            byAisle[food.aisle, default: []].append((key, ShoppingItem(food: food, quantity: quantity, unit: unit)))
        }

        return StoreAisle.allCases.compactMap { aisle in
            guard let entries = byAisle[aisle], !entries.isEmpty else { return nil }
            let sorted = entries.sorted { a, b in
                let nameA = sortKey(a.item.food.name)
                let nameB = sortKey(b.item.food.name)
                if nameA != nameB { return nameA < nameB }
                if a.key.foodId != b.key.foodId { return a.key.foodId < b.key.foodId }
                return a.key.family < b.key.family
            }
            return ShoppingSection(aisle: aisle, items: sorted.map { $0.item })
        }
    }

    /// Liste de courses d'un plan de repas enregistré (recettes et aliments du plan).
    public static func list(plan: StoredMealPlan, period: ShoppingPeriod, today: PlanDay) throws -> [ShoppingSection] {
        let recipes = Dictionary(
            plan.recipes.map { ($0.id, ShoppingRecipe(servings: $0.servings, ingredients: $0.ingredients)) },
            uniquingKeysWith: { first, _ in first }
        )
        return try list(meals: plan.meals, recipes: recipes, foods: plan.foodsById, period: period, today: today)
    }

    /// Code stable de la famille d'unités d'une quantité (`mass`, `volume` ou `piece`), utilisé
    /// dans l'identifiant d'une ligne de liste enregistrée.
    static func familyCode(_ unit: IngredientUnit) -> String {
        switch baseAmount(1, unit).0 {
        case .mass: return "mass"
        case .volume: return "volume"
        case .piece: return "piece"
        }
    }

    /// Convertit une quantité dans l'unité de base de sa famille : g, ml ou pièces.
    static func baseAmount(_ quantity: Double, _ unit: IngredientUnit) -> (UnitFamily, Double) {
        if let grams = unit.gramsPerUnit { return (.mass, quantity * grams) }
        if let milliliters = unit.millilitersPerUnit { return (.volume, quantity * milliliters) }
        return (.piece, quantity)
    }

    /// Arrondit vers le haut (jamais en acheter trop peu) :
    /// g et ml au multiple de 10 ; à partir de 1000, en kg ou l au dixième ; pièces à l'entier.
    static func purchasable(_ amount: Double, family: UnitFamily) -> (Double, IngredientUnit) {
        switch family {
        case .piece:
            return (roundUp(amount, step: 1), .piece)
        case .mass, .volume:
            let small = roundUp(amount, step: 10)
            let (smallUnit, bigUnit): (IngredientUnit, IngredientUnit) = family == .mass ? (.g, .kg) : (.ml, .l)
            if small < 1000 { return (small, smallUnit) }
            // Au dixième de kg ou de l : multiple de 100 g ou 100 ml, puis ÷ 1000.
            let tenths = (amount / 100 - epsilon).rounded(.up)
            return (tenths / 10, bigUnit)
        }
    }

    private static func roundUp(_ value: Double, step: Double) -> Double {
        let steps = (value / step - epsilon).rounded(.up)
        return max(steps, 1) * step
    }

    /// Clé de tri des noms : insensible à la casse et aux accents, ligatures françaises dépliées.
    static func sortKey(_ name: String) -> String {
        name
            .replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "Œ", with: "oe")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "Æ", with: "ae")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .lowercased()
    }
}
