import Foundation
import JafatanCore

/// Une ligne d'ingrédient prête à afficher : quantité mise à l'échelle et nom de l'aliment (Ciqual).
struct IngredientLine: Identifiable, Equatable {
    let id: Int
    let quantityText: String
    let name: String
}

/// Une étape numérotée (`id` = numéro affiché, à partir de 1), avec sa durée de minuteur éventuelle.
struct StepLine: Identifiable, Equatable {
    let id: Int
    let text: String
    /// Durée du minuteur proposé sur l'étape, en secondes (`nil` : pas de minuteur).
    let timerSeconds: Int?

    init(id: Int, text: String, timerSeconds: Int? = nil) {
        self.id = id
        self.text = text
        self.timerSeconds = timerSeconds
    }
}

/// État de l'écran de détail d'une recette, pour le nombre de portions du repas (ou de la recette,
/// ouverte depuis les favoris). Quantités et valeurs nutritionnelles calculées en code
/// (`MealPlanCalculator`, `RecipeNutritionCalculator`). Le cœur ajoute ou retire la recette des
/// favoris (réseau nécessaire).
@MainActor
final class RecipeDetailViewModel: ObservableObject {
    static let addFavoriteLabel = "Ajouter aux favoris"
    static let removeFavoriteLabel = "Retirer des favoris"

    let recipe: Recipe
    let servings: Double
    let mealLabel: String?
    let ingredients: [IngredientLine]
    /// Valeurs du repas (`nil` si le calcul est impossible).
    let values: NutritionValues?

    /// `true` si la recette est dans les favoris.
    @Published private(set) var isFavorite: Bool
    /// `true` pendant l'ajout ou le retrait du favori.
    @Published private(set) var isTogglingFavorite = false
    /// Message d'erreur du dernier ajout ou retrait (`nil` si tout va bien).
    @Published private(set) var favoriteError: String?

    private let favorites: FavoritesViewModel?
    /// Aliments des ingrédients de la recette (gardés dans le cache des favoris).
    private let recipeFoods: [Food]

    /// Détail d'un repas du plan : portions du repas.
    convenience init(recipe: Recipe, meal: PlannedMeal?, plan: StoredMealPlan, favorites: FavoritesViewModel? = nil) {
        let values: NutritionValues?
        if let meal {
            values = try? MealPlanCalculator.values(of: meal, in: plan)
        } else {
            values = nil
        }
        self.init(
            recipe: recipe,
            servings: meal?.servings ?? Double(recipe.servings),
            mealLabel: meal?.mealType.label,
            foods: plan.foods,
            values: values,
            favorites: favorites
        )
    }

    /// Détail d'une recette favorite : portions de la recette, valeurs calculées depuis ses aliments.
    convenience init(favorite recipe: Recipe, foods: [Food], favorites: FavoritesViewModel?) {
        let byId = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.init(
            recipe: recipe,
            servings: Double(recipe.servings),
            mealLabel: nil,
            foods: foods,
            values: try? RecipeNutritionCalculator.values(for: recipe.ingredients, foods: byId),
            favorites: favorites
        )
    }

    private init(
        recipe: Recipe,
        servings: Double,
        mealLabel: String?,
        foods: [Food],
        values: NutritionValues?,
        favorites: FavoritesViewModel?
    ) {
        self.recipe = recipe
        self.servings = servings
        self.mealLabel = mealLabel
        self.values = values
        self.favorites = favorites
        let byId = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let used = Set(recipe.ingredients.map { $0.foodId })
        self.recipeFoods = foods.filter { used.contains($0.id) }
        let scaled = (try? MealPlanCalculator.scaledIngredients(of: recipe, servings: servings)) ?? recipe.ingredients
        self.ingredients = scaled.enumerated().map { index, ingredient in
            IngredientLine(
                id: index,
                quantityText: MealPlanCalculator.quantityText(ingredient.quantity, unit: ingredient.unit),
                name: byId[ingredient.foodId]?.name ?? "Aliment \(ingredient.foodId)"
            )
        }
        self.isFavorite = favorites?.isFavorite(recipe.id) ?? false
    }

    /// `true` si le cœur est proposé (favoris disponibles).
    var canFavorite: Bool { favorites != nil }

    var favoriteLabel: String { isFavorite ? Self.removeFavoriteLabel : Self.addFavoriteLabel }

    /// Ajoute ou retire la recette des favoris. Ignoré pendant une bascule en cours.
    /// En cas d'échec (hors ligne par exemple), l'état du cœur ne change pas et un message s'affiche.
    func toggleFavorite() async {
        guard let favorites, !isTogglingFavorite else { return }
        isTogglingFavorite = true
        defer { isTogglingFavorite = false }
        let target = !isFavorite
        do {
            try await favorites.setFavorite(recipe, foods: recipeFoods, target)
            isFavorite = target
            favoriteError = nil
        } catch {
            favoriteError = (error as? MealPlanServiceError ?? .unknown).message
        }
    }

    var title: String { recipe.title }

    var durationText: String { "\(recipe.durationMinutes) min" }

    /// « 1 portion », « 1,5 portion », « 1,75 portion », « 2 portions ».
    var servingsText: String { Self.servingsText(servings) }

    /// Portions au centième près (les portions vont par quarts), avec une virgule décimale.
    static func servingsText(_ servings: Double) -> String {
        let hundredths = Int((servings * 100).rounded())
        let whole = hundredths / 100
        let fraction = hundredths % 100
        let number: String
        if fraction == 0 {
            number = String(whole)
        } else if fraction % 10 == 0 {
            number = "\(whole),\(fraction / 10)"
        } else {
            number = "\(whole),\(fraction < 10 ? "0" : "")\(fraction)"
        }
        return servings >= 2 ? "\(number) portions" : "\(number) portion"
    }

    var steps: [StepLine] {
        recipe.steps.enumerated().map {
            StepLine(id: $0.offset + 1, text: $0.element.text, timerSeconds: $0.element.timerSeconds)
        }
    }

    /// Mode cuisine de cette recette : mêmes étapes et mêmes quantités mises à l'échelle (calculées en code).
    func cookingModeViewModel(
        screen: ScreenAwakeControlling,
        notifications: TimerNotificationScheduling,
        now: @escaping () -> Date = { Date() }
    ) -> CookingModeViewModel {
        CookingModeViewModel(
            title: title,
            steps: steps,
            ingredients: ingredients,
            screen: screen,
            notifications: notifications,
            now: now
        )
    }
}
