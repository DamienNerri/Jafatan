import SwiftUI
import JafatanCore

/// Feuille « Noter ce repas » (JAF-23) : « Mangé comme prévu », « Autre chose » ou « Sauté ».
/// Les valeurs et l'ajustement des repas restants du jour sont calculés en code (JafatanCore).
struct MealLogView: View {
    @StateObject var viewModel: MealLogViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var isChoosingOther = false

    static let title = "Noter ce repas"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Qu'as-tu mangé pour « \(viewModel.mealTitle) » ? On ajuste la suite de ta journée en douceur.")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)

                    if let error = viewModel.errorMessage {
                        ErrorLabel(message: error)
                    }

                    if isChoosingOther {
                        otherForm
                    } else {
                        outcomeButtons
                    }
                }
                .padding()
            }
            .background(Color.jafBackground.ignoresSafeArea())
            .navigationTitle(Self.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
            .disabled(viewModel.isSaving)
        }
    }

    // MARK: - Choix

    private var outcomeButtons: some View {
        VStack(spacing: 12) {
            outcomeButton(MealOutcome.asPlanned.label, systemImage: "checkmark.circle.fill") {
                Task { await save(.asPlanned) }
            }
            outcomeButton(MealOutcome.other.label, systemImage: "fork.knife") {
                isChoosingOther = true
            }
            outcomeButton(MealOutcome.skipped.label, systemImage: "moon.zzz") {
                Task { await save(.skipped) }
            }
            if viewModel.isSaving {
                ProgressView()
                    .tint(Color.accentColor)
            }
        }
    }

    private func outcomeButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .foregroundStyle(Color.jafTextPrimary)
                .background(Color.jafCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Autre chose

    private var otherForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let choice = viewModel.choice {
                selectedChoice(choice)
            } else {
                foodSearch
                if !viewModel.favoriteRecipes.isEmpty {
                    favoritesList
                }
            }
        }
    }

    private var foodSearch: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Un aliment")
                .font(.headline)
                .foregroundStyle(Color.jafTextPrimary)
            TextField("Cherche un aliment (ex. pomme)", text: $viewModel.query)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { Task { await viewModel.search() } }
                .task(id: viewModel.query) {
                    // Petite pause pour ne pas chercher à chaque lettre.
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard !Task.isCancelled else { return }
                    await viewModel.search()
                }
            if viewModel.isSearching {
                ProgressView()
                    .tint(Color.accentColor)
            } else if let message = viewModel.searchMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            ForEach(viewModel.results) { food in
                Button {
                    viewModel.choose(.food(food))
                } label: {
                    HStack {
                        Text(food.name)
                            .foregroundStyle(Color.jafTextPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Text("\(Int(food.kcalPer100g.rounded())) kcal / 100 g")
                            .font(.caption)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .jafCardStyle()
    }

    private var favoritesList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Une recette favorite")
                .font(.headline)
                .foregroundStyle(Color.jafTextPrimary)
            ForEach(viewModel.favoriteRecipes) { recipe in
                Button {
                    viewModel.choose(.favorite(recipe))
                } label: {
                    Label(recipe.title, systemImage: "heart.fill")
                        .foregroundStyle(Color.jafTextPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .jafCardStyle()
    }

    private func selectedChoice(_ choice: MealLogViewModel.Choice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(choice.title)
                    .font(.headline)
                    .foregroundStyle(Color.jafTextPrimary)
                Spacer()
                Button("Changer") { viewModel.choice = nil }
            }
            switch choice {
            case .food:
                HStack {
                    TextField("Quantité", text: $viewModel.quantityText)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                    Picker("Unité", selection: $viewModel.unit) {
                        ForEach(viewModel.availableUnits, id: \.self) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            case .favorite:
                HStack {
                    Text("Portions")
                        .foregroundStyle(Color.jafTextPrimary)
                    TextField("1", text: $viewModel.servingsText)
                        .keyboardType(.decimalPad)
                        .textFieldStyle(.roundedBorder)
                }
            }
            if let preview = viewModel.preview {
                HStack {
                    MacrosLine(values: preview)
                    Spacer()
                    Text(MealPlanViewModel.kcalText(preview))
                        .font(.jafNumber(.subheadline))
                        .foregroundStyle(Color.jafTextPrimary)
                }
            }
            Button {
                Task { await save(.other) }
            } label: {
                HStack(spacing: 8) {
                    if viewModel.isSaving { ProgressView() }
                    Text("C'est ce que j'ai mangé")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(viewModel.preview == nil || viewModel.isSaving)
        }
        .jafCardStyle()
    }

    private func save(_ outcome: MealOutcome) async {
        if await viewModel.save(outcome) {
            dismiss()
        }
    }
}
