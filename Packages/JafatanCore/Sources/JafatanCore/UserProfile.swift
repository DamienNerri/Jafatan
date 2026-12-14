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

    public init(body: BodyProfile, goal: Goal, pace: Pace, food: FoodPreferences? = nil, sport: SportPreferences? = nil) {
        self.body = body
        self.goal = goal
        self.pace = pace
        self.food = food
        self.sport = sport
    }

    /// Le même profil avec d'autres préférences alimentaires.
    public func with(food: FoodPreferences?) -> UserProfile {
        UserProfile(body: body, goal: goal, pace: pace, food: food, sport: sport)
    }

    /// Le même profil avec d'autres préférences sport.
    public func with(sport: SportPreferences?) -> UserProfile {
        UserProfile(body: body, goal: goal, pace: pace, food: food, sport: sport)
    }

    /// Cibles quotidiennes calculées par `NutritionCalculator`.
    public var targets: NutritionTargets {
        NutritionCalculator.targets(body, goal: goal, pace: pace)
    }
}
