import Foundation
import JafatanCore

/// Un repas prêt à afficher : la recette, et ses valeurs calculées en code (`nil` si le calcul
/// est impossible, par exemple un aliment manquant).
struct MealRowModel: Identifiable, Equatable {
    let id: Int
    let meal: PlannedMeal
    let recipe: Recipe?
    let values: NutritionValues?

    var title: String { recipe?.title ?? "Recette introuvable" }
    var isReplaced: Bool { meal.status == .replaced }
    var isEaten: Bool { meal.status == .eaten }
    var isSkipped: Bool { meal.status == .skipped }
    /// `true` si l'action « Noter ce repas » est proposée sur cette ligne.
    var canLog: Bool { meal.isLoggable }
    /// Statut affiché sous le titre (« Mangé », « Sauté »), sinon `nil`.
    var statusText: String? {
        switch meal.status {
        case .eaten: return "Mangé ✓"
        case .skipped: return "Sauté"
        case .planned, .replaced: return nil
        }
    }
    /// `true` si l'action « Propose-moi autre chose » (ou « Mettre une recette favorite ») est
    /// proposée sur cette ligne.
    var canReplace: Bool { meal.isReplaceable }
}

/// Un jour du plan prêt à afficher.
struct DayModel: Identifiable, Equatable {
    let day: PlanDay
    let label: String
    let meals: [MealRowModel]
    let total: NutritionValues?

    var id: String { day.description }
}

/// État partagé par l'accueil (repas du jour) et l'écran de la semaine.
///
/// Au chargement, le plan en cache de ce compte s'affiche tout de suite (mode hors ligne), puis le
/// dernier plan est relu sur le serveur. Toutes les valeurs nutritionnelles sont recalculées en code
/// (`MealPlanCalculator`) depuis les aliments : rien n'est repris tel quel du serveur ou de l'IA.
@MainActor
final class MealPlanViewModel: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded(StoredMealPlan)
        case failed(String)
    }

    /// Message affiché à l'ouverture des préférences alimentaires quand elles manquent.
    static let foodPreferencesMessage = "Avant tes menus, dis-nous ce que tu manges et surtout tes allergies."
    static let offlineMessage = "Hors ligne : tu consultes ton dernier plan enregistré."
    static let planDays = 7

    @Published private(set) var plan: StoredMealPlan?
    @Published private(set) var isLoading = false
    @Published private(set) var isGenerating = false
    /// Identifiant du repas en cours de remplacement (« Propose-moi autre chose »), sinon `nil`.
    @Published private(set) var replacingMealId: Int?
    /// Identifiant du repas sur lequel une recette favorite est en cours de placement, sinon `nil`.
    @Published private(set) var placingMealId: Int?
    /// Message bienveillant affiché après avoir noté un repas (JAF-23), sinon `nil`.
    @Published private(set) var logMessage: String?
    @Published private(set) var errorMessage: String?
    /// `true` quand le serveur n'a pas pu être joint et que le plan affiché vient du cache.
    @Published private(set) var isOffline = false
    @Published private(set) var profile: UserProfile

    private let service: MealPlanService?
    private let favoritesService: FavoritesService?
    private let mealLogService: MealLogService?
    private let store: MealPlanStore
    private let ownerId: UUID
    private let now: () -> Date
    private let timeZone: TimeZone
    /// Appelé quand il faut d'abord remplir les préférences alimentaires (avec le message à afficher).
    var onNeedFoodPreferences: (String) -> Void

    init(
        profile: UserProfile,
        ownerId: UUID,
        service: MealPlanService?,
        store: MealPlanStore,
        favoritesService: FavoritesService? = nil,
        mealLogService: MealLogService? = nil,
        now: @escaping () -> Date = Date.init,
        timeZone: TimeZone = .current,
        onNeedFoodPreferences: @escaping (String) -> Void = { _ in }
    ) {
        self.profile = profile
        self.ownerId = ownerId
        self.service = service
        self.favoritesService = favoritesService
        self.mealLogService = mealLogService
        self.store = store
        self.now = now
        self.timeZone = timeZone
        self.onNeedFoodPreferences = onNeedFoodPreferences
        self.plan = store.cachedPlan(for: ownerId)
    }

    var state: State {
        if let plan { return .loaded(plan) }
        if isLoading || isGenerating { return .loading }
        if let errorMessage { return .failed(errorMessage) }
        return .idle
    }

    var today: PlanDay { PlanDay(now(), in: timeZone) }

    var targetCalories: Int { profile.targets.calories }

    /// Plancher calorique journalier (garde-fou santé de `JafatanCore`), jamais franchi.
    var floorCalories: Double { NutritionCalculator.dailyCalorieFloor(profile.body, goal: profile.goal) }

    func update(_ profile: UserProfile) {
        self.profile = profile
    }

    // MARK: - Chargement et génération

    /// Affiche le cache de ce compte, puis relit le dernier plan sur le serveur.
    /// Sans réseau, le cache reste affiché avec un bandeau discret.
    func load() async {
        if plan == nil { plan = store.cachedPlan(for: ownerId) }
        guard let service else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if let latest = try await service.latestPlan() {
                show(latest)
            }
            isOffline = false
            if plan != nil { errorMessage = nil }
        } catch {
            let serviceError = error as? MealPlanServiceError ?? .unknown
            isOffline = serviceError == .network
            if plan == nil { errorMessage = serviceError.message }
        }
    }

    /// Génère le plan de la semaine à partir d'aujourd'hui.
    /// Sans préférences alimentaires, aucun appel : on ouvre d'abord l'écran des préférences.
    func generate() async {
        guard !isGenerating else { return }
        guard profile.food != nil else {
            onNeedFoodPreferences(Self.foodPreferencesMessage)
            return
        }
        guard let service else {
            errorMessage = MealPlanServiceError.network.message
            return
        }
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }
        do {
            try await service.generate(start: today, days: Self.planDays)
            if let latest = try await service.latestPlan() {
                show(latest)
            }
            isOffline = false
        } catch MealPlanServiceError.foodPreferencesMissing {
            onNeedFoodPreferences(Self.foodPreferencesMessage)
        } catch {
            // Le plan déjà affiché (ou en cache) reste consultable.
            let serviceError = error as? MealPlanServiceError ?? .unknown
            errorMessage = serviceError.message
        }
    }

    /// « Propose-moi autre chose » : demande au serveur une autre recette pour ce repas, puis relit
    /// le plan. Sans préférences alimentaires, aucun appel : on ouvre d'abord leur écran.
    /// Ignoré pour un repas sans identifiant, déjà remplacé ou mangé, ou si un remplacement est en cours.
    func replace(_ row: MealRowModel) async {
        guard !isBusyWithMeal, !isGenerating, row.canReplace, let mealId = row.meal.id else { return }
        guard profile.food != nil else {
            onNeedFoodPreferences(Self.foodPreferencesMessage)
            return
        }
        guard let service else {
            errorMessage = MealPlanServiceError.network.message
            return
        }
        replacingMealId = mealId
        errorMessage = nil
        defer { replacingMealId = nil }
        do {
            try await service.replace(mealId: mealId)
            if let latest = try await service.latestPlan() {
                show(latest)
            }
            isOffline = false
        } catch MealPlanServiceError.foodPreferencesMissing {
            onNeedFoodPreferences(Self.foodPreferencesMessage)
        } catch {
            // Le plan affiché reste consultable.
            let serviceError = error as? MealPlanServiceError ?? .unknown
            errorMessage = serviceError.message
        }
    }

    /// `true` pendant le remplacement de ce repas.
    func isReplacing(_ row: MealRowModel) -> Bool {
        guard let id = row.meal.id else { return false }
        return id == replacingMealId || id == placingMealId
    }

    /// `true` si une action est déjà en cours sur un repas (remplacement ou placement d'un favori).
    var isBusyWithMeal: Bool { replacingMealId != nil || placingMealId != nil }

    // MARK: - Recettes favorites

    /// Aperçu des portions d'une recette favorite placée sur ce repas, calculé en code
    /// (`FavoritePlacement`, même règle que le serveur, qui fait foi). `nil` si elle ne rentre pas
    /// dans les calories du repas ou si le calcul est impossible.
    func favoriteServings(_ recipe: Recipe, foods: [Int: Food], for row: MealRowModel) -> Double? {
        guard let plan, row.canReplace else { return nil }
        return FavoritePlacement.servings(
            recipe: recipe,
            foods: foods,
            replacing: row.meal,
            in: plan,
            targetKcal: Double(targetCalories),
            floorKcal: floorCalories
        )
    }

    /// « Mettre une recette favorite » : le serveur revérifie les préférences, calcule les portions
    /// et remplace le repas ; on relit ensuite le plan. Renvoie `true` si le repas a été remplacé.
    /// Ignoré pour un repas non prévu ou si une action est déjà en cours.
    @discardableResult
    func placeFavorite(_ recipe: Recipe, on row: MealRowModel) async -> Bool {
        guard !isBusyWithMeal, !isGenerating, row.canReplace, let mealId = row.meal.id else { return false }
        guard let favoritesService, let service else {
            errorMessage = MealPlanServiceError.network.message
            return false
        }
        placingMealId = mealId
        errorMessage = nil
        defer { placingMealId = nil }
        do {
            try await favoritesService.place(recipeId: recipe.id, mealId: mealId)
        } catch {
            errorMessage = (error as? MealPlanServiceError ?? .unknown).message
            return false
        }
        // Le repas est remplacé côté serveur : on relit le plan (le cache reste affiché sinon).
        do {
            if let latest = try await service.latestPlan() {
                show(latest)
            }
            isOffline = false
        } catch {
            isOffline = (error as? MealPlanServiceError) == .network
        }
        return true
    }

    // MARK: - Noter un repas (JAF-23)

    /// État de la feuille « Noter ce repas » pour cette ligne, ou `nil` si le repas n'est pas prévu.
    func logViewModel(for row: MealRowModel, favorites: FavoriteRecipes?) -> MealLogViewModel? {
        guard let plan, row.canLog else { return nil }
        return MealLogViewModel(
            meal: row.meal,
            mealTitle: row.title,
            plan: plan,
            favorites: favorites,
            service: mealLogService,
            targetKcal: Double(targetCalories),
            floorKcal: floorCalories,
            onLogged: { [weak self] message in await self?.didLog(message: message) }
        )
    }

    /// Après un repas noté : affiche le message et relit le plan (repas mangé ou sauté, portions
    /// ajustées). Sans réseau à ce moment-là, le plan sera relu au prochain chargement.
    func didLog(message: String) async {
        logMessage = message
        errorMessage = nil
        guard let service else { return }
        do {
            if let latest = try await service.latestPlan() {
                show(latest)
            }
            isOffline = false
        } catch {
            isOffline = (error as? MealPlanServiceError) == .network
        }
    }

    func dismissLogMessage() {
        logMessage = nil
    }

    func dismissError() {
        errorMessage = nil
    }

    private func show(_ latest: StoredMealPlan) {
        plan = latest
        try? store.save(CachedMealPlan(ownerId: ownerId, plan: latest, savedAt: now()))
    }

    // MARK: - Affichage (calculs en code)

    /// Le jour d'aujourd'hui dans le plan, ou `nil` si le plan ne le couvre pas.
    var todayModel: DayModel? {
        guard let plan, plan.planDays.contains(today) else { return nil }
        return dayModel(today, in: plan)
    }

    /// Les jours du plan, dans l'ordre.
    var dayModels: [DayModel] {
        guard let plan else { return [] }
        return plan.planDays.map { dayModel($0, in: plan) }
    }

    func dayModel(_ day: PlanDay, in plan: StoredMealPlan) -> DayModel {
        let meals = plan.meals(on: day)
        let rows = meals.enumerated().map { index, meal in
            MealRowModel(
                id: index,
                meal: meal,
                recipe: plan.recipe(id: meal.recipeId),
                values: Self.rowValues(of: meal, in: plan)
            )
        }
        return DayModel(
            day: day,
            label: day == today ? "Aujourd'hui · \(day.frenchLabel)" : day.frenchLabel,
            meals: rows,
            total: try? MealPlanCalculator.dayTotal(day, in: plan)
        )
    }

    /// Valeurs affichées sur une ligne : pour un repas mangé, ce qui a vraiment été mangé (journal) ;
    /// sinon les valeurs prévues. Calculées en code.
    static func rowValues(of meal: PlannedMeal, in plan: StoredMealPlan) -> NutritionValues? {
        if meal.status == .eaten {
            return try? MealPlanCalculator.countedValues(of: meal, in: plan)
        }
        return try? MealPlanCalculator.values(of: meal, in: plan)
    }

    /// Texte « total vs cible » du jour, par exemple « 1 850 / 1 900 kcal ».
    func totalText(_ total: NutritionValues) -> String {
        "\(Int(total.kcal.rounded())) / \(targetCalories) kcal"
    }

    /// Écart à la cible, par exemple « 50 kcal sous ta cible » ou « Pile dans ta cible ! ».
    func gapText(_ total: NutritionValues) -> String {
        let gap = MealPlanCalculator.calorieGap(total, target: targetCalories)
        if abs(gap) <= 50 { return "Pile dans ta cible, bravo !" }
        return gap < 0 ? "\(-gap) kcal sous ta cible" : "\(gap) kcal au-dessus de ta cible"
    }

    static func kcalText(_ values: NutritionValues) -> String {
        "\(Int(values.kcal.rounded())) kcal"
    }

    static func macrosText(_ values: NutritionValues) -> String {
        "P \(Int(values.proteinG.rounded())) g · G \(Int(values.carbsG.rounded())) g · L \(Int(values.fatG.rounded())) g"
    }
}
