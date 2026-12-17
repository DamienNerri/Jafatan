import Foundation
import JafatanCore

/// État du questionnaire de profil. La validation s'appuie sur les bornes de `BodyProfile`, `FoodPreferences`
/// et `SportPreferences`.
@MainActor
final class OnboardingViewModel: ObservableObject {

    enum Step: Int, CaseIterable {
        case aboutYou
        case measurements
        case activity
        case goal
        case pace
        case foodDiet
        case foodCooking
        case sportLevel
        case sportWeek
        case summary

        var title: String {
            switch self {
            case .aboutYou: return "Faisons connaissance"
            case .measurements: return "Tes mensurations"
            case .activity: return "Ton quotidien"
            case .goal: return "Ton objectif"
            case .pace: return "Ton rythme"
            case .foodDiet: return "Ce que tu manges"
            case .foodCooking: return "Ta cuisine"
            case .sportLevel: return "Ton niveau sportif"
            case .sportWeek: return "Ta semaine sportive"
            case .summary: return "Tes cibles du jour"
            }
        }
    }

    @Published private(set) var step: Step = .aboutYou
    @Published private(set) var errorMessage: String?

    @Published var sex: Sex?
    @Published var ageText = ""
    @Published var weightText = ""
    @Published var heightText = ""
    @Published var activity: ActivityLevel?
    @Published var goal: Goal?
    @Published var pace: Pace?
    /// Préférences alimentaires (écrans `foodDiet` et `foodCooking`).
    let food: FoodPreferencesViewModel
    /// Préférences sport (écrans `sportLevel` et `sportWeek`).
    let sport: SportPreferencesViewModel

    /// Enregistre le profil sur l'iPhone ; l'envoi au serveur se fait ensuite, sans bloquer.
    private let save: (UserProfile) throws -> Void
    /// Profil modifié (`nil` au premier questionnaire) : son ajustement du bilan hebdomadaire est
    /// gardé tant que l'objectif et l'allure ne changent pas (JAF-30).
    private let existing: UserProfile?

    init(save: @escaping (UserProfile) throws -> Void, existing: UserProfile? = nil) {
        self.save = save
        self.existing = existing
        self.food = FoodPreferencesViewModel(existing: existing?.food)
        self.sport = SportPreferencesViewModel(existing: existing?.sport)
        if let existing {
            sex = existing.body.sex
            ageText = String(existing.body.ageYears)
            weightText = NumberInput.format(existing.body.weightKg)
            heightText = NumberInput.format(existing.body.heightCm)
            activity = existing.body.activity
            goal = existing.goal
            pace = existing.pace
        }
    }

    // MARK: - Navigation

    var isFirstStep: Bool { step == Step.allCases.first }
    var isLastStep: Bool { step == Step.allCases.last }

    /// Avancement de 0 à 1 pour la barre de progression.
    var progress: Double {
        Double(step.rawValue + 1) / Double(Step.allCases.count)
    }

    /// Passe à l'écran suivant si l'écran courant est valide, sinon affiche l'erreur.
    func next() {
        if let error = validationError(for: step) {
            errorMessage = error
            return
        }
        errorMessage = nil
        if let nextStep = Step(rawValue: step.rawValue + 1) {
            step = nextStep
        }
    }

    func back() {
        errorMessage = nil
        if let previous = Step(rawValue: step.rawValue - 1) {
            step = previous
        }
    }

    // MARK: - Validation

    /// Message d'erreur clair pour un écran, ou `nil` s'il est valide.
    func validationError(for step: Step) -> String? {
        switch step {
        case .aboutYou:
            guard sex != nil else { return "Choisis ton sexe : il sert à calculer ton métabolisme." }
            guard let age = NumberInput.integer(ageText) else { return "Indique ton âge en années, par exemple 30." }
            let range = BodyProfile.ageRangeYears
            guard range.contains(age) else {
                return "Ton âge doit être entre \(range.lowerBound) et \(range.upperBound) ans : Jafatan est réservé aux adultes."
            }
            return nil
        case .measurements:
            guard let weight = NumberInput.decimal(weightText) else { return "Indique ton poids en kg, par exemple 72,5." }
            let weightRange = BodyProfile.weightRangeKg
            guard weightRange.contains(weight) else {
                return "Ton poids doit être entre \(Int(weightRange.lowerBound)) et \(Int(weightRange.upperBound)) kg."
            }
            guard let height = NumberInput.decimal(heightText) else { return "Indique ta taille en cm, par exemple 178." }
            let heightRange = BodyProfile.heightRangeCm
            guard heightRange.contains(height) else {
                return "Ta taille doit être entre \(Int(heightRange.lowerBound)) et \(Int(heightRange.upperBound)) cm."
            }
            return nil
        case .activity:
            return activity == nil ? "Choisis le niveau qui ressemble le plus à tes journées." : nil
        case .goal:
            return goal == nil ? "Choisis ton objectif pour qu'on t'accompagne au mieux." : nil
        case .pace:
            return pace == nil ? "Choisis ton rythme, tu pourras le changer quand tu veux." : nil
        case .foodDiet:
            return food.dietStepError
        case .foodCooking:
            return food.cookingStepError
        case .sportLevel:
            return sport.levelStepError
        case .sportWeek:
            return sport.weekStepError
        case .summary:
            return nil
        }
    }

    // MARK: - Résultat

    /// Profil complet, ou `nil` si une réponse manque ou sort des bornes.
    var profile: UserProfile? {
        guard let sex, let activity, let goal, let pace,
              let age = NumberInput.integer(ageText),
              let weight = NumberInput.decimal(weightText),
              let height = NumberInput.decimal(heightText),
              let body = try? BodyProfile(weightKg: weight, heightCm: height, ageYears: age, sex: sex, activity: activity),
              let foodPreferences = food.preferences,
              let sportPreferences = sport.preferences
        else { return nil }
        return UserProfile(
            body: body,
            goal: goal,
            pace: pace,
            food: foodPreferences,
            sport: sportPreferences,
            calorieAdjustmentKcal: existing?.calorieAdjustmentKept(goal: goal, pace: pace) ?? 0
        )
    }

    /// Cibles affichées au récapitulatif, calculées par `NutritionCalculator`.
    var targets: NutritionTargets? { profile?.targets }

    /// Enregistre le profil. Renvoie le profil enregistré, ou `nil` en cas d'échec (message dans `errorMessage`).
    @discardableResult
    func finish() -> UserProfile? {
        guard let profile else {
            errorMessage = "Il manque une info : reviens en arrière pour compléter ton profil."
            return nil
        }
        do {
            try save(profile)
            errorMessage = nil
            return profile
        } catch {
            errorMessage = "Oups, impossible d'enregistrer ton profil. Réessaie !"
            return nil
        }
    }
}
