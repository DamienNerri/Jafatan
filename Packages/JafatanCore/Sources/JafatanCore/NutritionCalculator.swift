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

    /// Plancher journalier d'un plan de repas : le plancher du sexe, quel que soit l'objectif. Le
    /// métabolisme de base n'est plus un plancher (validé par Damien, JAF-48). Même règle que `dailyCalorieFloor`
    /// côté serveur (`supabase/functions/_shared/nutrition/targets.ts`).
    public static func dailyCalorieFloor(_ profile: BodyProfile, goal: Goal) -> Double {
        minimumCalories(for: profile.sex)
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

    /// Calories cibles quotidiennes. En perte de poids, jamais sous le plancher du sexe.
    public static func targetCalories(_ profile: BodyProfile, goal: Goal, pace: Pace) -> Double {
        let tdee = totalDailyEnergyExpenditure(profile)
        let target = tdee * (1 + adjustment(goal: goal, pace: pace))
        switch goal {
        case .loseWeight:
            return max(target, dailyCalorieFloor(profile, goal: goal))
        case .gainMass:
            return target
        }
    }

    /// Cibles complètes : calories et macros.
    /// Protéines : 2,0 g/kg en perte, 1,8 g/kg en prise de masse, sur `proteinReferenceWeightKg`. Lipides : 25 % des calories. Glucides : le reste.
    public static func targets(_ profile: BodyProfile, goal: Goal, pace: Pace) -> NutritionTargets {
        macros(calories: targetCalories(profile, goal: goal, pace: pace).rounded(), profile: profile, goal: goal)
    }

    // MARK: - Ajustement du bilan hebdomadaire (JAF-30)
    //
    // Garde-fous AJOUTÉS (aucun garde-fou existant n'est modifié) : vitesses maximales, pas et
    // ajustement cumulé bornés, plafonds. Le plancher (`dailyCalorieFloor`) gagne toujours.

    /// Perte maximale acceptée : 1 % du poids par semaine.
    public static let maxWeeklyLossRatio = 0.01
    /// Prise maximale acceptée : 0,5 % du poids par semaine.
    public static let maxWeeklyGainRatio = 0.005
    /// Énergie d'un kilo de poids corporel, en kcal.
    public static let kcalPerKg = 7700.0
    /// Ajustement cumulé maximal, en kcal par jour (dans les deux sens).
    public static let maxCalorieAdjustmentKcal = 300
    /// En prise de masse, les calories ajustées ne dépassent jamais la dépense × 1,15.
    public static let maxGainCaloriesFactor = 1.15

    /// Vitesse visée, en kg par semaine (négative en perte) : (cible − dépense) × 7 / 7700.
    public static func targetWeeklyChangeKg(_ profile: BodyProfile, goal: Goal, pace: Pace) -> Double {
        (targetCalories(profile, goal: goal, pace: pace) - totalDailyEnergyExpenditure(profile)) * 7 / kcalPerKg
    }

    /// Vitesse maximale acceptée, en kg par semaine (valeur positive) : 1 % du poids en perte,
    /// 0,5 % en prise de masse.
    public static func maxWeeklyChangeKg(_ profile: BodyProfile, goal: Goal) -> Double {
        switch goal {
        case .loseWeight: return profile.weightKg * maxWeeklyLossRatio
        case .gainMass: return profile.weightKg * maxWeeklyGainRatio
        }
    }

    /// Ajustement ramené dans [−300 ; +300] kcal.
    public static func clampedAdjustment(_ kcal: Int) -> Int {
        min(max(kcal, -maxCalorieAdjustmentKcal), maxCalorieAdjustmentKcal)
    }

    /// Calories cibles avec l'ajustement du bilan hebdomadaire.
    ///
    /// Ajustement nul : exactement `targetCalories`. Sinon : cible + ajustement (borné à ±300),
    /// jamais au-dessus de la dépense en perte ni de la dépense × 1,15 en prise de masse, et
    /// JAMAIS sous `dailyCalorieFloor` (le plancher gagne toujours).
    public static func adjustedCalories(_ profile: BodyProfile, goal: Goal, pace: Pace, adjustmentKcal: Int) -> Double {
        let base = targetCalories(profile, goal: goal, pace: pace)
        let adjustment = clampedAdjustment(adjustmentKcal)
        guard adjustment != 0 else { return base }
        let tdee = totalDailyEnergyExpenditure(profile)
        let ceiling: Double
        switch goal {
        case .loseWeight: ceiling = tdee
        case .gainMass: ceiling = tdee * maxGainCaloriesFactor
        }
        let adjusted = min(base + Double(adjustment), ceiling)
        return max(adjusted, dailyCalorieFloor(profile, goal: goal))
    }

    /// Cibles complètes avec l'ajustement du bilan hebdomadaire (mêmes règles de macros que `targets`).
    public static func targets(_ profile: BodyProfile, goal: Goal, pace: Pace, adjustmentKcal: Int) -> NutritionTargets {
        let calories = adjustedCalories(profile, goal: goal, pace: pace, adjustmentKcal: adjustmentKcal).rounded()
        return macros(calories: calories, profile: profile, goal: goal)
    }

    /// IMC au-delà duquel le poids ne compte plus dans la cible de protéines.
    public static let proteinReferenceBMI = 25.0

    /// Poids de référence des protéines : le poids réel, plafonné à celui d'un IMC de 25. Sans ce
    /// plafond, la cible serait bien trop haute pour une personne en surpoids (JAF-48).
    public static func proteinReferenceWeightKg(_ profile: BodyProfile) -> Double {
        let heightM = profile.heightCm / 100
        return min(profile.weightKg, proteinReferenceBMI * heightM * heightM)
    }

    /// Macros pour des calories déjà arrondies.
    static func macros(calories: Double, profile: BodyProfile, goal: Goal) -> NutritionTargets {
        let proteinPerKg = goal == .loseWeight ? 2.0 : 1.8
        let protein = (proteinReferenceWeightKg(profile) * proteinPerKg).rounded()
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
