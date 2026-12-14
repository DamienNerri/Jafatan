import SwiftUI
import JafatanCore

/// Questionnaire de profil en plusieurs écrans.
struct OnboardingView: View {
    @StateObject private var viewModel: OnboardingViewModel
    private let onFinish: (UserProfile) -> Void
    private let onCancel: (() -> Void)?

    init(
        save: @escaping (UserProfile) throws -> Void,
        existing: UserProfile? = nil,
        onCancel: (() -> Void)? = nil,
        onFinish: @escaping (UserProfile) -> Void
    ) {
        _viewModel = StateObject(wrappedValue: OnboardingViewModel(save: save, existing: existing))
        self.onFinish = onFinish
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    stepContent
                    if let error = viewModel.errorMessage {
                        ErrorLabel(message: error)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)

            footer
        }
        .padding()
        .background(Color.jafBackground.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: viewModel.step)
        .sensoryFeedback(.selection, trigger: viewModel.step)
    }

    // MARK: - En-tête et pied

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ProgressView(value: viewModel.progress)
                    .tint(Color.accentColor)
                if let onCancel {
                    Button("Annuler", action: onCancel)
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }
            Text(viewModel.step.title)
                .font(.largeTitle.bold())
                .foregroundStyle(Color.jafTextPrimary)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if !viewModel.isFirstStep {
                Button("Retour") { viewModel.back() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
            Button {
                if viewModel.isLastStep {
                    if let profile = viewModel.finish() { onFinish(profile) }
                } else {
                    viewModel.next()
                }
            } label: {
                Text(viewModel.isLastStep ? "C'est parti !" : "Continuer")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    // MARK: - Écrans

    @ViewBuilder
    private var stepContent: some View {
        switch viewModel.step {
        case .aboutYou:
            Text("Quelques infos pour calculer tes besoins au plus juste.")
                .foregroundStyle(Color.jafTextSecondary)
            ForEach(Sex.allCases, id: \.self) { sex in
                OptionRow(title: sex.label, detail: nil, isSelected: viewModel.sex == sex) {
                    viewModel.sex = sex
                }
            }
            NumberField(title: "Âge", unit: "ans", text: $viewModel.ageText, keyboard: .numberPad)
        case .measurements:
            Text("Pas besoin d'être précis au gramme près.")
                .foregroundStyle(Color.jafTextSecondary)
            NumberField(title: "Poids", unit: "kg", text: $viewModel.weightText, keyboard: .decimalPad)
            NumberField(title: "Taille", unit: "cm", text: $viewModel.heightText, keyboard: .decimalPad)
        case .activity:
            Text("Compte tout : ton boulot, tes déplacements et tes séances de sport.")
                .foregroundStyle(Color.jafTextSecondary)
            ForEach(ActivityLevel.allCases, id: \.self) { level in
                OptionRow(title: level.label, detail: level.detail, isSelected: viewModel.activity == level) {
                    viewModel.activity = level
                }
            }
        case .goal:
            ForEach(Goal.allCases, id: \.self) { goal in
                OptionRow(title: goal.label, detail: goal.detail, isSelected: viewModel.goal == goal) {
                    viewModel.goal = goal
                }
            }
        case .pace:
            Text("Un rythme régulier, c'est celui qu'on tient sur la durée.")
                .foregroundStyle(Color.jafTextSecondary)
            ForEach(Pace.allCases, id: \.self) { pace in
                OptionRow(
                    title: pace.label,
                    detail: pace.detail(for: viewModel.goal ?? .loseWeight),
                    isSelected: viewModel.pace == pace
                ) {
                    viewModel.pace = pace
                }
            }
        case .foodDiet:
            Text("Pour des menus qui te ressemblent, sans mauvaise surprise.")
                .foregroundStyle(Color.jafTextSecondary)
            FoodDietSection(viewModel: viewModel.food)
        case .foodCooking:
            Text("On adapte les recettes à ton temps et à ton budget.")
                .foregroundStyle(Color.jafTextSecondary)
            FoodCookingSection(viewModel: viewModel.food)
        case .sportLevel:
            Text("Pour un programme à ta mesure, ni trop facile ni trop dur.")
                .foregroundStyle(Color.jafTextSecondary)
            SportLevelSection(viewModel: viewModel.sport)
        case .sportWeek:
            Text("Ton matériel et ton agenda : on s'adapte à ta vraie vie.")
                .foregroundStyle(Color.jafTextSecondary)
            SportWeekSection(viewModel: viewModel.sport)
        case .summary:
            if let targets = viewModel.targets {
                Text("Voilà ton plan de route. On y va ensemble 💪")
                    .foregroundStyle(Color.jafTextSecondary)
                TargetsView(targets: targets)
            }
        }
    }
}

// MARK: - Composants

/// Choix sous forme de carte, avec coche.
struct OptionRow: View {
    let title: String
    let detail: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(Color.jafTextPrimary)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.jafTextSecondary)
            }
            .jafCardStyle()
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: isSelected ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Champ numérique avec son unité.
struct NumberField: View {
    let title: String
    let unit: String
    @Binding var text: String
    let keyboard: UIKeyboardType

    var body: some View {
        HStack {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.jafTextPrimary)
            Spacer()
            TextField("0", text: $text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .font(.jafNumber(.title2))
                .foregroundStyle(Color.jafTextPrimary)
                .frame(maxWidth: 120)
            Text(unit)
                .foregroundStyle(Color.jafTextSecondary)
        }
        .jafCardStyle()
    }
}

/// Affichage des cibles : calories en grand, puis les macros.
struct TargetsView: View {
    let targets: NutritionTargets

    var body: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Calories par jour")
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
                Text("\(targets.calories) kcal")
                    .font(.jafNumber(.largeTitle))
                    .foregroundStyle(Color.accentColor)
            }
            .jafCardStyle()

            HStack(spacing: 12) {
                MacroTile(name: "Protéines", grams: targets.proteinG, color: .jafProtein)
                MacroTile(name: "Glucides", grams: targets.carbsG, color: .jafCarbs)
                MacroTile(name: "Lipides", grams: targets.fatG, color: .jafFat)
            }
        }
    }
}

struct MacroTile: View {
    let name: String
    let grams: Int
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.caption)
                .foregroundStyle(Color.jafTextSecondary)
            Text("\(grams) g")
                .font(.jafNumber(.title3))
                .foregroundStyle(color)
        }
        .jafCardStyle()
    }
}

#Preview {
    OnboardingView(save: { _ in }) { _ in }
}
