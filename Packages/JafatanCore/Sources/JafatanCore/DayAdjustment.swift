import Foundation

/// Un repas prévu restant dans la journée, candidat à l'ajustement.
public struct RemainingMeal: Equatable, Sendable {
    public let id: Int
    /// Calories d'une portion de sa recette (calculées en code).
    public let kcalPerServing: Double
    /// Portions actuelles.
    public let servings: Double
    /// Portions d'origine (base des ± 30 %).
    public let baseServings: Double

    public init(id: Int, kcalPerServing: Double, servings: Double, baseServings: Double) {
        self.id = id
        self.kcalPerServing = kcalPerServing
        self.servings = servings
        self.baseServings = baseServings
    }
}

/// Nouvelles portions d'un repas prévu (élément de `p_adjustments` de la fonction SQL `log_meal`).
public struct ServingsAdjustment: Codable, Equatable, Sendable {
    public let mealId: Int
    public let servings: Double

    public init(mealId: Int, servings: Double) {
        self.mealId = mealId
        self.servings = servings
    }

    enum CodingKeys: String, CodingKey {
        case mealId = "meal_id"
        case servings
    }
}

/// Ajustement des repas restants du jour après un repas noté (JAF-23). Calcul fait EN CODE,
/// jamais par l'IA (règle n°3).
///
/// Règles (garde-fous santé, voir la fiche Agent Coach sur les comportements à risque) :
/// - seuls les repas PRÉVUS du MÊME jour sont ajustés : jamais le lendemain, pas de compensation ;
/// - facteur f = (cible − consommé) / calories prévues des repas restants (portions d'origine),
///   borné à [0,7 ; 1,3] par repas : jamais plus de −30 % ou +30 % ;
/// - f est relevé si la journée passait sous le plancher calorique (`NutritionCalculator`) ;
/// - portions arrondies au quart, bornes arrondies VERS L'INTÉRIEUR, dans [0,25 ; 4] ;
/// - valeurs absurdes (NaN, kcal négatives, cible nulle) : aucun ajustement.
public enum DayAdjustment {
    /// Variation maximale d'un repas par rapport à ses portions d'origine.
    public static let maxChange = 0.30
    public static let servingStep = 0.25
    public static let minServings = 0.25
    public static let maxServings = 4.0
    /// Marge des arrondis (erreurs de virgule flottante).
    static let epsilon = 1e-9

    /// Nouvelles portions des repas restants (seulement ceux qui changent).
    public static func adjust(
        consumedKcal: Double,
        remaining: [RemainingMeal],
        targetKcal: Double,
        floorKcal: Double
    ) -> [ServingsAdjustment] {
        guard consumedKcal.isFinite, consumedKcal >= 0,
              targetKcal.isFinite, targetKcal > 0,
              floorKcal.isFinite, floorKcal >= 0,
              !remaining.isEmpty
        else { return [] }
        for meal in remaining {
            guard meal.kcalPerServing.isFinite, meal.kcalPerServing > 0,
                  meal.servings.isFinite, meal.servings > 0,
                  meal.baseServings.isFinite, meal.baseServings > 0
            else { return [] }
        }

        let plannedKcal = remaining.reduce(0.0) { $0 + $1.kcalPerServing * $1.baseServings }
        guard plannedKcal.isFinite, plannedKcal > 0 else { return [] }

        // Le plancher passe avant la cible : f n'est jamais assez bas pour faire passer la journée
        // sous le plancher.
        let factor = max((targetKcal - consumedKcal) / plannedKcal, (floorKcal - consumedKcal) / plannedKcal)

        func roundedServings(_ round: (Double) -> Double) -> [Double] {
            remaining.map { meal -> Double in
                guard let range = Self.bounds(base: meal.baseServings) else { return meal.servings }
                let wanted = round(factor * meal.baseServings / servingStep) * servingStep
                return min(range.max, max(range.min, wanted))
            }
        }
        func dayKcal(_ servings: [Double]) -> Double {
            consumedKcal + zip(remaining, servings).reduce(0.0) { $0 + $1.0.kcalPerServing * $1.1 }
        }

        var result = roundedServings { $0.rounded(.toNearestOrAwayFromZero) }
        if dayKcal(result) < floorKcal - epsilon {
            // L'arrondi au plus proche ferait passer sous le plancher : on arrondit au quart supérieur.
            result = roundedServings { ($0 - epsilon).rounded(.up) }
        }

        return zip(remaining, result).compactMap { meal, newServings -> ServingsAdjustment? in
            abs(newServings - meal.servings) < epsilon ? nil : ServingsAdjustment(mealId: meal.id, servings: newServings)
        }
    }

    /// Bornes d'un repas, arrondies au quart vers l'intérieur : [max(0,25 ; 70 %) ; min(4 ; 130 %)]
    /// des portions d'origine. `nil` si aucun quart de portion n'y tombe.
    public static func bounds(base: Double) -> (min: Double, max: Double)? {
        guard base.isFinite, base > 0 else { return nil }
        let low = max(minServings, base * (1 - maxChange))
        let high = min(maxServings, base * (1 + maxChange))
        let roundedLow = (low / servingStep - epsilon).rounded(.up) * servingStep
        let roundedHigh = (high / servingStep + epsilon).rounded(.down) * servingStep
        guard roundedLow <= roundedHigh else { return nil }
        return (min: roundedLow, max: roundedHigh)
    }

    // MARK: - Depuis le plan

    /// Calories déjà consommées le jour `day` : repas mangés (valeurs du journal si notés).
    public static func consumedKcal(on day: PlanDay, in plan: StoredMealPlan) throws -> Double {
        var total = 0.0
        for meal in plan.meals(on: day) where meal.status == .eaten {
            total += try MealPlanCalculator.countedValues(of: meal, in: plan).kcal
        }
        return total
    }

    /// Repas prévus du jour `day`, sauf `excluding` (le repas qu'on est en train de noter).
    public static func remainingMeals(
        on day: PlanDay,
        in plan: StoredMealPlan,
        excluding mealId: Int?
    ) throws -> [RemainingMeal] {
        try plan.meals(on: day).compactMap { meal -> RemainingMeal? in
            guard meal.status == .planned, let id = meal.id, id != mealId else { return nil }
            let values = try MealPlanCalculator.values(of: meal, in: plan)
            return RemainingMeal(
                id: id,
                kcalPerServing: values.kcal / meal.servings,
                servings: meal.servings,
                baseServings: meal.baseServings
            )
        }
    }

    /// Ajustements à envoyer avec le repas `meal` noté (`entry` : ce qui a été mangé, `nil` si
    /// sauté). Aucun ajustement si un calcul est impossible.
    public static func adjustments(
        logging meal: PlannedMeal,
        entry: MealLogEntry?,
        in plan: StoredMealPlan,
        targetKcal: Double,
        floorKcal: Double
    ) -> [ServingsAdjustment] {
        guard let consumed = try? consumedKcal(on: meal.date, in: plan),
              let remaining = try? remainingMeals(on: meal.date, in: plan, excluding: meal.id)
        else { return [] }
        return adjust(
            consumedKcal: consumed + (entry?.values.kcal ?? 0),
            remaining: remaining,
            targetKcal: targetKcal,
            floorKcal: floorKcal
        )
    }

    // MARK: - Message (bienveillant, jamais culpabilisant)

    public static let asPlannedMessage = "C'est noté, bravo ! Ta journée suit son cours."
    public static let lighterMessage = "C'est noté ! On allège un peu la suite de ta journée, sans te priver."
    public static let skippedRicherMessage = "Pas de souci, on ajuste tes prochains repas pour que tu gardes de l'énergie."
    public static let richerMessage = "C'est noté ! On étoffe un peu tes prochains repas pour que tu gardes de l'énergie."
    public static let skippedMessage = "Pas de souci, c'est noté. On continue ensemble !"
    public static let otherMessage = "C'est noté ! On continue ensemble, à ton rythme."

    /// Tous les messages possibles (pour les tests du ton).
    public static let allMessages = [
        asPlannedMessage, lighterMessage, skippedRicherMessage, richerMessage, skippedMessage, otherMessage,
    ]

    /// Message affiché après avoir noté un repas.
    public static func message(
        outcome: MealOutcome,
        adjustments: [ServingsAdjustment],
        remaining: [RemainingMeal]
    ) -> String {
        let before = Dictionary(remaining.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let delta = adjustments.reduce(0.0) { total, adjustment in
            guard let meal = before[adjustment.mealId] else { return total }
            return total + (adjustment.servings - meal.servings) * meal.kcalPerServing
        }
        if delta < -epsilon { return lighterMessage }
        if delta > epsilon { return outcome == .skipped ? skippedRicherMessage : richerMessage }
        switch outcome {
        case .asPlanned: return asPlannedMessage
        case .skipped: return skippedMessage
        case .other: return otherMessage
        }
    }
}
