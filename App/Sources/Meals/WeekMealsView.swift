import SwiftUI
import JafatanCore

/// Repas de la semaine : 7 jours, repas par jour et bouton « Générer mon plan ».
struct WeekMealsView: View {
    @ObservedObject var viewModel: MealPlanViewModel
    var favorites: FavoritesViewModel?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Tes repas de la semaine")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.jafTextPrimary)

                MealPlanStatusBanner(viewModel: viewModel)

                GeneratePlanButton(
                    viewModel: viewModel,
                    title: viewModel.plan == nil ? "Générer mon plan" : "Générer un nouveau plan"
                )

                if let plan = viewModel.plan {
                    ForEach(viewModel.dayModels) { day in
                        DayCard(day: day, plan: plan, viewModel: viewModel, favorites: favorites)
                    }
                } else if viewModel.isLoading {
                    ProgressView()
                        .tint(Color.accentColor)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Pas encore de plan : lance-toi, ta semaine de menus t'attend !")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.load() }
    }
}

/// Bandeau hors ligne et message d'erreur, partagés par l'accueil et la semaine.
struct MealPlanStatusBanner: View {
    @ObservedObject var viewModel: MealPlanViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if viewModel.isOffline && viewModel.plan != nil {
                Label(MealPlanViewModel.offlineMessage, systemImage: "wifi.slash")
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            if let error = viewModel.errorMessage {
                ErrorLabel(message: error)
            }
            if let message = viewModel.logMessage {
                HStack(alignment: .top) {
                    Label(message, systemImage: "checkmark.seal.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafSuccess)
                    Spacer()
                    Button {
                        viewModel.dismissLogMessage()
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    .accessibilityLabel("Fermer")
                }
            }
        }
    }
}
