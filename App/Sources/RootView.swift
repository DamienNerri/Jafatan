import SwiftUI
import JafatanCore

/// Décide quoi afficher au lancement : le questionnaire si aucun profil n'est enregistré, sinon l'accueil.
@MainActor
final class RootViewModel: ObservableObject {
    @Published private(set) var profile: UserProfile?
    @Published var isEditingProfile = false

    let store: ProfileStore

    init(store: ProfileStore) {
        self.store = store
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

    init(store: ProfileStore = ProfileStorage.defaultStore()) {
        _viewModel = StateObject(wrappedValue: RootViewModel(store: store))
    }

    var body: some View {
        Group {
            if let profile = viewModel.profile {
                HomeScreen(profile: profile) {
                    viewModel.isEditingProfile = true
                }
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
        .onAppear { viewModel.load() }
    }
}

/// Garde le ViewModel de l'accueil synchronisé avec le profil courant.
private struct HomeScreen: View {
    let profile: UserProfile
    let onEditProfile: () -> Void
    @StateObject private var viewModel: HomeViewModel

    init(profile: UserProfile, onEditProfile: @escaping () -> Void) {
        self.profile = profile
        self.onEditProfile = onEditProfile
        _viewModel = StateObject(wrappedValue: HomeViewModel(profile: profile))
    }

    var body: some View {
        HomeView(viewModel: viewModel, onEditProfile: onEditProfile)
            .onChange(of: profile) { _, newValue in
                viewModel.update(newValue)
            }
    }
}

#Preview {
    RootView()
}
