import SwiftUI
import JafatanCore

/// Décide quoi afficher au lancement : la connexion sans session, puis le questionnaire si aucun profil
/// n'est enregistré, sinon l'accueil.
@MainActor
final class RootViewModel: ObservableObject {
    enum AuthState: Equatable {
        case loading
        case missingConfig
        case signedOut
        case signedIn(AuthUser)
    }

    @Published private(set) var authState: AuthState = .loading
    @Published private(set) var profile: UserProfile?
    @Published var isEditingProfile = false

    let store: ProfileStore
    /// `nil` quand la configuration Supabase est absente.
    let auth: AuthService?

    init(store: ProfileStore, auth: AuthService?) {
        self.store = store
        self.auth = auth
    }

    /// Restaure la session enregistrée (Keychain) au lancement.
    func restoreSession() async {
        guard let auth else {
            authState = .missingConfig
            return
        }
        if let user = await auth.currentUser() {
            authState = .signedIn(user)
        } else {
            authState = .signedOut
        }
    }

    func didSignIn(_ user: AuthUser) {
        authState = .signedIn(user)
    }

    /// Ferme la session. Même si le serveur ne répond pas, on revient à l'écran de connexion.
    func signOut() async {
        try? await auth?.signOut()
        isEditingProfile = false
        authState = auth == nil ? .missingConfig : .signedOut
    }

    /// Charge le profil enregistré. Un fichier illisible renvoie au questionnaire.
    func load() {
        profile = try? store.load()
    }

    func didSave(_ profile: UserProfile) {
        self.profile = profile
        isEditingProfile = false
    }
}

struct RootView: View {
    @StateObject private var viewModel: RootViewModel

    init(store: ProfileStore = ProfileStorage.defaultStore(), auth: AuthService?) {
        _viewModel = StateObject(wrappedValue: RootViewModel(store: store, auth: auth))
    }

    var body: some View {
        Group {
            switch viewModel.authState {
            case .loading:
                ProgressView()
                    .tint(Color.accentColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.jafBackground.ignoresSafeArea())
            case .missingConfig:
                MissingConfigView()
            case .signedOut:
                if let auth = viewModel.auth {
                    LoginView(auth: auth) { viewModel.didSignIn($0) }
                } else {
                    MissingConfigView()
                }
            case .signedIn:
                signedInContent
            }
        }
        .task { await viewModel.restoreSession() }
        .onAppear { viewModel.load() }
    }

    @ViewBuilder
    private var signedInContent: some View {
        if let profile = viewModel.profile {
            HomeScreen(
                profile: profile,
                onEditProfile: { viewModel.isEditingProfile = true },
                onSignOut: { Task { await viewModel.signOut() } }
            )
            .fullScreenCover(isPresented: $viewModel.isEditingProfile) {
                OnboardingView(
                    store: viewModel.store,
                    existing: profile,
                    onCancel: { viewModel.isEditingProfile = false },
                    onFinish: { viewModel.didSave($0) }
                )
            }
        } else {
            OnboardingView(store: viewModel.store) { viewModel.didSave($0) }
        }
    }
}

/// Garde le ViewModel de l'accueil synchronisé avec le profil courant.
private struct HomeScreen: View {
    let profile: UserProfile
    let onEditProfile: () -> Void
    let onSignOut: () -> Void
    @StateObject private var viewModel: HomeViewModel

    init(profile: UserProfile, onEditProfile: @escaping () -> Void, onSignOut: @escaping () -> Void) {
        self.profile = profile
        self.onEditProfile = onEditProfile
        self.onSignOut = onSignOut
        _viewModel = StateObject(wrappedValue: HomeViewModel(profile: profile))
    }

    var body: some View {
        HomeView(viewModel: viewModel, onEditProfile: onEditProfile, onSignOut: onSignOut)
            .onChange(of: profile) { _, newValue in
                viewModel.update(newValue)
            }
    }
}

#Preview {
    RootView(auth: nil)
}
