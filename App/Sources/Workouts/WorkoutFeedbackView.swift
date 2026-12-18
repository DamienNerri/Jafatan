import SwiftUI
import JafatanCore

/// Formulaire de ressenti affiché à la fin du mode séance (JAF-32) : trois curseurs de 1 à 5,
/// douleur oui/non (exercices à cocher et zone), commentaire facultatif.
struct WorkoutFeedbackView: View {
    @StateObject private var viewModel: WorkoutFeedbackViewModel
    let onClose: () -> Void

    init(viewModel: WorkoutFeedbackViewModel, onClose: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if viewModel.isSent {
                sentContent
            } else {
                form
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(WorkoutFeedbackViewModel.title)
                .font(.title2.bold())
                .foregroundStyle(Color.jafTextPrimary)

            VStack(alignment: .leading, spacing: 16) {
                scale("Difficulté", value: $viewModel.difficulty, labels: WorkoutFeedbackViewModel.difficultyLabels)
                scale("Fatigue", value: $viewModel.fatigue, labels: WorkoutFeedbackViewModel.fatigueLabels)
                scale("Plaisir", value: $viewModel.enjoyment, labels: WorkoutFeedbackViewModel.enjoymentLabels)
            }
            .jafCardStyle()

            painSection

            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("Un mot sur ta séance ? (facultatif)")
                TextField("Ce que tu as ressenti…", text: $viewModel.comment, axis: .vertical)
                    .lineLimit(2...5)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Commentaire facultatif")
            }
            .jafCardStyle()

            if let error = viewModel.errorMessage {
                ErrorLabel(message: error)
            }

            Button {
                Task { await viewModel.submit() }
            } label: {
                HStack(spacing: 8) {
                    if viewModel.isSaving {
                        ProgressView()
                    }
                    Text(WorkoutFeedbackViewModel.sendLabel)
                        .font(.title3.weight(.bold))
                }
                .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.accentColor)
            .disabled(viewModel.isSaving)

            Button("Plus tard") { onClose() }
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(Color.jafTextSecondary)
        }
    }

    private func scale(_ title: String, value: Binding<Int>, labels: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.jafTextPrimary)
                Spacer()
                Text(WorkoutFeedbackViewModel.label(value.wrappedValue, in: labels))
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
            }
            Slider(
                value: Binding(
                    get: { Double(value.wrappedValue) },
                    set: { value.wrappedValue = Int($0.rounded()) }
                ),
                in: Double(WorkoutFeedbackInput.scaleRange.lowerBound)...Double(WorkoutFeedbackInput.scaleRange.upperBound),
                step: 1
            )
            .tint(Color.accentColor)
            .accessibilityLabel(title)
            .accessibilityValue(WorkoutFeedbackViewModel.label(value.wrappedValue, in: labels))
        }
    }

    private var painSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $viewModel.pain) {
                Text("J'ai ressenti une douleur")
                    .font(.headline)
                    .foregroundStyle(Color.jafTextPrimary)
            }
            .tint(Color.accentColor)

            if viewModel.pain {
                if !viewModel.exercises.isEmpty {
                    Text("Sur quel exercice ?")
                        .font(.subheadline)
                        .foregroundStyle(Color.jafTextSecondary)
                    ForEach(viewModel.exercises) { exercise in
                        Button {
                            viewModel.togglePainful(exercise.id)
                        } label: {
                            HStack {
                                Image(systemName: viewModel.isPainful(exercise.id) ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(Color.accentColor)
                                Text(exercise.exerciseName)
                                    .foregroundStyle(Color.jafTextPrimary)
                                Spacer()
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityAddTraits(viewModel.isPainful(exercise.id) ? .isSelected : [])
                    }
                }
                TextField("Où ? (ex. genou droit)", text: $viewModel.painArea)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Zone de la douleur")
                PainNotice()
            }
        }
        .jafCardStyle()
    }

    private var sentContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 48))
                .foregroundStyle(Color.jafSuccess)
            Text("Merci pour ton ressenti !")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.jafTextPrimary)
            if let message = viewModel.resultMessage {
                Text(message)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.jafTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                onClose()
            } label: {
                Text("Fermer")
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.accentColor)
        }
        .frame(maxWidth: .infinity)
    }
}
