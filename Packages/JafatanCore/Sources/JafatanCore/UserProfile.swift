/// Profil complet saisi dans le questionnaire : physique, objectif, vitesse et préférences alimentaires.
public struct UserProfile: Codable, Equatable, Sendable {
    public let body: BodyProfile
    public let goal: Goal
    public let pace: Pace
    /// Préférences alimentaires ; `nil` tant qu'elles n'ont pas été remplies.
    /// Absentes des anciens caches : le décodage synthétisé les lit avec `decodeIfPresent`.
    public let food: FoodPreferences?

    public init(body: BodyProfile, goal: Goal, pace: Pace, food: FoodPreferences? = nil) {
        self.body = body
        self.goal = goal
        self.pace = pace
        self.food = food
    }

    /// Le même profil avec d'autres préférences alimentaires.
    public func with(food: FoodPreferences?) -> UserProfile {
        UserProfile(body: body, goal: goal, pace: pace, food: food)
    }

    /// Cibles quotidiennes calculées par `NutritionCalculator`.
    public var targets: NutritionTargets {
        NutritionCalculator.targets(body, goal: goal, pace: pace)
    }
}
