import Foundation
import JafatanCore

/// État du formulaire des préférences alimentaires (questionnaire et écran d'édition).
/// La validation s'appuie sur les bornes de `FoodPreferences` (JafatanCore).
@MainActor
final class FoodPreferencesViewModel: ObservableObject {
    @Published var diet: Diet = .omnivore
    @Published private(set) var refusedFoods: [String] = []
    /// Saisie en cours dans le champ « aliment refusé ».
    @Published var newRefusedFood = ""
    @Published var allergens: Set<Allergen> = []
    @Published var otherIntolerances = ""
    /// Valeurs par défaut à la première saisie : 30 min, 3 repas.
    @Published var maxCookingMinutes = 30
    @Published var budget: Budget = .normal
    @Published var batchCooking = false
    @Published var mealsPerDay = 3
    /// Erreur de l'enregistrement.
    @Published private(set) var errorMessage: String?
    /// Erreur de l'ajout d'un aliment refusé, affichée sous le champ.
    @Published private(set) var refusedFoodError: String?

    /// Enregistre les préférences (sur l'iPhone ; la synchro existante les envoie ensuite).
    private let save: (FoodPreferences) throws -> Void

    init(existing: FoodPreferences? = nil, save: @escaping (FoodPreferences) throws -> Void = { _ in }) {
        self.save = save
        if let existing {
            diet = existing.diet
            refusedFoods = existing.refusedFoods
            allergens = Set(existing.allergens)
            otherIntolerances = existing.otherIntolerances
            maxCookingMinutes = existing.maxCookingMinutes
            budget = existing.budget
            batchCooking = existing.batchCooking
            mealsPerDay = existing.mealsPerDay
        }
    }

    // MARK: - Saisie

    /// Ajoute l'aliment saisi. Vide : ignoré ; déjà présent : champ simplement vidé.
    func addRefusedFood() {
        let candidate = newRefusedFood.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        guard candidate.count <= FoodPreferences.maxRefusedFoodLength else {
            refusedFoodError = Self.message(for: .refusedFoodTooLong)
            return
        }
        let merged = FoodPreferences.normalizedFoods(refusedFoods + [candidate])
        guard merged.count <= FoodPreferences.maxRefusedFoods else {
            refusedFoodError = Self.message(for: .tooManyRefusedFoods)
            return
        }
        refusedFoods = merged
        newRefusedFood = ""
        refusedFoodError = nil
    }

    func removeRefusedFood(_ food: String) {
        refusedFoods.removeAll { $0 == food }
        refusedFoodError = nil
    }

    func toggle(_ allergen: Allergen) {
        if allergens.contains(allergen) {
            allergens.remove(allergen)
        } else {
            allergens.insert(allergen)
        }
    }

    // MARK: - Validation

    /// Préférences complètes, ou `nil` si une valeur sort des bornes.
    var preferences: FoodPreferences? { try? build() }

    /// Erreur de validation courante, ou `nil`.
    var validationError: FoodPreferencesError? {
        do {
            _ = try build()
            return nil
        } catch let error as FoodPreferencesError {
            return error
        } catch {
            return nil
        }
    }

    /// Message pour l'écran « régime, allergies, refus » du questionnaire.
    var dietStepError: String? {
        switch validationError {
        case .otherIntolerancesTooLong?, .refusedFoodTooLong?, .tooManyRefusedFoods?:
            return validationError.map(Self.message(for:))
        default:
            return nil
        }
    }

    /// Message pour l'écran « temps, budget, repas » du questionnaire.
    var cookingStepError: String? {
        switch validationError {
        case .mealsPerDayOutOfRange?, .cookingTimeOutOfRange?:
            return validationError.map(Self.message(for:))
        default:
            return nil
        }
    }

    /// Message clair, en tutoiement, pour chaque erreur.
    static func message(for error: FoodPreferencesError) -> String {
        switch error {
        case .mealsPerDayOutOfRange:
            let range = FoodPreferences.mealsPerDayRange
            return "Choisis entre \(range.lowerBound) et \(range.upperBound) repas par jour."
        case .cookingTimeOutOfRange:
            let range = FoodPreferences.cookingMinutesRange
            return "Ton temps de cuisine doit être entre \(range.lowerBound) et \(range.upperBound) minutes par repas."
        case .otherIntolerancesTooLong:
            return "Résume tes autres intolérances en \(FoodPreferences.maxOtherIntolerancesLength) caractères maximum."
        case .refusedFoodTooLong:
            return "Un aliment refusé tient en \(FoodPreferences.maxRefusedFoodLength) caractères maximum."
        case .tooManyRefusedFoods:
            return "Tu peux refuser jusqu'à \(FoodPreferences.maxRefusedFoods) aliments : garde l'essentiel !"
        }
    }

    // MARK: - Enregistrement

    /// Enregistre les préférences. Renvoie les préférences enregistrées, ou `nil` (message dans `errorMessage`).
    @discardableResult
    func submit() -> FoodPreferences? {
        let preferences: FoodPreferences
        do {
            preferences = try build()
        } catch let error as FoodPreferencesError {
            errorMessage = Self.message(for: error)
            return nil
        } catch {
            errorMessage = "Oups, une valeur n'est pas valide. Vérifie tes réponses."
            return nil
        }
        do {
            try save(preferences)
            errorMessage = nil
            return preferences
        } catch {
            errorMessage = "Oups, impossible d'enregistrer tes préférences. Réessaie !"
            return nil
        }
    }

    private func build() throws -> FoodPreferences {
        try FoodPreferences(
            diet: diet,
            refusedFoods: refusedFoods,
            allergens: Array(allergens),
            otherIntolerances: otherIntolerances,
            maxCookingMinutes: maxCookingMinutes,
            budget: budget,
            batchCooking: batchCooking,
            mealsPerDay: mealsPerDay
        )
    }
}
