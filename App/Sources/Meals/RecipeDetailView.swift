import SwiftUI
import JafatanCore

/// Détail d'une recette : durée, portions, valeurs du repas, ingrédients mis à l'échelle et étapes.
/// Le cœur de la barre de navigation ajoute ou retire la recette des favoris.
struct RecipeDetailView: View {
    @StateObject private var viewModel: RecipeDetailViewModel
    @State private var isCooking = false

    init(viewModel: RecipeDetailViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let mealLabel = viewModel.mealLabel {
                    Text(mealLabel.uppercased())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                Text(viewModel.title)
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.jafTextPrimary)

                HStack(spacing: 16) {
                    Label(viewModel.durationText, systemImage: "clock")
                    Label(viewModel.servingsText, systemImage: "person.2")
                }
                .font(.subheadline)
                .foregroundStyle(Color.jafTextSecondary)

                Button {
                    isCooking = true
                } label: {
                    Label("Lancer le mode cuisine", systemImage: "frying.pan")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)

                if let error = viewModel.favoriteError {
                    ErrorLabel(message: error)
                }

                if let values = viewModel.values {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(MealPlanViewModel.kcalText(values))
                            .font(.jafNumber(.title2))
                            .foregroundStyle(Color.accentColor)
                        MacrosLine(values: values)
                    }
                    .jafCardStyle()
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Ingrédients")
                    ForEach(viewModel.ingredients) { line in
                        HStack(alignment: .firstTextBaseline) {
                            Text(line.quantityText)
                                .font(.jafNumber(.body))
                                .foregroundStyle(Color.jafTextPrimary)
                                .frame(minWidth: 90, alignment: .leading)
                            Text(line.name)
                                .font(.body)
                                .foregroundStyle(Color.jafTextPrimary)
                        }
                    }
                }
                .jafCardStyle()

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle("Étapes")
                    ForEach(viewModel.steps) { step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(step.id)")
                                .font(.jafNumber(.headline))
                                .foregroundStyle(Color.accentColor)
                            Text(step.text)
                                .font(.body)
                                .foregroundStyle(Color.jafTextPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Bon appétit, tu gères !")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                        .padding(.top, 4)
                }
                .jafCardStyle()
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $isCooking) {
            CookingModeView(viewModel: viewModel.cookingModeViewModel(
                screen: UIApplicationScreenAwake(),
                notifications: UserNotificationTimerScheduler()
            ))
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.canFavorite {
                    Button {
                        Task { await viewModel.toggleFavorite() }
                    } label: {
                        if viewModel.isTogglingFavorite {
                            ProgressView()
                                .tint(Color.accentColor)
                        } else {
                            Image(systemName: viewModel.isFavorite ? "heart.fill" : "heart")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .disabled(viewModel.isTogglingFavorite)
                    .accessibilityLabel(viewModel.favoriteLabel)
                }
            }
        }
    }
}
