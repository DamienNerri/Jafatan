/// Profil complet saisi dans le questionnaire : physique, objectif, vitesse, préférences alimentaires et sport.
public struct UserProfile: Codable, Equatable, Sendable {
    public let body: BodyProfile
    public let goal: Goal
    public let pace: Pace
    /// Préférences alimentaires ; `nil` tant qu'elles n'ont pas été remplies.
    /// Absentes des anciens caches : le décodage synthétisé les lit avec `decodeIfPresent`.
    public let food: FoodPreferences?
    /// Préférences sport ; `nil` tant qu'elles n'ont pas été remplies (même décodage tolérant).
    public let sport: SportPreferences?
    /// Ajustement calorique du bilan hebdomadaire (JAF-30), borné à [−300 ; +300] kcal.
    /// Écrit uniquement par le serveur (fonction `weekly-review`), jamais envoyé par l'app ;
    /// absent des anciens caches : 0.
    public let calorieAdjustmentKcal: Int

    public init(
        body: BodyProfile,
        goal: Goal,
        pace: Pace,
        food: FoodPreferences? = nil,
        sport: SportPreferences? = nil,
        calorieAdjustmentKcal: Int = 0
    ) {
        self.body = body
        self.goal = goal
        self.pace = pace
        self.food = food
        self.sport = sport
        self.calorieAdjustmentKcal = NutritionCalculator.clampedAdjustment(calorieAdjustmentKcal)
    }

    enum CodingKeys: String, CodingKey {
        case body, goal, pace, food, sport, calorieAdjustmentKcal
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            body: try container.decode(BodyProfile.self, forKey: .body),
            goal: try container.decode(Goal.self, forKey: .goal),
            pace: try container.decode(Pace.self, forKey: .pace),
            food: try container.decodeIfPresent(FoodPreferences.self, forKey: .food),
            sport: try container.decodeIfPresent(SportPreferences.self, forKey: .sport),
            calorieAdjustmentKcal: try container.decodeIfPresent(Int.self, forKey: .calorieAdjustmentKcal) ?? 0
        )
    }

    /// Le même profil avec d'autres préférences alimentaires.
    public func with(food: FoodPreferences?) -> UserProfile {
        UserProfile(body: body, goal: goal, pace: pace, food: food, sport: sport, calorieAdjustmentKcal: calorieAdjustmentKcal)
    }

    /// Le même profil avec d'autres préférences sport.
    public func with(sport: SportPreferences?) -> UserProfile {
        UserProfile(body: body, goal: goal, pace: pace, food: food, sport: sport, calorieAdjustmentKcal: calorieAdjustmentKcal)
    }

    /// Ajustement à garder pour un profil modifié : remis à 0 quand l'objectif ou l'allure change
    /// (même règle que le trigger SQL `profiles_reset_calorie_adjustment`).
    public func calorieAdjustmentKept(goal newGoal: Goal, pace newPace: Pace) -> Int {
        newGoal == goal && newPace == pace ? calorieAdjustmentKcal : 0
    }

    /// Cibles quotidiennes calculées par `NutritionCalculator`, ajustement du bilan hebdomadaire compris.
    public var targets: NutritionTargets {
        NutritionCalculator.targets(body, goal: goal, pace: pace, adjustmentKcal: calorieAdjustmentKcal)
    }
}
