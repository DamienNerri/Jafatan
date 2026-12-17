import SwiftUI
import JafatanCore

/// Décide quoi afficher au lancement : la connexion sans session, puis le questionnaire si aucun profil
/// n'existe ni sur l'iPhone ni sur le serveur, sinon l'accueil.
@MainActor
final class RootViewModel: ObservableObject {
    enum AuthState: Equatable {
        case loading
        case missingConfig
        case signedOut
        case signedIn(AuthUser)
    }

    enum ProfileError: Error {
        case notSignedIn
        case noProfile
    }

    @Published private(set) var authState: AuthState = .loading
    @Published private(set) var profile: UserProfile?
    /// `true` pendant la lecture du profil sur le serveur quand rien n'est en cache.
    @Published private(set) var isLoadingProfile = false
    @Published var isEditingProfile = false
    @Published var isEditingFood = false
    /// Message affiché en haut des préférences alimentaires quand on les ouvre avant de générer les menus.
    @Published var foodPreferencesIntro: String?
    @Published var isEditingSport = false
    @Published var isShowingSettings = false

    let repository: ProfileRepository
    /// `nil` quand la configuration Supabase est absente.
    let auth: AuthService?
    /// Plans de repas sur le serveur (`nil` sans configuration Supabase).
    let mealPlans: MealPlanService?
    /// Cache local du plan de repas (mode hors ligne), vidé à la suppression du compte.
    let mealPlanStore: MealPlanStore?
    /// Recettes favorites sur le serveur (`nil` sans configuration Supabase).
    let favorites: FavoritesService?
    /// Cache local des favoris (mode hors ligne), vidé à la suppression du compte.
    let favoritesStore: FavoritesStore?
    /// Journal alimentaire sur le serveur (`nil` sans configuration Supabase).
    let mealLogs: MealLogService?
    /// Listes de courses sur le serveur (`nil` sans configuration Supabase).
    let shoppingLists: ShoppingListService?
    /// Liste de courses enregistrée sur l'iPhone (hors ligne), vidée à la suppression du compte.
    let shoppingListStore: ShoppingListStore?
    /// Pesées sur le serveur (`nil` sans configuration Supabase).
    let weighIns: WeighInService?
    /// Pesées enregistrées sur l'iPhone (hors ligne), vidées à la suppression du compte.
    let weighInStore: WeighInStore?
    /// Groupes d'amis sur le serveur (`nil` sans configuration Supabase).
    let groups: GroupService?
    /// Bilan hebdomadaire sur le serveur (`nil` sans configuration Supabase).
    let weeklyReviews: WeeklyReviewService?
    /// Programmes sportifs sur le serveur (`nil` sans configuration Supabase).
    let workoutPlans: WorkoutPlanService?
    /// Programme sportif et séries en attente sur l'iPhone (hors ligne), vidés à la suppression du compte.
    let workoutPlanStore: WorkoutPlanStore?

    init(
        store: ProfileStore,
        remote: RemoteProfileStore?,
        auth: AuthService?,
        mealPlans: MealPlanService? = nil,
        mealPlanStore: MealPlanStore? = nil,
        favorites: FavoritesService? = nil,
        favoritesStore: FavoritesStore? = nil,
        mealLogs: MealLogService? = nil,
        shoppingLists: ShoppingListService? = nil,
        shoppingListStore: ShoppingListStore? = nil,
        weighIns: WeighInService? = nil,
        weighInStore: WeighInStore? = nil,
        groups: GroupService? = nil,
        weeklyReviews: WeeklyReviewService? = nil,
        workoutPlans: WorkoutPlanService? = nil,
        workoutPlanStore: WorkoutPlanStore? = nil
    ) {
        self.repository = ProfileRepository(local: store, remote: remote)
        self.auth = auth
        self.mealPlans = mealPlans
        self.mealPlanStore = mealPlanStore
        self.favorites = favorites
        self.favoritesStore = favoritesStore
        self.mealLogs = mealLogs
        self.shoppingLists = shoppingLists
        self.shoppingListStore = shoppingListStore
        self.weighIns = weighIns
        self.weighInStore = weighInStore
        self.groups = groups
        self.weeklyReviews = weeklyReviews
        self.workoutPlans = workoutPlans
        self.workoutPlanStore = workoutPlanStore
    }

    /// Compte connecté, ou `nil`.
    var signedInUserId: UUID? { currentUser?.id }

    private var currentUser: AuthUser? {
        if case let .signedIn(user) = authState { return user }
        return nil
    }

    /// Restaure la session enregistrée (Keychain) au lancement, puis le profil.
    func restoreSession() async {
        guard let auth else {
            authState = .missingConfig
            return
        }
        if let user = await auth.currentUser() {
            await didSignIn(user)
        } else {
            authState = .signedOut
        }
    }

    func didSignIn(_ user: AuthUser) async {
        authState = .signedIn(user)
        await loadProfile(for: user)
    }

    /// Affiche tout de suite le cache local de ce compte, puis synchronise avec le serveur.
    func loadProfile(for user: AuthUser) async {
        profile = repository.cachedProfile(for: user.id)
        isLoadingProfile = profile == nil
        let synced = await repository.sync(userId: user.id)
        // La session a pu changer pendant l'appel réseau.
        guard currentUser == user else { return }
        profile = synced
        isLoadingProfile = false
    }

    /// Relit le profil après un bilan hebdomadaire (JAF-30) : le serveur a mis à jour l'ajustement
    /// calorique et le poids ; la version la plus récente gagne, comme au lancement.
    func refreshProfile() async {
        guard let user = currentUser else { return }
        let synced = await repository.sync(userId: user.id)
        guard currentUser == user, let synced else { return }
        profile = synced
    }

    /// Enregistre le profil saisi sur l'iPhone (sans réseau). Appelé par le questionnaire.
    func saveLocally(_ profile: UserProfile) throws {
        guard let user = currentUser else { throw ProfileError.notSignedIn }
        try repository.saveLocally(profile, userId: user.id)
    }

    /// Enregistre les préférences alimentaires dans le profil courant, sur l'iPhone (sans réseau).
    /// La synchro existante les envoie ensuite au serveur.
    func saveFoodLocally(_ food: FoodPreferences) throws {
        guard let current = profile else { throw ProfileError.noProfile }
        let updated = current.with(food: food)
        try saveLocally(updated)
        profile = updated
    }

    /// Ouvre les préférences alimentaires avec un message (préférences manquantes avant les menus).
    func requestFoodPreferences(message: String) {
        foodPreferencesIntro = message
        isEditingFood = true
    }

    /// L'écran des préférences a enregistré : on le ferme puis on envoie au serveur.
    func didSaveFood() async {
        isEditingFood = false
        foodPreferencesIntro = nil
        await flushPending()
    }

    /// Enregistre les préférences sport dans le profil courant, sur l'iPhone (sans réseau).
    /// La synchro existante les envoie ensuite au serveur.
    func saveSportLocally(_ sport: SportPreferences) throws {
        guard let current = profile else { throw ProfileError.noProfile }
        let updated = current.with(sport: sport)
        try saveLocally(updated)
        profile = updated
    }

    /// L'écran du sport a enregistré : on le ferme puis on envoie au serveur.
    func didSaveSport() async {
        isEditingSport = false
        await flushPending()
    }

    /// Le questionnaire a enregistré le profil : on l'affiche puis on l'envoie au serveur.
    func didSave(_ profile: UserProfile) async {
        self.profile = profile
        isEditingProfile = false
        await flushPending()
    }

    /// Envoie un profil en attente (après un enregistrement ou au retour au premier plan).
    func flushPending() async {
        guard let user = currentUser else { return }
        let flushed = await repository.flushPending(userId: user.id)
        guard currentUser == user, let flushed else { return }
        profile = flushed
    }

    /// Ferme la session. Même si le serveur ne répond pas, on revient à l'écran de connexion.
    /// Le cache reste sur l'iPhone, lié à ce compte : un autre compte ne le verra pas.
    func signOut() async {
        try? await auth?.signOut()
        resetSession()
    }

    /// Supprime le compte et ses données sur le serveur. Seulement si le serveur confirme, le cache
    /// de l'iPhone est vidé et on revient à l'écran de connexion. En cas d'échec, rien n'est effacé,
    /// la session reste ouverte et l'erreur remonte à l'écran des Réglages.
    func deleteAccount() async throws {
        guard let auth, currentUser != nil else { throw ProfileError.notSignedIn }
        try await auth.deleteAccount()
        try? repository.local.delete()
        try? mealPlanStore?.delete()
        try? favoritesStore?.delete()
        try? shoppingListStore?.delete()
        try? weighInStore?.delete()
        try? workoutPlanStore?.delete()
        resetSession()
    }

    /// E-mail du compte, pour l'affichage dans les Réglages.
    func currentEmail() async -> String? {
        await auth?.currentEmail()
    }

    private func resetSession() {
        isEditingProfile = false
        isEditingFood = false
        foodPreferencesIntro = nil
        isEditingSport = false
        isShowingSettings = false
        profile = nil
        isLoadingProfile = false
        authState = auth == nil ? .missingConfig : .signedOut
    }
}

struct RootView: View {
    @StateObject private var viewModel: RootViewModel
    @Environment(\.scenePhase) private var scenePhase

    init(
        store: ProfileStore = ProfileStorage.defaultStore(),
        remote: RemoteProfileStore?,
        auth: AuthService?,
        mealPlans: MealPlanService? = nil,
        mealPlanStore: MealPlanStore = ProfileStorage.defaultMealPlanStore(),
        favorites: FavoritesService? = nil,
        favoritesStore: FavoritesStore = ProfileStorage.defaultFavoritesStore(),
        mealLogs: MealLogService? = nil,
        shoppingLists: ShoppingListService? = nil,
        shoppingListStore: ShoppingListStore = ProfileStorage.defaultShoppingListStore(),
        weighIns: WeighInService? = nil,
        weighInStore: WeighInStore = ProfileStorage.defaultWeighInStore(),
        groups: GroupService? = nil,
        weeklyReviews: WeeklyReviewService? = nil,
        workoutPlans: WorkoutPlanService? = nil,
        workoutPlanStore: WorkoutPlanStore = ProfileStorage.defaultWorkoutPlanStore()
    ) {
        _viewModel = StateObject(wrappedValue: RootViewModel(
            store: store,
            remote: remote,
            auth: auth,
            mealPlans: mealPlans,
            mealPlanStore: mealPlanStore,
            favorites: favorites,
            favoritesStore: favoritesStore,
            mealLogs: mealLogs,
            shoppingLists: shoppingLists,
            shoppingListStore: shoppingListStore,
            weighIns: weighIns,
            weighInStore: weighInStore,
            groups: groups,
            weeklyReviews: weeklyReviews,
            workoutPlans: workoutPlans,
            workoutPlanStore: workoutPlanStore
        ))
    }

    var body: some View {
        Group {
            switch viewModel.authState {
            case .loading:
                LoadingView()
            case .missingConfig:
                MissingConfigView()
            case .signedOut:
                if let auth = viewModel.auth {
                    LoginView(auth: auth) { user in
                        Task { await viewModel.didSignIn(user) }
                    }
                } else {
                    MissingConfigView()
                }
            case .signedIn:
                signedInContent
            }
        }
        .task { await viewModel.restoreSession() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await viewModel.flushPending() }
            }
        }
    }

    @ViewBuilder
    private var signedInContent: some View {
        if let profile = viewModel.profile, let userId = viewModel.signedInUserId {
            NavigationStack {
                HomeScreen(
                    profile: profile,
                    userId: userId,
                    mealPlans: viewModel.mealPlans,
                    mealPlanStore: viewModel.mealPlanStore ?? (ProfileStorage.defaultMealPlanStore() as MealPlanStore),
                    favorites: viewModel.favorites,
                    favoritesStore: viewModel.favoritesStore ?? (ProfileStorage.defaultFavoritesStore() as FavoritesStore),
                    mealLogs: viewModel.mealLogs,
                    shoppingLists: viewModel.shoppingLists,
                    shoppingListStore: viewModel.shoppingListStore ?? (ProfileStorage.defaultShoppingListStore() as ShoppingListStore),
                    weighIns: viewModel.weighIns,
                    weighInStore: viewModel.weighInStore ?? (ProfileStorage.defaultWeighInStore() as WeighInStore),
                    groups: viewModel.groups,
                    weeklyReviews: viewModel.weeklyReviews,
                    workoutPlans: viewModel.workoutPlans,
                    workoutPlanStore: viewModel.workoutPlanStore ?? (ProfileStorage.defaultWorkoutPlanStore() as WorkoutPlanStore),
                    onReviewApplied: { await viewModel.refreshProfile() },
                    onNeedFoodPreferences: { viewModel.requestFoodPreferences(message: $0) },
                    onEditFood: { viewModel.isEditingFood = true },
                    onEditSport: { viewModel.isEditingSport = true },
                    onOpenSettings: { viewModel.isShowingSettings = true }
                )
                .navigationDestination(isPresented: $viewModel.isShowingSettings) {
                    SettingsScreen(root: viewModel)
                }
            }
            .sheet(isPresented: $viewModel.isEditingFood, onDismiss: { viewModel.foodPreferencesIntro = nil }) {
                FoodPreferencesView(
                    existing: profile.food,
                    introMessage: viewModel.foodPreferencesIntro,
                    save: { try viewModel.saveFoodLocally($0) },
                    onCancel: { viewModel.isEditingFood = false },
                    onSaved: { _ in Task { await viewModel.didSaveFood() } }
                )
            }
            .sheet(isPresented: $viewModel.isEditingSport) {
                SportPreferencesView(
                    existing: profile.sport,
                    save: { try viewModel.saveSportLocally($0) },
                    onCancel: { viewModel.isEditingSport = false },
                    onSaved: { _ in Task { await viewModel.didSaveSport() } }
                )
            }
            .fullScreenCover(isPresented: $viewModel.isEditingProfile) {
                OnboardingView(
                    save: { try viewModel.saveLocally($0) },
                    existing: profile,
                    onCancel: { viewModel.isEditingProfile = false },
                    onFinish: { saved in Task { await viewModel.didSave(saved) } }
                )
            }
        } else if viewModel.isLoadingProfile {
            LoadingView()
        } else {
            OnboardingView(save: { try viewModel.saveLocally($0) }) { saved in
                Task { await viewModel.didSave(saved) }
            }
        }
    }
}

/// Indicateur de chargement plein écran.
private struct LoadingView: View {
    var body: some View {
        ProgressView()
            .tint(Color.accentColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.jafBackground.ignoresSafeArea())
    }
}

/// Écran des Réglages branché sur le RootViewModel (compte, préférences, déconnexion, suppression).
private struct SettingsScreen: View {
    @ObservedObject var root: RootViewModel
    @StateObject private var viewModel: SettingsViewModel

    init(root: RootViewModel) {
        self.root = root
        _viewModel = StateObject(wrappedValue: SettingsViewModel(
            loadEmail: { await root.currentEmail() },
            versionText: SettingsViewModel.versionText(info: Bundle.main.infoDictionary),
            signOut: { await root.signOut() },
            deleteAccount: { try await root.deleteAccount() }
        ))
    }

    var body: some View {
        SettingsView(
            viewModel: viewModel,
            onEditProfile: { root.isEditingProfile = true },
            onEditFood: { root.isEditingFood = true },
            onEditSport: { root.isEditingSport = true }
        )
    }
}

/// Garde les ViewModels de l'accueil et du plan de repas synchronisés avec le profil courant.
private struct HomeScreen: View {
    let profile: UserProfile
    let onEditFood: () -> Void
    let onEditSport: () -> Void
    let onOpenSettings: () -> Void
    @StateObject private var viewModel: HomeViewModel
    @StateObject private var mealPlan: MealPlanViewModel
    @StateObject private var favorites: FavoritesViewModel
    @StateObject private var shopping: ShoppingListViewModel
    @StateObject private var progress: ProgressViewModel
    @StateObject private var groups: GroupsViewModel
    @StateObject private var workouts: WorkoutPlanViewModel
    @Environment(\.scenePhase) private var scenePhase

    init(
        profile: UserProfile,
        userId: UUID,
        mealPlans: MealPlanService?,
        mealPlanStore: MealPlanStore,
        favorites: FavoritesService?,
        favoritesStore: FavoritesStore,
        mealLogs: MealLogService?,
        shoppingLists: ShoppingListService?,
        shoppingListStore: ShoppingListStore,
        weighIns: WeighInService?,
        weighInStore: WeighInStore,
        groups: GroupService?,
        weeklyReviews: WeeklyReviewService?,
        workoutPlans: WorkoutPlanService?,
        workoutPlanStore: WorkoutPlanStore,
        onReviewApplied: @escaping @MainActor () async -> Void,
        onNeedFoodPreferences: @escaping (String) -> Void,
        onEditFood: @escaping () -> Void,
        onEditSport: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.profile = profile
        self.onEditFood = onEditFood
        self.onEditSport = onEditSport
        self.onOpenSettings = onOpenSettings
        _viewModel = StateObject(wrappedValue: HomeViewModel(profile: profile))
        let mealPlanViewModel = MealPlanViewModel(
            profile: profile,
            ownerId: userId,
            service: mealPlans,
            store: mealPlanStore,
            favoritesService: favorites,
            mealLogService: mealLogs,
            onNeedFoodPreferences: onNeedFoodPreferences
        )
        _mealPlan = StateObject(wrappedValue: mealPlanViewModel)
        // La liste de courses se calcule depuis le plan affiché (cache hors ligne compris).
        _shopping = StateObject(wrappedValue: ShoppingListViewModel(
            ownerId: userId,
            service: shoppingLists,
            store: shoppingListStore,
            mealPlan: { [weak mealPlanViewModel] in mealPlanViewModel?.plan }
        ))
        _favorites = StateObject(wrappedValue: FavoritesViewModel(
            ownerId: userId,
            service: favorites,
            store: favoritesStore
        ))
        _progress = StateObject(wrappedValue: ProgressViewModel(
            ownerId: userId,
            goal: profile.goal,
            service: weighIns,
            store: weighInStore,
            reviewService: weeklyReviews,
            onReviewApplied: onReviewApplied
        ))
        _groups = StateObject(wrappedValue: GroupsViewModel(ownerId: userId, service: groups))
        _workouts = StateObject(wrappedValue: WorkoutPlanViewModel(
            ownerId: userId,
            service: workoutPlans,
            store: workoutPlanStore,
            onNeedSportPreferences: onEditSport
        ))
    }

    var body: some View {
        HomeView(
            viewModel: viewModel,
            mealPlan: mealPlan,
            favorites: favorites,
            shopping: shopping,
            progress: progress,
            groups: groups,
            workouts: workouts,
            onEditFood: onEditFood,
            onEditSport: onEditSport,
            onOpenSettings: onOpenSettings
        )
            .task {
                await mealPlan.load()
                await favorites.load()
                // Envoie une liste cochée hors ligne lors d'une session précédente.
                await shopping.load()
                // Envoie une pesée saisie hors ligne lors d'une session précédente.
                await progress.syncPending()
                // Envoie les séries saisies hors ligne, puis relit le programme de la semaine.
                await workouts.load()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await workouts.syncPending() }
                }
            }
            .onChange(of: profile) { _, newValue in
                viewModel.update(newValue)
                mealPlan.update(newValue)
                progress.update(goal: newValue.goal)
            }
    }
}

#Preview {
    RootView(remote: nil, auth: nil)
}
