/// Cibles nutritionnelles quotidiennes.
public struct NutritionTargets: Codable, Equatable, Sendable {
    public let calories: Int
    public let proteinG: Int
    public let carbsG: Int
    public let fatG: Int
}

/// Calculs nutritionnels de Jafatan. Ces calculs sont faits en code, jamais par l'IA.
public enum NutritionCalculator {

    // MARK: - Garde-fous santé (ne pas abaisser sans ticket validé par Damien)

    /// Plancher calorique absolu par sexe, en kcal par jour.
    public static func minimumCalories(for sex: Sex) -> Double {
        switch sex {
        case .male: return 1500
        case .female: return 1200
        }
    }

    /// Plancher journalier d'un plan de repas : en perte de poids, jamais sous le métabolisme de base
    /// ni sous le plancher du sexe ; sinon le plancher du sexe. Même règle que `dailyCalorieFloor`
    /// côté serveur (`supabase/functions/_shared/nutrition/targets.ts`).
    public static func dailyCalorieFloor(_ profile: BodyProfile, goal: Goal) -> Double {
        switch goal {
        case .loseWeight:
            return max(basalMetabolicRate(profile), minimumCalories(for: profile.sex))
        case .gainMass:
            return minimumCalories(for: profile.sex)
        }
    }

    /// Ajustement appliqué à la dépense quotidienne selon l'objectif et la vitesse.
    /// Perte : déficit de 10 à 20 %. Prise de masse : surplus de 5 à 15 %.
    public static func adjustment(goal: Goal, pace: Pace) -> Double {
        switch (goal, pace) {
        case (.loseWeight, .slow): return -0.10
        case (.loseWeight, .moderate): return -0.15
        case (.loseWeight, .fast): return -0.20
        case (.gainMass, .slow): return 0.05
        case (.gainMass, .moderate): return 0.10
        case (.gainMass, .fast): return 0.15
        }
    }

    // MARK: - Calculs

    /// Métabolisme de base (formule de Mifflin-St Jeor), en kcal par jour.
    public static func basalMetabolicRate(_ profile: BodyProfile) -> Double {
        let base = 10 * profile.weightKg + 6.25 * profile.heightCm - 5 * Double(profile.ageYears)
        switch profile.sex {
        case .male: return base + 5
        case .female: return base - 161
        }
    }

    /// Dépense énergétique quotidienne totale, en kcal par jour.
    public static func totalDailyEnergyExpenditure(_ profile: BodyProfile) -> Double {
        basalMetabolicRate(profile) * profile.activity.factor
    }

    /// Calories cibles quotidiennes. En perte de poids, jamais sous le métabolisme de base ni sous le plancher du sexe.
    public static func targetCalories(_ profile: BodyProfile, goal: Goal, pace: Pace) -> Double {
        let tdee = totalDailyEnergyExpenditure(profile)
        let target = tdee * (1 + adjustment(goal: goal, pace: pace))
        switch goal {
        case .loseWeight:
            let floor = max(basalMetabolicRate(profile), minimumCalories(for: profile.sex))
            return max(target, floor)
        case .gainMass:
            return target
        }
    }

    /// Cibles complètes : calories et macros.
    /// Protéines : 2,0 g/kg en perte, 1,8 g/kg en prise de masse. Lipides : 25 % des calories. Glucides : le reste.
    public static func targets(_ profile: BodyProfile, goal: Goal, pace: Pace) -> NutritionTargets {
        let calories = targetCalories(profile, goal: goal, pace: pace).rounded()
        let proteinPerKg = goal == .loseWeight ? 2.0 : 1.8
        let protein = (profile.weightKg * proteinPerKg).rounded()
        let fat = (calories * 0.25 / 9).rounded()
        let carbs = max(0, ((calories - protein * 4 - fat * 9) / 4).rounded())
        return NutritionTargets(
            calories: Int(calories),
            proteinG: Int(protein),
            carbsG: Int(carbs),
            fatG: Int(fat)
        )
    }
}
