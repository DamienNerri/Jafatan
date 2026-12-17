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
    @ObservedObject var mealPlan: MealPlanViewModel
    var favorites: FavoritesViewModel?
    var shopping: ShoppingListViewModel?
    var progress: ProgressViewModel?
    var groups: GroupsViewModel?
    var workouts: WorkoutPlanViewModel?
    let onEditFood: () -> Void
    let onEditSport: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Jafatan")
                    .font(.system(.largeTitle, design: .rounded).bold())
                    .foregroundStyle(Color.accentColor)
                Text(viewModel.greeting)
                    .font(.title3)
                    .foregroundStyle(Color.jafTextPrimary)
                TodaySection(mealPlan: mealPlan, favorites: favorites, shopping: shopping)
                if let workouts {
                    WorkoutTodaySection(workouts: workouts)
                }
                TargetsView(targets: viewModel.targets)
                if let progress {
                    NavigationLink {
                        WeightProgressView(viewModel: progress)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.xyaxis.line")
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Progression")
                                    .font(.headline)
                                    .foregroundStyle(Color.jafTextPrimary)
                                Text("Note ta pesée et suis ta courbe de poids.")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.jafTextSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Color.jafTextSecondary)
                        }
                        .jafCardStyle()
                    }
                    .buttonStyle(.plain)
                }
                if let groups {
                    NavigationLink {
                        GroupsView(viewModel: groups)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.3.fill")
                                .font(.title2)
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Groupe d'amis")
                                    .font(.headline)
                                    .foregroundStyle(Color.jafTextPrimary)
                                Text("Motive-toi avec tes amis, tu choisis ce que tu partages.")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.jafTextSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(Color.jafTextSecondary)
                        }
                        .jafCardStyle()
                    }
                    .buttonStyle(.plain)
                }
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
                Button(action: onOpenSettings) {
                    Label("Réglages", systemImage: "gearshape")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Réglages")
            }
        }
    }
}

/// Repas du jour (kcal et macros calculés en code, total face à la cible) et accès à la semaine.
private struct TodaySection: View {
    @ObservedObject var mealPlan: MealPlanViewModel
    var favorites: FavoritesViewModel?
    var shopping: ShoppingListViewModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Aujourd'hui")
            MealPlanStatusBanner(viewModel: mealPlan)
            if let plan = mealPlan.plan {
                if let today = mealPlan.todayModel {
                    DayCard(day: today, plan: plan, viewModel: mealPlan, favorites: favorites)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Ton plan ne couvre pas aujourd'hui : prépare ta nouvelle semaine !")
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                        GeneratePlanButton(viewModel: mealPlan)
                    }
                    .jafCardStyle()
                }
            } else if mealPlan.isLoading {
                ProgressView()
                    .tint(Color.accentColor)
                    .frame(maxWidth: .infinity)
                    .jafCardStyle()
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tes menus de la semaine, calés sur tes cibles, en un tap.")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                    GeneratePlanButton(viewModel: mealPlan)
                }
                .jafCardStyle()
            }
            NavigationLink {
                WeekMealsView(viewModel: mealPlan, favorites: favorites)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "calendar")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    Text("Mes repas de la semaine")
                        .font(.headline)
                        .foregroundStyle(Color.jafTextPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.jafTextSecondary)
                }
                .jafCardStyle()
            }
            .buttonStyle(.plain)
            if let shopping {
                NavigationLink {
                    ShoppingListView(viewModel: shopping)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "cart.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        Text("Liste de courses")
                            .font(.headline)
                            .foregroundStyle(Color.jafTextPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    .jafCardStyle()
                }
                .buttonStyle(.plain)
            }
            if let favorites {
                NavigationLink {
                    FavoritesView(viewModel: favorites)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        Text("Mes recettes favorites")
                            .font(.headline)
                            .foregroundStyle(Color.jafTextPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    .jafCardStyle()
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Séance du jour (à côté des repas) et accès au programme de la semaine (JAF-31).
private struct WorkoutTodaySection: View {
    @ObservedObject var workouts: WorkoutPlanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Séance du jour")
            TodayWorkoutCard(viewModel: workouts)
            NavigationLink {
                WeekWorkoutsView(viewModel: workouts)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    Text("Mon programme de la semaine")
                        .font(.headline)
                        .foregroundStyle(Color.jafTextPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.jafTextSecondary)
                }
                .jafCardStyle()
            }
            .buttonStyle(.plain)
        }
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
