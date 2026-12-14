import SwiftUI
import JafatanCore

/// Écran d'édition des préférences sport, ouvert depuis l'accueil.
struct SportPreferencesView: View {
    @StateObject private var viewModel: SportPreferencesViewModel
    private let onCancel: () -> Void
    private let onSaved: (SportPreferences) -> Void

    init(
        existing: SportPreferences?,
        save: @escaping (SportPreferences) throws -> Void,
        onCancel: @escaping () -> Void,
        onSaved: @escaping (SportPreferences) -> Void
    ) {
        _viewModel = StateObject(wrappedValue: SportPreferencesViewModel(existing: existing, save: save))
        self.onCancel = onCancel
        self.onSaved = onSaved
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Ton sport")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Color.jafTextPrimary)
                Spacer()
                Button("Annuler", action: onCancel)
                    .foregroundStyle(Color.jafTextSecondary)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    SportLevelSection(viewModel: viewModel)
                    SportWeekSection(viewModel: viewModel)
                    if let error = viewModel.errorMessage ?? viewModel.validationError.map(SportPreferencesViewModel.message(for:)) {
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

/// Niveau, nombre de séances par semaine et durée par séance.
struct SportLevelSection: View {
    @ObservedObject var viewModel: SportPreferencesViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Ton niveau")
            ForEach(SportLevel.allCases, id: \.self) { level in
                OptionRow(title: level.label, detail: level.detail, isSelected: viewModel.level == level) {
                    viewModel.level = level
                }
            }

            SectionTitle("Tes séances")
            Stepper(value: $viewModel.sessionsPerWeek, in: SportPreferences.sessionsPerWeekRange) {
                LabeledValue(title: "Séances par semaine", value: "\(viewModel.sessionsPerWeek)")
            }
            .jafCardStyle()

            Stepper(value: $viewModel.sessionMinutes, in: SportPreferences.sessionMinutesRange, step: 5) {
                LabeledValue(title: "Durée par séance", value: "\(viewModel.sessionMinutes) min")
            }
            .jafCardStyle()
        }
    }
}

/// Équipement, exercices détestés, activités fixes et douleurs.
struct SportWeekSection: View {
    @ObservedObject var viewModel: SportPreferencesViewModel

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Ton équipement")
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Equipment.allCases, id: \.self) { item in
                    Chip(title: item.label, isSelected: viewModel.equipment.contains(item)) {
                        viewModel.toggle(item)
                    }
                }
            }

            SectionTitle("Exercices que tu détestes")
            Text("On les remplacera par d'autres qui travaillent les mêmes muscles.")
                .font(.subheadline)
                .foregroundStyle(Color.jafTextSecondary)
            HStack {
                TextField("Ex. : burpees", text: $viewModel.newDislikedExercise)
                    .submitLabel(.done)
                    .onSubmit { viewModel.addDislikedExercise() }
                    .foregroundStyle(Color.jafTextPrimary)
                Button("Ajouter") { viewModel.addDislikedExercise() }
                    .disabled(viewModel.newDislikedExercise.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .jafCardStyle()
            if let error = viewModel.dislikedExerciseError {
                ErrorLabel(message: error)
            }
            if !viewModel.dislikedExercises.isEmpty {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(viewModel.dislikedExercises, id: \.self) { exercise in
                        Chip(title: exercise, isSelected: true, systemImage: "xmark") {
                            viewModel.removeDislikedExercise(exercise)
                        }
                        .accessibilityHint("Retirer de la liste")
                    }
                }
            }

            SectionTitle("Tes activités fixes")
            Text("Piscine le mardi, foot le samedi… Ton programme se calera autour.")
                .font(.subheadline)
                .foregroundStyle(Color.jafTextSecondary)
            ForEach(Array(viewModel.fixedActivities.enumerated()), id: \.offset) { index, activity in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(activity.name)
                            .font(.headline)
                            .foregroundStyle(Color.jafTextPrimary)
                        Text("\(activity.weekday.label) · \(activity.minutes) min")
                            .font(.subheadline)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    Spacer()
                    Button {
                        viewModel.removeFixedActivity(at: index)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Color.jafTextSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Retirer \(activity.name)")
                }
                .jafCardStyle()
            }
            VStack(alignment: .leading, spacing: 12) {
                TextField("Activité, ex. : piscine", text: $viewModel.newActivityName)
                    .submitLabel(.done)
                    .foregroundStyle(Color.jafTextPrimary)
                Picker("Jour", selection: $viewModel.newActivityWeekday) {
                    ForEach(Weekday.allCases, id: \.self) { day in
                        Text(day.label).tag(day)
                    }
                }
                .tint(Color.accentColor)
                Stepper(value: $viewModel.newActivityMinutes, in: FixedActivity.minutesRange, step: 5) {
                    LabeledValue(title: "Durée", value: "\(viewModel.newActivityMinutes) min")
                }
                Button("Ajouter l'activité") { viewModel.addFixedActivity() }
                    .disabled(viewModel.newActivityName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .jafCardStyle()
            if let error = viewModel.fixedActivityError {
                ErrorLabel(message: error)
            }

            SectionTitle("Douleurs ou blessures à éviter")
            Text("On en tiendra compte pour choisir tes exercices.")
                .font(.subheadline)
                .foregroundStyle(Color.jafTextSecondary)
            TextField("Ex. : genou droit fragile (facultatif)", text: $viewModel.injuries, axis: .vertical)
                .lineLimit(1...3)
                .foregroundStyle(Color.jafTextPrimary)
                .jafCardStyle()
        }
    }
}

#Preview {
    SportPreferencesView(existing: nil, save: { _ in }, onCancel: {}, onSaved: { _ in })
}
