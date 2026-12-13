import Foundation
import JafatanCore

/// Stockage en mémoire pour les tests.
final class InMemoryProfileStore: ProfileStore {
    var stored: UserProfile?
    var failOnSave = false
    private(set) var saveCount = 0

    struct SaveError: Error {}

    init(stored: UserProfile? = nil) {
        self.stored = stored
    }

    func load() throws -> UserProfile? { stored }

    func save(_ profile: UserProfile) throws {
        if failOnSave { throw SaveError() }
        saveCount += 1
        stored = profile
    }

    func delete() throws { stored = nil }
}

enum Fixtures {
    static func profile(goal: Goal = .loseWeight, pace: Pace = .moderate) -> UserProfile {
        // Valeurs dans les bornes : ne peut pas échouer.
        let body = try! BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate)
        return UserProfile(body: body, goal: goal, pace: pace)
    }
}
