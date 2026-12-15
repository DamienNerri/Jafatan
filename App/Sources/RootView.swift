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
    @Published var isEditingSport = false
    @Published var isShowingSettings = false

    let repository: ProfileRepository
    /// `nil` quand la configuration Supabase est absente.
    let auth: AuthService?

    init(store: ProfileStore, remote: RemoteProfileStore?, auth: AuthService?) {
        self.repository = ProfileRepository(local: store, remote: remote)
        self.auth = auth
    }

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

    /// L'écran des préférences a enregistré : on le ferme puis on envoie au serveur.
    func didSaveFood() async {
        isEditingFood = false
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
        resetSession()
    }

    /// E-mail du compte, pour l'affichage dans les Réglages.
    func currentEmail() async -> String? {
        await auth?.currentEmail()
    }

    private func resetSession() {
        isEditingProfile = false
        isEditingFood = false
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

    init(store: ProfileStore = ProfileStorage.defaultStore(), remote: RemoteProfileStore?, auth: AuthService?) {
        _viewModel = StateObject(wrappedValue: RootViewModel(store: store, remote: remote, auth: auth))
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
        if let profile = viewModel.profile {
            NavigationStack {
                HomeScreen(
                    profile: profile,
                    onEditFood: { viewModel.isEditingFood = true },
                    onEditSport: { viewModel.isEditingSport = true },
                    onOpenSettings: { viewModel.isShowingSettings = true }
                )
                .navigationDestination(isPresented: $viewModel.isShowingSettings) {
                    SettingsScreen(root: viewModel)
                }
            }
            .sheet(isPresented: $viewModel.isEditingFood) {
                FoodPreferencesView(
                    existing: profile.food,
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

/// Garde le ViewModel de l'accueil synchronisé avec le profil courant.
private struct HomeScreen: View {
    let profile: UserProfile
    let onEditFood: () -> Void
    let onEditSport: () -> Void
    let onOpenSettings: () -> Void
    @StateObject private var viewModel: HomeViewModel

    init(
        profile: UserProfile,
        onEditFood: @escaping () -> Void,
        onEditSport: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.profile = profile
        self.onEditFood = onEditFood
        self.onEditSport = onEditSport
        self.onOpenSettings = onOpenSettings
        _viewModel = StateObject(wrappedValue: HomeViewModel(profile: profile))
    }

    var body: some View {
        HomeView(
            viewModel: viewModel,
            onEditFood: onEditFood,
            onEditSport: onEditSport,
            onOpenSettings: onOpenSettings
        )
            .onChange(of: profile) { _, newValue in
                viewModel.update(newValue)
            }
    }
}

#Preview {
    RootView(remote: nil, auth: nil)
}
