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

/// Cache du plan de repas en mémoire pour les tests.
final class InMemoryMealPlanStore: MealPlanStore {
    var stored: CachedMealPlan?
    private(set) var saveCount = 0

    init(stored: CachedMealPlan? = nil) {
        self.stored = stored
    }

    func load() throws -> CachedMealPlan? { stored }

    func save(_ cached: CachedMealPlan) throws {
        saveCount += 1
        stored = cached
    }

    func delete() throws { stored = nil }
}

/// Faux service des plans de repas : réponses programmables, appels comptés.
final class FakeMealPlanService: MealPlanService {
    /// Plan renvoyé par `latestPlan` (« le dernier plan en base »).
    var latest: StoredMealPlan?
    /// Plan qui devient le dernier plan après une génération réussie.
    var planAfterGenerate: StoredMealPlan?
    var generateError: MealPlanServiceError?
    var latestError: MealPlanServiceError?
    /// Plan qui devient le dernier plan après un remplacement réussi.
    var planAfterReplace: StoredMealPlan?
    var replaceError: MealPlanServiceError?
    /// Si défini, `replace` attend ce signal avant de répondre (pour tester le double tap).
    var replaceGate: (() async -> Void)?

    private(set) var generateCalls: [(start: PlanDay, days: Int)] = []
    private(set) var replaceCalls: [Int] = []
    private(set) var latestCount = 0

    init(latest: StoredMealPlan? = nil) {
        self.latest = latest
    }

    func generate(start: PlanDay, days: Int) async throws {
        generateCalls.append((start, days))
        if let generateError { throw generateError }
        if let planAfterGenerate { latest = planAfterGenerate }
    }

    func replace(mealId: Int) async throws {
        replaceCalls.append(mealId)
        if let replaceGate { await replaceGate() }
        if let replaceError { throw replaceError }
        if let planAfterReplace { latest = planAfterReplace }
    }

    func latestPlan() async throws -> StoredMealPlan? {
        latestCount += 1
        if let latestError { throw latestError }
        return latest
    }
}

enum MealFixtures {
    /// Lundi 21 décembre 2026.
    static let monday = PlanDay(year: 2026, month: 12, day: 21)!

    /// Midi UTC le lundi 21 décembre 2026.
    static let mondayNoon = Date(timeIntervalSince1970: 1_797_854_400)

    static let rice = Food(id: 1, name: "Riz cuit", aisle: .grocery,
                           kcalPer100g: 200, proteinGPer100g: 10, carbsGPer100g: 20, fatGPer100g: 5)
    static let zucchini = Food(id: 2, name: "Courgette", aisle: .fruitsVegetables,
                               kcalPer100g: 100, proteinGPer100g: 5, carbsGPer100g: 10, fatGPer100g: 2)

    /// 2 portions : 200 g de riz + 100 g de courgette → 500 kcal, 250 kcal la portion.
    static let riceBowl = Recipe(
        id: 10, title: "Bol de riz aux courgettes", servings: 2, durationMinutes: 20,
        steps: [RecipeStep(text: "Cuire le riz.", timerSeconds: 600), RecipeStep(text: "Ajouter les courgettes.")],
        ingredients: [
            Ingredient(foodId: 1, quantity: 200, unit: .g),
            Ingredient(foodId: 2, quantity: 100, unit: .g),
        ])

    /// 1 portion : 100 g de courgette → 100 kcal.
    static let steamed = Recipe(
        id: 11, title: "Courgette vapeur", servings: 1, durationMinutes: 10,
        steps: [RecipeStep(text: "Cuire à la vapeur.")],
        ingredients: [Ingredient(foodId: 2, quantity: 100, unit: .g)])

    /// Le plan après remplacement du déjeuner du lundi (102) par le repas 105 (courgette vapeur).
    static func planAfterReplacingLunch() -> StoredMealPlan {
        let base = plan()
        let lunch = base.meals[1]
        let replaced = PlannedMeal(id: lunch.id, date: lunch.date, mealType: lunch.mealType,
                                   recipeId: lunch.recipeId, servings: lunch.servings, status: .replaced)
        var meals = base.meals
        meals[1] = replaced
        meals.append(PlannedMeal(id: 105, date: monday, mealType: .lunch, recipeId: 11, servings: 1))
        return StoredMealPlan(id: base.id, startDate: base.startDate, days: base.days,
                              meals: meals, recipes: base.recipes, foods: base.foods)
    }

    static func plan(id: Int = 1, start: PlanDay = monday) -> StoredMealPlan {
        StoredMealPlan(
            id: id,
            startDate: start,
            days: 7,
            meals: [
                PlannedMeal(id: 101, date: start, mealType: .breakfast, recipeId: 11, servings: 1),
                PlannedMeal(id: 102, date: start, mealType: .lunch, recipeId: 10, servings: 1.5),
                PlannedMeal(id: 103, date: start, mealType: .dinner, recipeId: 10, servings: 1, status: .replaced),
                PlannedMeal(id: 104, date: start.adding(days: 1), mealType: .lunch, recipeId: 11, servings: 2),
            ],
            recipes: [riceBowl, steamed],
            foods: [rice, zucchini]
        )
    }
}

/// Cache des favoris en mémoire pour les tests.
final class InMemoryFavoritesStore: FavoritesStore {
    var stored: CachedFavorites?
    private(set) var saveCount = 0

    init(stored: CachedFavorites? = nil) {
        self.stored = stored
    }

    func load() throws -> CachedFavorites? { stored }

    func save(_ cached: CachedFavorites) throws {
        saveCount += 1
        stored = cached
    }

    func delete() throws { stored = nil }
}

/// Faux service des favoris : réponses programmables, appels comptés.
final class FakeFavoritesService: FavoritesService {
    /// Favoris « en base » renvoyés par `list`.
    var favorites: FavoriteRecipes
    var listError: MealPlanServiceError?
    var toggleError: MealPlanServiceError?
    var placeError: MealPlanServiceError?

    private(set) var listCount = 0
    private(set) var added: [Int] = []
    private(set) var removed: [Int] = []
    private(set) var placeCalls: [(recipeId: Int, mealId: Int)] = []

    init(favorites: FavoriteRecipes = .empty) {
        self.favorites = favorites
    }

    func list() async throws -> FavoriteRecipes {
        listCount += 1
        if let listError { throw listError }
        return favorites
    }

    func add(recipeId: Int) async throws {
        if let toggleError { throw toggleError }
        added.append(recipeId)
    }

    func remove(recipeId: Int) async throws {
        if let toggleError { throw toggleError }
        removed.append(recipeId)
    }

    func place(recipeId: Int, mealId: Int) async throws {
        placeCalls.append((recipeId, mealId))
        if let placeError { throw placeError }
    }
}

/// Faux journal alimentaire : réponses programmables, appels comptés (JAF-23).
final class FakeMealLogService: MealLogService {
    var foods: [Food] = []
    var searchError: MealPlanServiceError?
    var logError: MealPlanServiceError?
    /// Si défini, `log` attend ce signal avant de répondre (pour tester le double tap).
    var logGate: (() async -> Void)?

    private(set) var searches: [String] = []
    private(set) var logCalls: [(mealId: Int, outcome: MealOutcome, entry: MealLogEntry?, adjustments: [ServingsAdjustment])] = []

    init(foods: [Food] = []) {
        self.foods = foods
    }

    func searchFoods(_ query: String) async throws -> [Food] {
        searches.append(query)
        if let searchError { throw searchError }
        return foods
    }

    func log(mealId: Int, outcome: MealOutcome, entry: MealLogEntry?, adjustments: [ServingsAdjustment]) async throws {
        logCalls.append((mealId, outcome, entry, adjustments))
        if let logGate { await logGate() }
        if let logError { throw logError }
    }
}

/// Fausse veille de l'écran : valeur programmable, écritures comptées.
@MainActor
final class FakeScreenAwake: ScreenAwakeControlling {
    private(set) var writes: [Bool] = []
    private var value: Bool

    init(isIdleTimerDisabled: Bool = false) {
        value = isIdleTimerDisabled
    }

    var isIdleTimerDisabled: Bool {
        get { value }
        set {
            value = newValue
            writes.append(newValue)
        }
    }
}

/// Fausses notifications locales : autorisation programmable, planifications et annulations enregistrées.
@MainActor
final class FakeTimerNotifications: TimerNotificationScheduling {
    struct Scheduled: Equatable {
        let id: String
        let title: String
        let body: String
        let after: TimeInterval
    }

    struct ScheduleError: Error {}

    var status: TimerAuthorization
    /// Réponse à la demande système.
    var grants: Bool
    var failOnSchedule = false
    private(set) var requestCount = 0
    private(set) var scheduled: [Scheduled] = []
    private(set) var cancelled: [String] = []

    init(status: TimerAuthorization = .authorized, grants: Bool = true) {
        self.status = status
        self.grants = grants
    }

    func authorizationStatus() async -> TimerAuthorization { status }

    func requestAuthorization() async -> Bool {
        requestCount += 1
        status = grants ? .authorized : .denied
        return grants
    }

    func schedule(id: String, title: String, body: String, after: TimeInterval) async throws {
        if failOnSchedule { throw ScheduleError() }
        scheduled.append(Scheduled(id: id, title: title, body: body, after: after))
    }

    func cancel(ids: [String]) {
        cancelled.append(contentsOf: ids)
    }
}

/// Horloge programmable pour les tests de minuteurs.
final class FakeClock {
    var now: Date

    init(_ now: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.now = now
    }

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

/// Pesées enregistrées en mémoire pour les tests (JAF-18).
final class InMemoryWeighInStore: WeighInStore {
    var stored: SavedWeighIns?
    private(set) var saveCount = 0

    init(stored: SavedWeighIns? = nil) {
        self.stored = stored
    }

    func load() throws -> SavedWeighIns? { stored }

    func save(_ saved: SavedWeighIns) throws {
        saveCount += 1
        stored = saved
    }

    func delete() throws { stored = nil }
}

/// Faux serveur `weigh_ins` : une pesée par jour (la dernière remplace), panne simulée, écritures enregistrées.
final class FakeWeighInService: WeighInService {
    /// Pesées « en base ».
    var rows: [WeighInRow]
    /// Simule l'absence de réseau : chaque appel lève `MealPlanServiceError.network`.
    var isOffline = false
    /// Erreur renvoyée par `fetchAll` (autre que réseau).
    var fetchError: MealPlanServiceError?

    private(set) var fetchCount = 0
    private(set) var saved: [WeighInRow] = []

    init(rows: [WeighInRow] = []) {
        self.rows = rows
    }

    func fetchAll() async throws -> [WeighInRow] {
        fetchCount += 1
        if isOffline { throw MealPlanServiceError.network }
        if let fetchError { throw fetchError }
        return rows.sorted { $0.measuredOn < $1.measuredOn }
    }

    func save(_ row: WeighInRow) async throws {
        if isOffline { throw MealPlanServiceError.network }
        saved.append(row)
        rows.removeAll { $0.measuredOn == row.measuredOn }
        rows.append(row)
    }
}

/// Faux serveur du bilan hebdomadaire (JAF-30) : dernier bilan, réponse ou erreur programmables.
final class FakeWeeklyReviewService: WeeklyReviewService {
    var lastDay: PlanDay?
    var summary: WeeklyReviewSummary?
    var error: WeeklyReviewError?
    /// Erreur de `lastReviewDay` (par défaut : aucune).
    var lastDayError: WeeklyReviewError?

    private(set) var requestedDays: [PlanDay] = []

    init(lastDay: PlanDay? = nil, summary: WeeklyReviewSummary? = nil) {
        self.lastDay = lastDay
        self.summary = summary
    }

    func lastReviewDay() async throws -> PlanDay? {
        if let lastDayError { throw lastDayError }
        return lastDay
    }

    func requestReview(today: PlanDay) async throws -> WeeklyReviewSummary {
        requestedDays.append(today)
        if let error { throw error }
        guard let summary else { throw WeeklyReviewError.unknown }
        if summary.reviewedOn != nil { lastDay = summary.reviewedOn }
        return summary
    }
}

/// Faux serveur des groupes d'amis (JAF-29) : groupes, membres, codes et réglages de partage en
/// mémoire, panne réseau simulée, erreurs programmables.
final class FakeGroupService: GroupService {
    var groups: [GroupSummary]
    var membersByGroup: [Int64: [GroupMember]]
    var sharing: SharingSettings
    /// Codes valides → groupe.
    var codes: [String: Int64] = [:]
    /// Simule l'absence de réseau : chaque appel lève `GroupServiceError.network`.
    var isOffline = false
    /// Erreur renvoyée par l'enregistrement des réglages (en plus du mode hors ligne).
    var saveSharingError: GroupServiceError?
    /// Code renvoyé par `createInvite`.
    var nextInviteCode = "ABCD2345"

    private(set) var createdGroups: [(name: String, displayName: String)] = []
    private(set) var joinedCodes: [(code: String, displayName: String)] = []
    private(set) var savedSharing: [SharingSettings] = []
    private(set) var leftGroups: [Int64] = []
    private var nextId: Int64 = 100

    init(groups: [GroupSummary] = [], membersByGroup: [Int64: [GroupMember]] = [:], sharing: SharingSettings = .none) {
        self.groups = groups
        self.membersByGroup = membersByGroup
        self.sharing = sharing
    }

    private func checkNetwork() throws {
        if isOffline { throw GroupServiceError.network }
    }

    func myGroups() async throws -> [GroupSummary] {
        try checkNetwork()
        return groups
    }

    func createGroup(name: String, displayName: String) async throws -> Int64 {
        try checkNetwork()
        createdGroups.append((name, displayName))
        nextId += 1
        groups.append(GroupSummary(id: nextId, name: name))
        return nextId
    }

    func joinGroup(code: String, displayName: String) async throws -> Int64 {
        try checkNetwork()
        guard let id = codes[code] else { throw GroupServiceError.invalidCode }
        joinedCodes.append((code, displayName))
        if !groups.contains(where: { $0.id == id }) {
            groups.append(GroupSummary(id: id, name: "Groupe \(id)"))
        }
        return id
    }

    func createInvite(groupId: Int64) async throws -> String {
        try checkNetwork()
        guard groups.contains(where: { $0.id == groupId }) else { throw GroupServiceError.notFound }
        codes[nextInviteCode] = groupId
        return nextInviteCode
    }

    func members(groupId: Int64) async throws -> [GroupMember] {
        try checkNetwork()
        guard groups.contains(where: { $0.id == groupId }) else { return [] }
        return membersByGroup[groupId] ?? []
    }

    func leaveGroup(groupId: Int64) async throws {
        try checkNetwork()
        leftGroups.append(groupId)
        groups.removeAll { $0.id == groupId }
    }

    func sharingSettings() async throws -> SharingSettings {
        try checkNetwork()
        return sharing
    }

    func saveSharingSettings(_ settings: SharingSettings) async throws {
        try checkNetwork()
        if let saveSharingError { throw saveSharingError }
        savedSharing.append(settings)
        sharing = settings
    }
}

/// Programme sportif en mémoire pour les tests (JAF-31).
final class InMemoryWorkoutPlanStore: WorkoutPlanStore {
    var stored: CachedWorkoutPlan?
    private(set) var saveCount = 0

    init(stored: CachedWorkoutPlan? = nil) {
        self.stored = stored
    }

    func load() throws -> CachedWorkoutPlan? { stored }

    func save(_ cached: CachedWorkoutPlan) throws {
        saveCount += 1
        stored = cached
    }

    func delete() throws { stored = nil }
}

/// Faux serveur des programmes sportifs : programme et erreurs programmables, panne réseau
/// simulée, écritures enregistrées.
final class FakeWorkoutPlanService: WorkoutPlanService {
    /// Programme « en base » pour la semaine demandée.
    var stored: StoredWorkoutPlan?
    /// Programme qui devient celui de la semaine après une génération réussie.
    var planAfterGenerate: StoredWorkoutPlan?
    var generateError: WorkoutPlanServiceError?
    var sessionsCapped = false
    var planError: WorkoutPlanServiceError?
    /// Simule l'absence de réseau : chaque appel lève `WorkoutPlanServiceError.network`.
    var isOffline = false

    /// Séries refusées par la base (exercice remplacé entre-temps) : `.rejected`.
    var rejectedExerciseIds: Set<Int> = []
    var feedbackError: WorkoutPlanServiceError?
    /// Réponse de `adjust-workouts`.
    var adjustResult = WorkoutAdjustment(direction: "none", adjustedCount: 0, healthMessage: nil)
    var adjustError: WorkoutPlanServiceError?
    /// Programme « en base » après un ajustement réussi (exercices remplacés).
    var planAfterAdjust: StoredWorkoutPlan?
    /// Exécutés pendant l'envoi, avant la réponse : simulent un double appui.
    var duringSaveSets: (() async -> Void)?
    var duringSaveFeedback: (() async -> Void)?

    private(set) var generateCalls: [PlanDay] = []
    private(set) var planCalls: [PlanDay] = []
    private(set) var savedSets: [DoneSet] = []
    private(set) var doneWorkouts: [Int] = []
    private(set) var savedFeedback: [WorkoutFeedback] = []
    private(set) var adjustCalls: [Int] = []

    init(stored: StoredWorkoutPlan? = nil) {
        self.stored = stored
    }

    func generate(weekStart: PlanDay) async throws -> Bool {
        generateCalls.append(weekStart)
        if isOffline { throw WorkoutPlanServiceError.network }
        if let generateError { throw generateError }
        if let planAfterGenerate { stored = planAfterGenerate }
        return sessionsCapped
    }

    func plan(weekStart: PlanDay) async throws -> StoredWorkoutPlan? {
        planCalls.append(weekStart)
        if isOffline { throw WorkoutPlanServiceError.network }
        if let planError { throw planError }
        guard let stored, stored.weekStart == weekStart else { return nil }
        return stored
    }

    func saveSets(_ sets: [DoneSet]) async throws {
        if isOffline { throw WorkoutPlanServiceError.network }
        await duringSaveSets?()
        if sets.contains(where: { rejectedExerciseIds.contains($0.workoutExerciseId) }) {
            throw WorkoutPlanServiceError.rejected
        }
        savedSets.append(contentsOf: sets)
        if let current = stored {
            stored = sets.reduce(current) { $0.recording($1) }
        }
    }

    func markDone(workoutId: Int) async throws {
        if isOffline { throw WorkoutPlanServiceError.network }
        doneWorkouts.append(workoutId)
        stored = stored?.markingDone(workoutId: workoutId)
    }

    func saveFeedback(_ feedback: WorkoutFeedback) async throws {
        if isOffline { throw WorkoutPlanServiceError.network }
        await duringSaveFeedback?()
        if let feedbackError { throw feedbackError }
        savedFeedback.append(feedback)
    }

    func adjust(workoutId: Int) async throws -> WorkoutAdjustment {
        if isOffline { throw WorkoutPlanServiceError.network }
        adjustCalls.append(workoutId)
        if let adjustError { throw adjustError }
        if let planAfterAdjust { stored = planAfterAdjust }
        return adjustResult
    }
}

enum WorkoutFixtures {
    /// Lundi 21 décembre 2026 (semaine de `MealFixtures.mondayNoon`).
    static let monday = MealFixtures.monday

    /// Squat : 2 séries de 10 à 16 kg, 90 s de repos. Pompes : 1 série de 12, poids du corps, 60 s.
    static let squat = StoredWorkoutExercise(id: 11, position: 1, exerciseName: "Squat goblet",
                                             sets: 2, reps: 10, plannedLoadKg: 16, restSeconds: 90)
    static let pushUp = StoredWorkoutExercise(id: 12, position: 2, exerciseName: "Pompes",
                                              sets: 1, reps: 12, plannedLoadKg: nil, restSeconds: 60)

    static let strength = StoredWorkout(id: 1, scheduledOn: monday, kind: .strength,
                                        durationMinutes: 45, exercises: [squat, pushUp])
    static let swimming = StoredWorkout(id: 2, scheduledOn: monday.adding(days: 1), kind: .fixedActivity,
                                        fixedActivityName: "Piscine", durationMinutes: 60)

    /// Lundi : renforcement ; mardi : piscine (activité fixe) ; les autres jours : repos.
    static func plan(id: Int = 7, weekStart: PlanDay = WorkoutFixtures.monday, doneSets: [DoneSet] = []) -> StoredWorkoutPlan {
        let workouts = weekStart == monday ? [strength, swimming] : [
            StoredWorkout(id: 50, scheduledOn: weekStart, kind: .cardio, durationMinutes: 30,
                          exercises: [StoredWorkoutExercise(id: 51, position: 1, exerciseName: "Vélo",
                                                            sets: 1, reps: 1, restSeconds: 0)]),
        ]
        return StoredWorkoutPlan(id: id, weekStart: weekStart, workouts: workouts, doneSets: doneSets)
    }

    static func cached(owner: UUID, plan: StoredWorkoutPlan = WorkoutFixtures.plan(),
                       pendingSets: [DoneSet] = []) -> CachedWorkoutPlan {
        var cached = CachedWorkoutPlan(ownerId: owner, plan: plan, savedAt: MealFixtures.mondayNoon)
        for set in pendingSets {
            cached = cached.recording(set, at: MealFixtures.mondayNoon)
        }
        return cached
    }

    /// Le programme après un ajustement en baisse : squat ramené à 1 série, séance du lundi faite.
    static func adjustedPlan() -> StoredWorkoutPlan {
        let lighterSquat = StoredWorkoutExercise(id: 13, position: 1, exerciseName: "Squat goblet",
                                                 sets: 1, reps: 10, plannedLoadKg: 16, restSeconds: 90)
        let strength = StoredWorkout(id: 1, scheduledOn: monday, kind: .strength,
                                     durationMinutes: 45, status: .done, exercises: [squat, pushUp])
        let thursday = StoredWorkout(id: 3, scheduledOn: monday.adding(days: 3), kind: .strength,
                                     durationMinutes: 45, exercises: [lighterSquat])
        return StoredWorkoutPlan(id: 7, weekStart: monday, workouts: [strength, swimming, thursday])
    }

    static func set(_ exerciseId: Int, _ number: Int, reps: Int, load: Double?) -> DoneSet {
        DoneSet(workoutExerciseId: exerciseId, setNumber: number, repsDone: reps, loadKg: load,
                doneAt: MealFixtures.mondayNoon)
    }
}
