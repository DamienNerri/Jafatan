/// Profil complet saisi dans le questionnaire : physique, objectif et vitesse.
public struct UserProfile: Codable, Equatable, Sendable {
    public let body: BodyProfile
    public let goal: Goal
    public let pace: Pace

    public init(body: BodyProfile, goal: Goal, pace: Pace) {
        self.body = body
        self.goal = goal
        self.pace = pace
    }

    /// Cibles quotidiennes calculées par `NutritionCalculator`.
    public var targets: NutritionTargets {
        NutritionCalculator.targets(body, goal: goal, pace: pace)
    }
}
