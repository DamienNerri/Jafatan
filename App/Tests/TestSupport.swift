import Foundation
import JafatanCore
@testable import Jafatan

/// Stockage local en mémoire pour les tests.
final class InMemoryProfileStore: ProfileStore {
    var stored: CachedProfile?
    var failOnSave = false
    private(set) var saveCount = 0

    struct SaveError: Error {}

    init(stored: CachedProfile? = nil) {
        self.stored = stored
    }

    func load() throws -> CachedProfile? { stored }

    func save(_ cached: CachedProfile) throws {
        if failOnSave { throw SaveError() }
        saveCount += 1
        stored = cached
    }

    func delete() throws { stored = nil }
}

/// Faux serveur `profiles` : ligne programmable, panne réseau simulée, appels comptés.
final class FakeRemoteProfileStore: RemoteProfileStore {
    /// Ligne « en base ».
    var row: ProfileRow?
    /// Simule l'absence de réseau : chaque appel lève `URLError(.notConnectedToInternet)`.
    var isOffline = false
    /// Horodatage renvoyé par le serveur à chaque écriture.
    var serverNow = Date(timeIntervalSince1970: 1_800_000_000)
    /// Exécuté pendant `fetch`, avant la réponse : simule une modification locale pendant un appel lent.
    var duringFetch: (() -> Void)?

    private(set) var fetchCount = 0
    private(set) var upsertCount = 0
    private(set) var upsertedRows: [ProfileRow] = []

    init(row: ProfileRow? = nil) {
        self.row = row
    }

    func fetch(userId: UUID) async throws -> ProfileRow? {
        fetchCount += 1
        duringFetch?()
        if isOffline { throw URLError(.notConnectedToInternet) }
        guard let row, row.id == userId else { return nil }
        return row
    }

    func upsert(_ row: ProfileRow) async throws -> ProfileRow {
        upsertCount += 1
        if isOffline { throw URLError(.notConnectedToInternet) }
        upsertedRows.append(row)
        let saved = ProfileRow(
            id: row.id,
            weightKg: row.weightKg,
            heightCm: row.heightCm,
            ageYears: row.ageYears,
            sex: row.sex,
            activity: row.activity,
            goal: row.goal,
            pace: row.pace,
            // Comme le serveur : sans préférences envoyées, la colonne garde sa valeur (même illisible).
            foodPreferencesColumn: Self.kept(sent: row.foodPreferences, stored: self.row?.foodPreferences),
            sportPreferencesColumn: Self.kept(sent: row.sportPreferences, stored: self.row?.sportPreferences),
            updatedAt: serverNow
        )
        self.row = saved
        return saved
    }

    /// Colonne après écriture : la valeur envoyée si le bloc est rempli, sinon la valeur en base.
    private static func kept<P>(sent: PreferencesColumn<P>, stored: PreferencesColumn<P>?) -> PreferencesColumn<P> {
        if sent.preferences != nil { return sent }
        return stored ?? .empty
    }
}

enum Fixtures {
    static func profile(
        goal: Goal = .loseWeight,
        pace: Pace = .moderate,
        weightKg: Double = 80,
        food: FoodPreferences? = nil,
        sport: SportPreferences? = nil
    ) -> UserProfile {
        // Valeurs dans les bornes : ne peut pas échouer.
        let body = try! BodyProfile(weightKg: weightKg, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate)
        return UserProfile(body: body, goal: goal, pace: pace, food: food, sport: sport)
    }

    static func food(diet: Diet = .vegetarian, meals: Int = 4) -> FoodPreferences {
        // Valeurs dans les bornes : ne peut pas échouer.
        try! FoodPreferences(
            diet: diet,
            refusedFoods: ["brocoli"],
            allergens: [.peanuts],
            otherIntolerances: "",
            maxCookingMinutes: 20,
            budget: .tight,
            batchCooking: true,
            mealsPerDay: meals
        )
    }

    static func sport(level: SportLevel = .intermediate, sessions: Int = 4, fixed: [FixedActivity]? = nil) -> SportPreferences {
        // Valeurs dans les bornes : ne peut pas échouer.
        try! SportPreferences(
            level: level,
            sessionsPerWeek: sessions,
            sessionMinutes: 50,
            equipment: [.dumbbells, .bench],
            dislikedExercises: ["burpees"],
            fixedActivities: fixed ?? [try! FixedActivity(weekday: .tuesday, name: "Piscine", minutes: 60)],
            injuries: "Genou droit fragile"
        )
    }

    static func cached(
        _ profile: UserProfile = Fixtures.profile(),
        owner: UUID?,
        updatedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        pending: Bool = false
    ) -> CachedProfile {
        CachedProfile(ownerId: owner, profile: profile, updatedAt: updatedAt, pendingUpload: pending)
    }

    static func row(_ profile: UserProfile = Fixtures.profile(), owner: UUID, updatedAt: Date) -> ProfileRow {
        ProfileRow(profile: profile, userId: owner, updatedAt: updatedAt)
    }

    /// Ligne du serveur dont un ou deux blocs de préférences sont illisibles (édition manuelle,
    /// valeur d'énumération inconnue venant d'une version plus récente).
    static func rowWithUnreadable(
        food unreadableFood: Bool = false,
        sport unreadableSport: Bool = false,
        _ profile: UserProfile = Fixtures.profile(),
        owner: UUID,
        updatedAt: Date
    ) -> ProfileRow {
        let base = row(profile, owner: owner, updatedAt: updatedAt)
        return ProfileRow(
            id: base.id,
            weightKg: base.weightKg,
            heightCm: base.heightCm,
            ageYears: base.ageYears,
            sex: base.sex,
            activity: base.activity,
            goal: base.goal,
            pace: base.pace,
            foodPreferencesColumn: unreadableFood ? .invalid : base.foodPreferences,
            sportPreferencesColumn: unreadableSport ? .invalid : base.sportPreferences,
            updatedAt: updatedAt
        )
    }
}

/// Faux service d'authentification : réponses programmables, appels comptés.
final class FakeAuthService: AuthService {
    var storedUser: AuthUser?
    var sendCodeError: AuthServiceError?
    var verifyError: AuthServiceError?
    var signOutError: AuthServiceError?
    var deleteError: AuthServiceError?
    var email: String? = "test@example.com"
    /// Code accepté par `verify` ; tout autre code renvoie `invalidCode`.
    var validCode = "123456"
    var userOnVerify = AuthUser(id: UUID())

    private(set) var sentEmails: [String] = []
    private(set) var verifyCalls: [(email: String, code: String)] = []
    private(set) var signOutCount = 0
    private(set) var deleteCount = 0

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

    func currentEmail() async -> String? { storedUser == nil ? nil : email }

    func deleteAccount() async throws {
        deleteCount += 1
        if let deleteError { throw deleteError }
        storedUser = nil
    }
}
