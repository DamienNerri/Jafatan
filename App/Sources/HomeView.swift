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

    /// Résumé des préférences alimentaires, ou invitation à les remplir.
    var foodSummary: String {
        guard let food = profile.food else {
            return "Dis-nous ce que tu aimes manger pour des menus faits pour toi."
        }
        var parts = [
            food.diet.label,
            "\(food.mealsPerDay) repas par jour",
            "\(food.maxCookingMinutes) min max",
        ]
        if !food.allergens.isEmpty || !food.otherIntolerances.isEmpty {
            parts.append("allergies prises en compte")
        }
        return parts.joined(separator: " · ")
    }

    /// Résumé des préférences sport, ou invitation à les remplir.
    var sportSummary: String {
        guard let sport = profile.sport else {
            return "Parle-nous de ton sport pour un programme taillé pour toi."
        }
        let sessions = sport.sessionsPerWeek
        var parts = [
            sport.level.label,
            "\(sessions) séance\(sessions > 1 ? "s" : "") par semaine",
            "\(sport.sessionMinutes) min",
        ]
        let fixed = sport.fixedActivities.count
        if fixed > 0 {
            parts.append("\(fixed) activité\(fixed > 1 ? "s" : "") fixe\(fixed > 1 ? "s" : "")")
        }
        return parts.joined(separator: " · ")
    }

    func update(_ profile: UserProfile) {
        self.profile = profile
    }
}

struct HomeView: View {
    @ObservedObject var viewModel: HomeViewModel
    let onEditProfile: () -> Void
    let onEditFood: () -> Void
    let onEditSport: () -> Void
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
                PreferencesCard(
                    systemImage: "fork.knife",
                    title: "Mes préférences alimentaires",
                    summary: viewModel.foodSummary,
                    action: onEditFood
                )
                PreferencesCard(
                    systemImage: "figure.run",
                    title: "Ton sport",
                    summary: viewModel.sportSummary,
                    action: onEditSport
                )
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

/// Carte cliquable de l'accueil qui résume des préférences et ouvre leur écran d'édition.
private struct PreferencesCard: View {
    let systemImage: String
    let title: String
    let summary: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color.jafTextPrimary)
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.jafTextSecondary)
            }
            .jafCardStyle()
        }
        .buttonStyle(.plain)
    }
}
