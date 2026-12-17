import Foundation
import JafatanCore

/// État de la feuille « Noter ce repas » (JAF-23) : « Mangé comme prévu », « Autre chose »
/// (aliment Ciqual + quantité, ou recette favorite + portions) ou « Sauté ».
///
/// Les valeurs de l'entrée du journal et les nouvelles portions des repas restants du jour sont
/// calculées EN CODE (`MealLogEntry`, `DayAdjustment`), jamais par l'IA. Hors ligne, rien n'est
/// enregistré ni modifié : un message invite à réessayer.
@MainActor
final class MealLogViewModel: ObservableObject {
    /// Ce qui a été choisi pour « Autre chose ».
    enum Choice: Equatable {
        case food(Food)
        case favorite(Recipe)

        var title: String {
            switch self {
            case .food(let food): return food.name
            case .favorite(let recipe): return recipe.title
            }
        }
    }

    static let minQueryLength = 2
    static let noResultMessage = "Aucun aliment trouvé. Essaie un autre mot !"
    static let chooseMessage = "Choisis un aliment ou une recette favorite."
    /// Unités proposées pour un aliment.
    static let units: [IngredientUnit] = [.g, .ml, .piece]

    let meal: PlannedMeal
    let mealTitle: String

    @Published var query = ""
    @Published private(set) var results: [Food] = []
    @Published private(set) var isSearching = false
    @Published private(set) var searchMessage: String?
    @Published var choice: Choice?
    @Published var quantityText = ""
    @Published var unit: IngredientUnit = .g
    @Published var servingsText = "1"
    @Published private(set) var isSaving = false
    @Published private(set) var errorMessage: String?
    /// Message bienveillant affiché après l'enregistrement.
    @Published private(set) var confirmation: String?

    private let plan: StoredMealPlan
    private let favorites: FavoriteRecipes?
    private let service: MealLogService?
    private let targetKcal: Double
    private let floorKcal: Double
    private let onLogged: (String) async -> Void

    init(
        meal: PlannedMeal,
        mealTitle: String,
        plan: StoredMealPlan,
        favorites: FavoriteRecipes?,
        service: MealLogService?,
        targetKcal: Double,
        floorKcal: Double,
        onLogged: @escaping (String) async -> Void = { _ in }
    ) {
        self.meal = meal
        self.mealTitle = mealTitle
        self.plan = plan
        self.favorites = favorites
        self.service = service
        self.targetKcal = targetKcal
        self.floorKcal = floorKcal
        self.onLogged = onLogged
    }

    /// Recettes favorites proposées pour « Autre chose ».
    var favoriteRecipes: [Recipe] { favorites?.recipes ?? [] }

    // MARK: - Recherche d'aliments

    /// Cherche les aliments dont le nom contient le texte saisi (2 caractères au moins).
    func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= Self.minQueryLength else {
            results = []
            searchMessage = nil
            return
        }
        guard let service else {
            searchMessage = MealPlanServiceError.network.message
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await service.searchFoods(text)
            // Une réponse tardive à une ancienne saisie n'écrase pas la recherche en cours.
            guard text == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            results = found
            searchMessage = found.isEmpty ? Self.noResultMessage : nil
        } catch {
            searchMessage = (error as? MealPlanServiceError ?? .unknown).message
        }
    }

    func choose(_ choice: Choice) {
        self.choice = choice
        errorMessage = nil
        if case .food(let food) = choice, unit == .piece, food.unitWeightG == nil {
            unit = .g
        }
    }

    /// Unités possibles pour l'aliment choisi (la pièce seulement s'il a un poids unitaire, le
    /// volume seulement s'il a une densité).
    var availableUnits: [IngredientUnit] {
        guard case .food(let food) = choice else { return Self.units }
        return Self.units.filter { unit in
            switch unit {
            case .piece: return food.unitWeightG != nil
            case .ml: return food.densityGPerMl != nil
            default: return true
            }
        }
    }

    /// Aperçu des valeurs de « Autre chose », calculé en code (`nil` si la saisie est incomplète).
    var preview: NutritionValues? {
        try? otherEntry().values
    }

    // MARK: - Enregistrement

    /// Note le repas, ajuste les repas restants du jour et prévient le plan. Renvoie `true` si c'est
    /// enregistré. Ignoré si un enregistrement est déjà en cours (double tap) ou si le repas n'est
    /// plus prévu.
    @discardableResult
    func save(_ outcome: MealOutcome) async -> Bool {
        guard !isSaving, meal.isLoggable, let mealId = meal.id else { return false }
        errorMessage = nil

        let entry: MealLogEntry?
        do {
            switch outcome {
            case .asPlanned: entry = try MealLogEntry.asPlanned(meal, in: plan)
            case .other: entry = try otherEntry()
            case .skipped: entry = nil
            }
        } catch let error as MealLogError {
            errorMessage = error.errorDescription
            return false
        } catch {
            errorMessage = Self.chooseMessage
            return false
        }

        let remaining = (try? DayAdjustment.remainingMeals(on: meal.date, in: plan, excluding: mealId)) ?? []
        let adjustments = DayAdjustment.adjustments(
            logging: meal, entry: entry, in: plan, targetKcal: targetKcal, floorKcal: floorKcal
        )
        let message = DayAdjustment.message(outcome: outcome, adjustments: adjustments, remaining: remaining)

        guard let service else {
            errorMessage = MealPlanServiceError.network.message
            return false
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await service.log(mealId: mealId, outcome: outcome, entry: entry, adjustments: adjustments)
        } catch {
            errorMessage = (error as? MealPlanServiceError ?? .unknown).message
            return false
        }
        confirmation = message
        await onLogged(message)
        return true
    }

    /// Entrée « Autre chose » depuis la saisie.
    private func otherEntry() throws -> MealLogEntry {
        switch choice {
        case .food(let food):
            guard let quantity = NumberInput.decimal(quantityText) else { throw MealLogError.invalidQuantity }
            return try MealLogEntry.food(food, quantity: quantity, unit: unit)
        case .favorite(let recipe):
            guard let servings = NumberInput.decimal(servingsText) else { throw MealLogError.invalidServings }
            return try MealLogEntry.recipe(recipe, foods: favorites?.foodsById ?? [:], servings: servings)
        case nil:
            throw ChoiceMissing()
        }
    }

    private struct ChoiceMissing: Error {}
}
