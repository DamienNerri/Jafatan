import SwiftUI
import JafatanCore

/// Écran d'édition des préférences alimentaires, ouvert depuis l'accueil.
struct FoodPreferencesView: View {
    @StateObject private var viewModel: FoodPreferencesViewModel
    private let onCancel: () -> Void
    private let onSaved: (FoodPreferences) -> Void
    /// Message facultatif en haut de l'écran (par exemple avant la première génération des menus).
    private let introMessage: String?

    init(
        existing: FoodPreferences?,
        introMessage: String? = nil,
        save: @escaping (FoodPreferences) throws -> Void,
        onCancel: @escaping () -> Void,
        onSaved: @escaping (FoodPreferences) -> Void
    ) {
        _viewModel = StateObject(wrappedValue: FoodPreferencesViewModel(existing: existing, save: save))
        self.onCancel = onCancel
        self.onSaved = onSaved
        self.introMessage = introMessage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Tes préférences")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.jafTextPrimary)
                Spacer()
                Button("Annuler", action: onCancel)
                    .foregroundStyle(Color.jafTextSecondary)
            }

            if let introMessage {
                Label(introMessage, systemImage: "fork.knife")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    FoodDietSection(viewModel: viewModel)
                    FoodCookingSection(viewModel: viewModel)
                    if let error = viewModel.errorMessage ?? viewModel.validationError.map(FoodPreferencesViewModel.message(for:)) {
                        ErrorLabel(message: error)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)

            Button {
                if let saved = viewModel.submit() { onSaved(saved) }
            } label: {
                Text("Enregistrer").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding()
        .background(Color.jafBackground.ignoresSafeArea())
    }
}

// MARK: - Sections (partagées avec le questionnaire)

/// Régime, allergènes, autres intolérances et aliments refusés.
struct FoodDietSection: View {
    @ObservedObject var viewModel: FoodPreferencesViewModel

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Ton régime")
            ForEach(Diet.allCases, id: \.self) { diet in
                OptionRow(title: diet.label, detail: diet.detail, isSelected: viewModel.diet == diet) {
                    viewModel.diet = diet
                }
            }

            SectionTitle("Allergies et intolérances")
            Text("On n'en mettra jamais dans tes menus.")
                .font(.subheadline)
                .foregroundStyle(Color.jafTextSecondary)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Allergen.allCases, id: \.self) { allergen in
                    Chip(title: allergen.label, isSelected: viewModel.allergens.contains(allergen)) {
                        viewModel.toggle(allergen)
                    }
                }
            }
            TextField("Autre allergie ou intolérance (facultatif)", text: $viewModel.otherIntolerances, axis: .vertical)
                .lineLimit(1...3)
                .foregroundStyle(Color.jafTextPrimary)
                .jafCardStyle()

            SectionTitle("Aliments que tu refuses")
            HStack {
                TextField("Ex. : brocoli", text: $viewModel.newRefusedFood)
                    .submitLabel(.done)
                    .onSubmit { viewModel.addRefusedFood() }
                    .foregroundStyle(Color.jafTextPrimary)
                Button("Ajouter") { viewModel.addRefusedFood() }
                    .disabled(viewModel.newRefusedFood.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .jafCardStyle()
            if let error = viewModel.refusedFoodError {
                ErrorLabel(message: error)
            }
            if !viewModel.refusedFoods.isEmpty {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(viewModel.refusedFoods, id: \.self) { food in
                        Chip(title: food, isSelected: true, systemImage: "xmark") {
                            viewModel.removeRefusedFood(food)
                        }
                        .accessibilityHint("Retirer de la liste")
                    }
                }
            }
        }
    }
}

/// Temps de cuisine, budget, batch cooking et nombre de repas.
struct FoodCookingSection: View {
    @ObservedObject var viewModel: FoodPreferencesViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("En cuisine")
            Stepper(value: $viewModel.maxCookingMinutes, in: 5...FoodPreferences.cookingMinutesRange.upperBound, step: 5) {
                LabeledValue(title: "Temps max par repas", value: "\(viewModel.maxCookingMinutes) min")
            }
            .jafCardStyle()

            Stepper(value: $viewModel.mealsPerDay, in: FoodPreferences.mealsPerDayRange) {
                LabeledValue(title: "Repas par jour", value: "\(viewModel.mealsPerDay)")
            }
            .jafCardStyle()

            VStack(alignment: .leading, spacing: 8) {
                Text("Budget courses")
                    .font(.headline)
                    .foregroundStyle(Color.jafTextPrimary)
                Picker("Budget courses", selection: $viewModel.budget) {
                    ForEach(Budget.allCases, id: \.self) { budget in
                        Text(budget.label).tag(budget)
                    }
                }
                .pickerStyle(.segmented)
            }
            .jafCardStyle()

            Toggle(isOn: $viewModel.batchCooking) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Batch cooking")
                        .font(.headline)
                        .foregroundStyle(Color.jafTextPrimary)
                    Text("Cuisiner en avance pour plusieurs jours")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }
            .tint(Color.accentColor)
            .jafCardStyle()
        }
    }
}

// MARK: - Composants

struct SectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.title3.bold())
            .foregroundStyle(Color.jafTextPrimary)
            .padding(.top, 4)
    }
}

struct LabeledValue: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.jafTextPrimary)
            Spacer()
            Text(value)
                .font(.jafNumber(.title3))
                .foregroundStyle(Color.accentColor)
        }
    }
}

/// Pastille sélectionnable.
struct Chip: View {
    let title: String
    let isSelected: Bool
    var systemImage: String?
    let action: () -> Void

    init(title: String, isSelected: Bool, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.bold())
                }
            }
            .foregroundStyle(isSelected ? Color.accentColor : Color.jafTextPrimary)
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .background(Color.jafCard, in: Capsule())
            .overlay(Capsule().stroke(Color.accentColor, lineWidth: isSelected ? 2 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Message d'erreur de la charte.
struct ErrorLabel: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(Color.jafAlert)
    }
}

#Preview {
    FoodPreferencesView(existing: nil, save: { _ in }, onCancel: {}, onSaved: { _ in })
}
