import SwiftUI
import JafatanCore

/// Ligne d'un repas : type, titre de la recette, kcal et macros calculés en code.
/// Un tap ouvre le détail de la recette ; un appui long sur un repas prévu propose
/// « Noter ce repas », « Propose-moi autre chose » et « Mettre une recette favorite ».
struct MealRowView: View {
    let row: MealRowModel
    let plan: StoredMealPlan
    @ObservedObject var viewModel: MealPlanViewModel
    var favorites: FavoritesViewModel?
    @State private var isPickingFavorite = false
    @State private var isLogging = false

    static let replaceTitle = "Propose-moi autre chose"
    static let favoriteTitle = "Mettre une recette favorite"

    var body: some View {
        Group {
            if let recipe = row.recipe {
                NavigationLink {
                    RecipeDetailView(viewModel: RecipeDetailViewModel(
                        recipe: recipe, meal: row.meal, plan: plan, favorites: favorites
                    ))
                } label: {
                    content(showChevron: true)
                }
                .buttonStyle(.plain)
            } else {
                content(showChevron: false)
            }
        }
        .contextMenu {
            if row.canLog {
                Button {
                    isLogging = true
                } label: {
                    Label(MealLogView.title, systemImage: "checkmark.circle")
                }
                .disabled(viewModel.isBusyWithMeal)
            }
            if row.canReplace {
                Button {
                    Task { await viewModel.replace(row) }
                } label: {
                    Label(Self.replaceTitle, systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(viewModel.isBusyWithMeal)
                if favorites != nil {
                    Button {
                        isPickingFavorite = true
                    } label: {
                        Label(Self.favoriteTitle, systemImage: "heart")
                    }
                    .disabled(viewModel.isBusyWithMeal)
                }
            }
        }
        .accessibilityActions {
            if row.canLog && !viewModel.isBusyWithMeal {
                Button(MealLogView.title) {
                    isLogging = true
                }
            }
            if row.canReplace && !viewModel.isBusyWithMeal {
                Button(Self.replaceTitle) {
                    Task { await viewModel.replace(row) }
                }
                if favorites != nil {
                    Button(Self.favoriteTitle) {
                        isPickingFavorite = true
                    }
                }
            }
        }
        .sheet(isPresented: $isPickingFavorite) {
            if let favorites {
                FavoritePickerSheet(row: row, mealPlan: viewModel, favorites: favorites)
            }
        }
        .sheet(isPresented: $isLogging) {
            if let logModel = viewModel.logViewModel(for: row, favorites: favorites?.favorites) {
                MealLogView(viewModel: logModel)
            }
        }
    }

    private func content(showChevron: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(row.meal.mealType.label.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Text(row.title)
                    .strikethrough(row.isReplaced || row.isSkipped)
                    .font(.headline)
                    .foregroundStyle(Color.jafTextPrimary)
                    .multilineTextAlignment(.leading)
                if let status = row.statusText {
                    Text(status)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(row.isEaten ? Color.jafSuccess : Color.jafTextSecondary)
                }
                if let values = row.values {
                    MacrosLine(values: values)
                } else {
                    Text("Valeurs indisponibles pour ce repas")
                        .font(.caption)
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }
            Spacer(minLength: 8)
            if viewModel.isReplacing(row) {
                ProgressView()
                    .tint(Color.accentColor)
                    .accessibilityLabel("On te cherche une autre recette…")
            } else if !row.isSkipped, let values = row.values {
                Text(MealPlanViewModel.kcalText(values))
                    .font(.jafNumber(.subheadline))
                    .foregroundStyle(Color.jafTextPrimary)
            }
            if showChevron {
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.jafTextSecondary)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

/// Protéines, glucides et lipides, aux couleurs du catalogue d'assets.
struct MacrosLine: View {
    let values: NutritionValues

    var body: some View {
        HStack(spacing: 10) {
            macro("P", values.proteinG, Color.jafProtein)
            macro("G", values.carbsG, Color.jafCarbs)
            macro("L", values.fatG, Color.jafFat)
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MealPlanViewModel.macrosText(values))
    }

    private func macro(_ letter: String, _ grams: Double, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(letter) \(Int(grams.rounded())) g")
                .foregroundStyle(Color.jafTextSecondary)
        }
    }
}

/// Carte d'un jour : repas puis total du jour face à la cible.
struct DayCard: View {
    let day: DayModel
    let plan: StoredMealPlan
    @ObservedObject var viewModel: MealPlanViewModel
    var favorites: FavoritesViewModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(day.label)
                .font(.headline)
                .foregroundStyle(Color.jafTextPrimary)
            if day.meals.isEmpty {
                Text("Aucun repas prévu ce jour-là.")
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
            } else {
                ForEach(day.meals) { row in
                    MealRowView(row: row, plan: plan, viewModel: viewModel, favorites: favorites)
                    if row.id != day.meals.last?.id {
                        Divider()
                    }
                }
                if let total = day.total {
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Total du jour")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.jafTextPrimary)
                            Text(viewModel.gapText(total))
                                .font(.caption)
                                .foregroundStyle(Color.jafTextSecondary)
                        }
                        Spacer()
                        Text(viewModel.totalText(total))
                            .font(.jafNumber(.subheadline))
                            .foregroundStyle(Color.accentColor)
                    }
                    MacrosLine(values: total)
                }
            }
        }
        .jafCardStyle()
    }
}

/// Bouton « Générer mon plan » avec son état de chargement.
struct GeneratePlanButton: View {
    @ObservedObject var viewModel: MealPlanViewModel
    var title = "Générer mon plan"

    var body: some View {
        Button {
            Task { await viewModel.generate() }
        } label: {
            HStack(spacing: 8) {
                if viewModel.isGenerating {
                    ProgressView()
                    Text("On prépare tes menus…")
                } else {
                    Image(systemName: "sparkles")
                    Text(title)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(viewModel.isGenerating)
    }
}
