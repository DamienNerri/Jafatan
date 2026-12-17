import SwiftUI
import JafatanCore

/// Mes recettes favorites : consultables hors ligne (cache du compte), un tap ouvre le détail.
struct FavoritesView: View {
    @ObservedObject var viewModel: FavoritesViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Mes recettes favorites")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.jafTextPrimary)

                if viewModel.isOffline && viewModel.favorites != nil {
                    Label(FavoritesViewModel.offlineMessage, systemImage: "wifi.slash")
                        .font(.caption)
                        .foregroundStyle(Color.jafTextSecondary)
                }
                if let error = viewModel.errorMessage {
                    ErrorLabel(message: error)
                }

                if viewModel.favorites == nil && viewModel.isLoading {
                    ProgressView()
                        .tint(Color.accentColor)
                        .frame(maxWidth: .infinity)
                } else if viewModel.rows.isEmpty {
                    Text(FavoritesViewModel.emptyMessage)
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                        .jafCardStyle()
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(viewModel.rows) { row in
                            NavigationLink {
                                RecipeDetailView(viewModel: RecipeDetailViewModel(
                                    favorite: row.recipe,
                                    foods: viewModel.favorites?.foods ?? [],
                                    favorites: viewModel
                                ))
                            } label: {
                                FavoriteRowView(row: row)
                            }
                            .buttonStyle(.plain)
                            if row.id != viewModel.rows.last?.id {
                                Divider()
                            }
                        }
                    }
                    .jafCardStyle()
                }
            }
            .padding()
        }
        .background(Color.jafBackground.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }
}

/// Ligne d'une recette favorite : titre, durée et kcal d'une portion (calculés en code).
private struct FavoriteRowView: View {
    let row: FavoriteRowModel

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.fill")
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.title)
                    .font(.headline)
                    .foregroundStyle(Color.jafTextPrimary)
                    .multilineTextAlignment(.leading)
                Text(row.durationText)
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            Spacer(minLength: 8)
            if let values = row.valuesPerServing {
                Text("\(MealPlanViewModel.kcalText(values)) / portion")
                    .font(.jafNumber(.subheadline))
                    .foregroundStyle(Color.jafTextPrimary)
            }
            Image(systemName: "chevron.right")
                .foregroundStyle(Color.jafTextSecondary)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// Feuille « Mettre une recette favorite » sur un repas prévu : les favoris, avec l'aperçu des
/// portions ajustées en code pour rester dans les calories du repas. Le serveur fait foi.
struct FavoritePickerSheet: View {
    let row: MealRowModel
    @ObservedObject var mealPlan: MealPlanViewModel
    @ObservedObject var favorites: FavoritesViewModel
    @Environment(\.dismiss) private var dismiss

    static let doesNotFitText = "Ne rentre pas dans les calories de ce repas"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("On remplace « \(row.title) » par une de tes recettes préférées, portions ajustées à ta cible.")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)

                    if let error = mealPlan.errorMessage {
                        ErrorLabel(message: error)
                    }
                    if favorites.isOffline && favorites.favorites != nil {
                        Label(FavoritesViewModel.offlineMessage, systemImage: "wifi.slash")
                            .font(.caption)
                            .foregroundStyle(Color.jafTextSecondary)
                    }

                    if favorites.rows.isEmpty {
                        if favorites.isLoading {
                            ProgressView()
                                .tint(Color.accentColor)
                                .frame(maxWidth: .infinity)
                        } else {
                            Text(FavoritesViewModel.emptyMessage)
                                .font(.subheadline)
                                .foregroundStyle(Color.jafTextSecondary)
                                .jafCardStyle()
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(favorites.rows) { favorite in
                                choice(favorite)
                                if favorite.id != favorites.rows.last?.id {
                                    Divider()
                                }
                            }
                        }
                        .jafCardStyle()
                    }
                }
                .padding()
            }
            .background(Color.jafBackground.ignoresSafeArea())
            .navigationTitle(MealRowView.favoriteTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
            .task { await favorites.load() }
        }
    }

    private func choice(_ favorite: FavoriteRowModel) -> some View {
        let servings = mealPlan.favoriteServings(
            favorite.recipe,
            foods: favorites.favorites?.foodsById ?? [:],
            for: row
        )
        return Button {
            Task {
                if await mealPlan.placeFavorite(favorite.recipe, on: row) {
                    dismiss()
                }
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(favorite.title)
                        .font(.headline)
                        .foregroundStyle(Color.jafTextPrimary)
                        .multilineTextAlignment(.leading)
                    Text(previewText(servings: servings, values: favorite.valuesPerServing))
                        .font(.caption)
                        .foregroundStyle(Color.jafTextSecondary)
                }
                Spacer(minLength: 8)
                if mealPlan.isReplacing(row) {
                    ProgressView()
                        .tint(Color.accentColor)
                } else if servings != nil {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(servings == nil || mealPlan.isBusyWithMeal)
    }

    private func previewText(servings: Double?, values: NutritionValues?) -> String {
        guard let servings else { return Self.doesNotFitText }
        let portions = RecipeDetailViewModel.servingsText(servings)
        guard let values else { return portions }
        return "\(portions) · \(Int((values.kcal * servings).rounded())) kcal"
    }
}
