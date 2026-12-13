import Foundation
import JafatanCore
@testable import Jafatan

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

/// Faux service d'authentification : réponses programmables, appels comptés.
final class FakeAuthService: AuthService {
    var storedUser: AuthUser?
    var sendCodeError: AuthServiceError?
    var verifyError: AuthServiceError?
    var signOutError: AuthServiceError?
    /// Code accepté par `verify` ; tout autre code renvoie `invalidCode`.
    var validCode = "123456"
    var userOnVerify = AuthUser(id: UUID())

    private(set) var sentEmails: [String] = []
    private(set) var verifyCalls: [(email: String, code: String)] = []
    private(set) var signOutCount = 0

    init(storedUser: AuthUser? = nil) {
        self.storedUser = storedUser
    }

    func currentUser() async -> AuthUser? { storedUser }

    func sendCode(email: String) async throws {
        sentEmails.append(email)
        if let sendCodeError { throw sendCodeError }
    }

    func verify(email: String, code: String) async throws -> AuthUser {
        verifyCalls.append((email, code))
        if let verifyError { throw verifyError }
        guard code == validCode else { throw AuthServiceError.invalidCode }
        storedUser = userOnVerify
        return userOnVerify
    }

    func signOut() async throws {
        signOutCount += 1
        if let signOutError { throw signOutError }
        storedUser = nil
    }
}
