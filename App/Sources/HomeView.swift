import SwiftUI
import JafatanCore

/// État de l'écran d'accueil. Écran provisoire du socle, remplacé par le vrai accueil à l'étape 1.
@MainActor
final class HomeViewModel: ObservableObject {
    @Published private(set) var greeting = "Salut ! Prêt à attaquer ?"
    @Published private(set) var targets: NutritionTargets?

    /// Charge des cibles d'exemple pour vérifier le branchement avec JafatanCore.
    func loadExample() {
        guard let profile = try? BodyProfile(weightKg: 80, heightCm: 180, ageYears: 30, sex: .male, activity: .moderate) else {
            targets = nil
            return
        }
        targets = NutritionCalculator.targets(profile, goal: .loseWeight, pace: .moderate)
    }

    var caloriesText: String {
        guard let targets else { return "–" }
        return "\(targets.calories) kcal"
    }
}

struct HomeView: View {
    @StateObject private var viewModel = HomeViewModel()

    var body: some View {
        VStack(spacing: 24) {
            Text("Jafatan")
                .font(.system(.largeTitle, design: .rounded).bold())
                .foregroundStyle(Color.accentColor)
            Text(viewModel.greeting)
                .font(.title3)
            Text(viewModel.caloriesText)
                .font(.system(size: 48, weight: .bold, design: .rounded))
        }
        .padding()
        .onAppear { viewModel.loadExample() }
    }
}

#Preview {
    HomeView()
}
