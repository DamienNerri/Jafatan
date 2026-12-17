import SwiftUI
import JafatanCore

/// Mode séance plein écran (JAF-31) : l'exercice en cours en grand, ses séries à cocher avec les
/// répétitions et la charge réalisées (préremplies, modifiables), minuteur de repos avec
/// notification locale. L'écran reste allumé tant que la vue est affichée.
struct WorkoutSessionView: View {
    @StateObject private var viewModel: WorkoutSessionViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(viewModel: WorkoutSessionViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 16) {
            header

            if let notice = viewModel.notice {
                noticeBanner(notice)
            }

            if viewModel.isFinished {
                finishedContent
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        exerciseContent
                        if viewModel.isResting {
                            restSection
                        }
                        setsList
                        PainNotice()
                    }
                    .padding(.vertical)
                }
                controls
            }
        }
        .padding()
        .background(Color.jafBackground.ignoresSafeArea())
        .onAppear { viewModel.start() }
        .onDisappear { viewModel.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.refresh() }
        }
        .alert("Active les notifications", isPresented: $viewModel.showsPermissionExplanation) {
            Button("Continuer") {
                Task { await viewModel.confirmPermission() }
            }
            Button("Pas maintenant", role: .cancel) {
                viewModel.declinePermission()
            }
        } message: {
            Text(WorkoutSessionViewModel.permissionExplanation)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.progressText.uppercased())
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)
                Text(viewModel.workout.title)
                    .font(.subheadline)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            Spacer()
            Button {
                viewModel.stop()
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.largeTitle)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.jafTextSecondary)
            }
            .accessibilityLabel("Quitter le mode séance")
        }
    }

    @ViewBuilder
    private var exerciseContent: some View {
        if let exercise = viewModel.currentExercise {
            VStack(alignment: .leading, spacing: 8) {
                Text(exercise.exerciseName)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Color.jafTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = viewModel.currentDetail {
                    Text(detail)
                        .font(.title3)
                        .foregroundStyle(Color.jafTextSecondary)
                }
            }
        }
    }

    private var setsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Séries")
            if let exercise = viewModel.currentExercise {
                ForEach(1...max(1, exercise.sets), id: \.self) { number in
                    setRow(number)
                }
            }
        }
        .jafCardStyle()
    }

    @ViewBuilder
    private func setRow(_ number: Int) -> some View {
        if viewModel.isSetDone(number) {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.jafSuccess)
                Text("Série \(number)")
                    .foregroundStyle(Color.jafTextPrimary)
                Spacer()
                Text(viewModel.doneText(setNumber: number) ?? "")
                    .font(.jafNumber(.body))
                    .foregroundStyle(Color.jafTextSecondary)
            }
            .font(.title3)
        } else if number == viewModel.currentSetNumber {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "circle")
                        .foregroundStyle(Color.accentColor)
                    Text("Série \(number)")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color.jafTextPrimary)
                }
                HStack(spacing: 12) {
                    inputField(title: "Répétitions", text: $viewModel.repsText, keyboard: .numberPad)
                    inputField(title: "Charge (kg)", text: $viewModel.loadText, keyboard: .decimalPad)
                }
                if let error = viewModel.inputError {
                    ErrorLabel(message: error)
                }
                Button {
                    Task { await viewModel.completeSet() }
                } label: {
                    Text(WorkoutSessionViewModel.completeLabel)
                        .font(.title3.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor)
            }
        } else {
            HStack {
                Image(systemName: "circle")
                    .foregroundStyle(Color.jafTextSecondary)
                Text("Série \(number)")
                    .foregroundStyle(Color.jafTextSecondary)
                Spacer()
            }
            .font(.title3)
        }
    }

    private func inputField(title: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Color.jafTextSecondary)
            TextField(title, text: text)
                .keyboardType(keyboard)
                .font(.jafNumber(.title2))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity)
    }

    private var restSection: some View {
        VStack(spacing: 12) {
            Text("Repos")
                .font(.headline)
                .foregroundStyle(Color.jafTextSecondary)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let finished = viewModel.isRestFinished(at: context.date)
                Text(viewModel.restText(at: context.date))
                    .font(.jafNumber(.largeTitle))
                    .monospacedDigit()
                    .foregroundStyle(finished ? Color.jafSuccess : Color.accentColor)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Repos restant : \(viewModel.restText(at: context.date))")
            }
            .id(viewModel.lastRefresh)
            Button {
                viewModel.skipRest()
            } label: {
                Label("Passer le repos", systemImage: "forward.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .tint(Color.accentColor)
        }
        .jafCardStyle()
    }

    @ViewBuilder
    private var controls: some View {
        if viewModel.canFinishEarly {
            // Dernier exercice : on peut finir sans faire les séries restantes.
            Button {
                Task { await viewModel.finish() }
            } label: {
                Label(WorkoutSessionViewModel.finishEarlyLabel, systemImage: "flag.checkered")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .tint(Color.accentColor)
        } else {
            Button {
                viewModel.nextExercise()
            } label: {
                Label(WorkoutSessionViewModel.nextExerciseLabel, systemImage: "chevron.right")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 56)
            }
            .buttonStyle(.bordered)
            .tint(Color.accentColor)
            .disabled(!viewModel.canGoToNextExercise)
        }
    }

    /// Fin de séance : bravo, puis le formulaire de ressenti (JAF-32).
    private var finishedContent: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Color.accentColor)
                Text(WorkoutSessionViewModel.finishedTitle)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.jafTextPrimary)
                Text(WorkoutSessionViewModel.finishedText)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.jafTextSecondary)
                WorkoutFeedbackView(viewModel: viewModel.makeFeedbackViewModel()) {
                    dismiss()
                }
            }
            .padding(.vertical)
        }
    }

    private func noticeBanner(_ notice: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "bell.slash")
                .foregroundStyle(Color.accentColor)
            Text(notice)
                .font(.subheadline)
                .foregroundStyle(Color.jafTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                viewModel.dismissNotice()
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(Color.jafTextSecondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Fermer le message")
        }
        .jafCardStyle()
    }
}
