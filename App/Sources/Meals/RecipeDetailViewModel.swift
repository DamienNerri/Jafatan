import Foundation
import JafatanCore

/// Une ligne d'ingrédient prête à afficher : quantité mise à l'échelle et nom de l'aliment (Ciqual).
struct IngredientLine: Identifiable, Equatable {
    let id: Int
    let quantityText: String
    let name: String
}

/// Une étape numérotée (`id` = numéro affiché, à partir de 1).
struct StepLine: Identifiable, Equatable {
    let id: Int
    let text: String
}

/// État de l'écran de détail d'une recette, pour le nombre de portions du repas.
/// Quantités et valeurs nutritionnelles calculées en code (`MealPlanCalculator`).
@MainActor
final class RecipeDetailViewModel: ObservableObject {
    let recipe: Recipe
    let servings: Double
    let mealLabel: String?
    let ingredients: [IngredientLine]
    /// Valeurs du repas (`nil` si le calcul est impossible).
    let values: NutritionValues?

    init(recipe: Recipe, meal: PlannedMeal?, plan: StoredMealPlan) {
        self.recipe = recipe
        let servings = meal?.servings ?? Double(recipe.servings)
        self.servings = servings
        self.mealLabel = meal?.mealType.label
        let foods = plan.foodsById
        let scaled = (try? MealPlanCalculator.scaledIngredients(of: recipe, servings: servings)) ?? recipe.ingredients
        self.ingredients = scaled.enumerated().map { index, ingredient in
            IngredientLine(
                id: index,
                quantityText: MealPlanCalculator.quantityText(ingredient.quantity, unit: ingredient.unit),
                name: foods[ingredient.foodId]?.name ?? "Aliment \(ingredient.foodId)"
            )
        }
        if let meal {
            self.values = try? MealPlanCalculator.values(of: meal, in: plan)
        } else {
            self.values = nil
        }
    }

    var title: String { recipe.title }

    var durationText: String { "\(recipe.durationMinutes) min" }

    /// « 1 portion », « 1,5 portion », « 2 portions ».
    var servingsText: String {
        let tenths = Int((servings * 10).rounded())
        let number = tenths % 10 == 0 ? String(tenths / 10) : "\(tenths / 10),\(tenths % 10)"
        return servings >= 2 ? "\(number) portions" : "\(number) portion"
    }

    var steps: [StepLine] {
        recipe.steps.enumerated().map { StepLine(id: $0.offset + 1, text: $0.element.text) }
    }
}
