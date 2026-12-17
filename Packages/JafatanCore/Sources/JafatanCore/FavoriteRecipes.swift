import Foundation

// MARK: - Liste des favoris

/// Recettes favorites d'un utilisateur (table `favorite_recipes`), avec les aliments de leurs
/// ingrédients pour recalculer les valeurs en code, même hors ligne.
public struct FavoriteRecipes: Codable, Equatable, Sendable {
    /// Recettes, de la plus récemment ajoutée à la plus ancienne.
    public let recipes: [Recipe]
    public let foods: [Food]

    public init(recipes: [Recipe], foods: [Food]) {
        self.recipes = recipes
        self.foods = foods
    }

    public static let empty = FavoriteRecipes(recipes: [], foods: [])

    public var foodsById: [Int: Food] {
        Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func contains(recipeId: Int) -> Bool {
        recipes.contains { $0.id == recipeId }
    }

    /// La liste avec `recipe` en tête (sans doublon) et les aliments de ses ingrédients ajoutés.
    public func adding(_ recipe: Recipe, foods newFoods: [Food]) -> FavoriteRecipes {
        let needed = Set(recipe.ingredients.map { $0.foodId })
        var known = Set(foods.map { $0.id })
        var mergedFoods = foods
        for food in newFoods where needed.contains(food.id) && !known.contains(food.id) {
            mergedFoods.append(food)
            known.insert(food.id)
        }
        return FavoriteRecipes(recipes: [recipe] + recipes.filter { $0.id != recipe.id }, foods: mergedFoods)
    }

    /// La liste sans la recette `recipeId`, et sans les aliments qui ne servent plus à aucune recette.
    public func removing(recipeId: Int) -> FavoriteRecipes {
        let kept = recipes.filter { $0.id != recipeId }
        let used = Set(kept.flatMap { $0.ingredients.map { $0.foodId } })
        return FavoriteRecipes(recipes: kept, foods: foods.filter { used.contains($0.id) })
    }

    /// Valeurs d'UNE portion de la recette, calculées en code (`nil` si impossible).
    public func valuesPerServing(of recipe: Recipe) -> NutritionValues? {
        guard let total = try? RecipeNutritionCalculator.values(for: recipe.ingredients, foods: foodsById) else {
            return nil
        }
        return try? RecipeNutritionCalculator.perServing(total, servings: recipe.servings)
    }
}

// MARK: - Cache hors ligne

/// Favoris gardés sur l'iPhone pour le mode hors ligne, liés au compte qui les a reçus.
public struct CachedFavorites: Codable, Equatable, Sendable {
    /// Compte propriétaire : un autre compte connecté sur le même iPhone ne les voit pas.
    public let ownerId: UUID
    public let favorites: FavoriteRecipes
    public let savedAt: Date

    public init(ownerId: UUID, favorites: FavoriteRecipes, savedAt: Date) {
        self.ownerId = ownerId
        self.favorites = favorites
        self.savedAt = savedAt
    }
}

/// Stockage local des favoris (cache hors ligne).
public protocol FavoritesStore {
    /// Renvoie les favoris enregistrés, ou `nil` s'il n'y en a pas.
    func load() throws -> CachedFavorites?
    func save(_ cached: CachedFavorites) throws
    func delete() throws
}

extension FavoritesStore {
    /// Les favoris en cache de ce compte, ou `nil` (aucun cache, fichier illisible ou autre compte).
    public func cachedFavorites(for ownerId: UUID) -> FavoriteRecipes? {
        guard let cached = try? load(), cached.ownerId == ownerId else { return nil }
        return cached.favorites
    }
}

/// Stockage local dans un fichier JSON (même modèle que `FileMealPlanStore`).
public struct FileFavoritesStore: FavoritesStore, Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> CachedFavorites? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder().decode(CachedFavorites.self, from: data)
    }

    public func save(_ cached: CachedFavorites) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(cached).write(to: fileURL, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }
}

// MARK: - Placement sur un repas du plan

/// Portions d'une recette favorite placée sur un repas prévu, calculées EN CODE (règle n°3).
///
/// Fenêtre calorique du nouveau repas : ± 10 % du repas remplacé ET total du jour dans
/// [max(cible − 10 %, plancher) ; cible + 10 %], donc jamais sous le plancher calorique.
/// Portions visées : le milieu de la fenêtre, arrondi au quart, bornées à [0,25 ; 4], sans
/// jamais sortir de la fenêtre. `nil` si aucun quart de portion n'y tombe.
/// Même règle que `replacementWindow` + `servingsForWindow` côté serveur, qui fait foi.
public enum FavoritePlacement {
    public static let servingStep = 0.25
    public static let minServings = 0.25
    public static let maxServings = 4.0
    /// Tolérance autour de la cible journalière.
    public static let dailyTolerance = 0.10
    /// Tolérance autour des calories du repas remplacé.
    public static let mealTolerance = 0.10

    /// Bornes journalières : [max(cible − 10 %, plancher) ; cible + 10 %].
    public static func dailyBounds(targetKcal: Double, floorKcal: Double) -> (min: Double, max: Double) {
        (min: max(targetKcal * (1 - dailyTolerance), floorKcal), max: targetKcal * (1 + dailyTolerance))
    }

    /// Fenêtre calorique du nouveau repas, ou `nil` si elle est vide.
    public static func window(
        replacedKcal: Double,
        otherDayKcal: Double,
        targetKcal: Double,
        floorKcal: Double
    ) -> (min: Double, max: Double)? {
        let day = dailyBounds(targetKcal: targetKcal, floorKcal: floorKcal)
        let low = max(replacedKcal * (1 - mealTolerance), day.min - otherDayKcal)
        let high = min(replacedKcal * (1 + mealTolerance), day.max - otherDayKcal)
        guard low.isFinite, high.isFinite, low <= high, high > 0 else { return nil }
        return (min: low, max: high)
    }

    /// Portions pour qu'un repas à `kcalPerServing` par portion tombe dans `window`.
    public static func servings(kcalPerServing: Double, window: (min: Double, max: Double)) -> Double? {
        guard kcalPerServing.isFinite, kcalPerServing > 0, window.min.isFinite, window.max.isFinite else {
            return nil
        }
        // Bornes arrondies VERS L'INTÉRIEUR de la fenêtre : le repas n'en sort jamais.
        let low = max(minServings, (window.min / kcalPerServing / servingStep).rounded(.up) * servingStep)
        let high = min(maxServings, (window.max / kcalPerServing / servingStep).rounded(.down) * servingStep)
        guard low <= high else { return nil }
        let target = (window.min + window.max) / 2 / kcalPerServing
        // `.toNearestOrAwayFromZero` comme `Math.round` pour des valeurs positives.
        let rounded = (target / servingStep).rounded(.toNearestOrAwayFromZero) * servingStep
        return min(high, max(low, rounded))
    }

    /// Portions d'une recette (valeurs recalculées depuis `foods`), ou `nil` si elle ne rentre pas
    /// dans la fenêtre ou si ses valeurs ne sont pas calculables.
    public static func servings(
        recipe: Recipe,
        foods: [Int: Food],
        replacedKcal: Double,
        otherDayKcal: Double,
        targetKcal: Double,
        floorKcal: Double
    ) -> Double? {
        guard
            let total = try? RecipeNutritionCalculator.values(for: recipe.ingredients, foods: foods),
            let portion = try? RecipeNutritionCalculator.perServing(total, servings: recipe.servings),
            let window = Self.window(
                replacedKcal: replacedKcal,
                otherDayKcal: otherDayKcal,
                targetKcal: targetKcal,
                floorKcal: floorKcal
            )
        else { return nil }
        return Self.servings(kcalPerServing: portion.kcal, window: window)
    }

    /// Portions d'une recette favorite placée sur le repas `meal` du plan : calories du repas
    /// remplacé et des autres repas du jour (hors repas remplacés) recalculées en code.
    /// `nil` si le repas n'est pas prévu, si un calcul est impossible ou si la recette ne rentre pas.
    public static func servings(
        recipe: Recipe,
        foods: [Int: Food],
        replacing meal: PlannedMeal,
        in plan: StoredMealPlan,
        targetKcal: Double,
        floorKcal: Double
    ) -> Double? {
        guard meal.status == .planned,
              let replaced = try? MealPlanCalculator.values(of: meal, in: plan),
              let day = try? MealPlanCalculator.dayTotal(meal.date, in: plan)
        else { return nil }
        return Self.servings(
            recipe: recipe,
            foods: foods,
            replacedKcal: replaced.kcal,
            otherDayKcal: day.kcal - replaced.kcal,
            targetKcal: targetKcal,
            floorKcal: floorKcal
        )
    }
}
