import SwiftUI
import JafatanCore

/// État de l'écran d'accueil : affiche les cibles du profil enregistré.
@MainActor
final class HomeViewModel: ObservableObject {
    @Published private(set) var profile: UserProfile

    init(profile: UserProfile) {
        self.profile = profile
    }

    var greeting: String {
        switch profile.goal {
        case .loseWeight: return "Salut ! Voici tes cibles pour avancer vers ton objectif 💪"
        case .gainMass: return "Salut ! Voici tes cibles pour prendre du muscle 💪"
        }
    }

    var targets: NutritionTargets { profile.targets }

    var caloriesText: String { "\(targets.calories) kcal" }

    func update(_ profile: UserProfile) {
        self.profile = profile
    }
}

struct HomeView: View {
    @ObservedObject var viewModel: HomeViewModel
    let onEditProfile: () -> Void
    let onSignOut: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Jafatan")
                    .font(.system(.largeTitle, design: .rounded).bold())
                    .foregroundStyle(Color.accentColor)
                Text(viewModel.greeting)
                    .font(.title3)
                    .foregroundStyle(Color.jafTextPrimary)
                TargetsView(targets: viewModel.targets)
                Button(action: onEditProfile) {
                    Label("Modifier mon profil", systemImage: "person.crop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Button(action: onSignOut) {
                    Label("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.jafTextSecondary)
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
    }
}
